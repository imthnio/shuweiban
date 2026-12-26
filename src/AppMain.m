#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ServiceManagement/ServiceManagement.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/file.h>
#include <unistd.h>
#import "EventPoster.h"
#import "HIDManager.h"

#define APP_VERSION "1.0.6"
#define PREF_KEY_MAP_MODE @"MapMode"
#define PREF_KEY_DISPLAY_ID @"TargetDisplayID"
#define REOPEN_NOTIFICATION @"com.tablet.driver.reopen"

static int g_lock_fd = -1;
static char g_argv0[PATH_MAX];

static BOOL acquireSingleInstanceLock(void) {
    NSString *cachesDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (!cachesDir) return YES;
    [[NSFileManager defaultManager] createDirectoryAtPath:cachesDir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *lockPath = [cachesDir stringByAppendingPathComponent:@"com.tablet.driver.lock"];
    int fd = open(lockPath.fileSystemRepresentation, O_CREAT | O_RDWR, 0600);
    if (fd < 0) return YES;
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) {
        close(fd);
        return NO;
    }
    g_lock_fd = fd;
    return YES;
}

static void releaseSingleInstanceLock(void) {
    if (g_lock_fd >= 0) {
        flock(g_lock_fd, LOCK_UN);
        close(g_lock_fd);
        g_lock_fd = -1;
    }
}

static NSImage *createMenuBarIcon(void) {
    NSSize size = NSMakeSize(18, 18);
    NSImage *img = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        (void)dstRect;
        [[NSColor blackColor] setStroke];
        [[NSColor blackColor] setFill];

        /* Minimalist drawing tablet frame */
        NSBezierPath *pad = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1.5, 2.5, 13.5, 10.5)
                                                            xRadius:1.8 yRadius:1.8];
        pad.lineWidth = 1.4;
        [pad stroke];

        /* Diagonal stylus pen */
        NSBezierPath *pen = [NSBezierPath bezierPath];
        pen.lineWidth = 1.7;
        pen.lineCapStyle = NSLineCapStyleRound;
        [pen moveToPoint:NSMakePoint(7.5, 7.0)];
        [pen lineToPoint:NSMakePoint(15.5, 15.0)];
        [pen stroke];

        /* Fine tip dot */
        NSBezierPath *tip = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(5.9, 5.4, 2.4, 2.4)];
        [tip fill];
        return YES;
    }];
    img.template = YES;
    return img;
}

@interface AppDelegate : NSObject <NSApplicationDelegate, TabletHIDManagerDelegate>
@end

@implementation AppDelegate {
    NSStatusItem *_statusItem;
    NSMenu *_menu;
    NSMenuItem *_statusLine;
    NSMenuItem *_permHeader;
    NSMenuItem *_axItem;
    NSMenuItem *_imItem;
    NSMenuItem *_modeFullItem;
    NSMenuItem *_modePropItem;
    NSMenuItem *_displaySubmenuItem;
    NSMenu *_displaySubmenu;
    TabletHIDManager *_hid;
    NSTimer *_tccTimer;
    id<NSObject> _activityToken;
    dispatch_source_t _sigTerm;
    dispatch_source_t _sigInt;
    BOOL _agentMode;
    BOOL _tccRestarted;
    BOOL _guidedWaitingForAX;
    BOOL _prevInputMonitoring;
    BOOL _promptedOnce;
    BOOL _shuttingDown;
    NSTimeInterval _lastStartRetryTime;
}

- (instancetype)initWithAgentMode:(BOOL)agentMode tccRestarted:(BOOL)tccRestarted {
    self = [super init];
    if (self) {
        _agentMode = agentMode;
        _tccRestarted = tccRestarted;
    }
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;

    /* Register the app itself as a login item (System Settings > Login Items >
     * Open at Login). A legacy LaunchAgent under /Library/LaunchAgents is shown
     * in "Allow in the Background" with a generic exec icon; a main-app login
     * item keeps the app bundle icon (the tablet logo) in System Settings and
     * launches the app at login without a Dock icon (LSUIElement). */
    [self ensureLoginItemRegistered];

    /* Prevent macOS App Nap from throttling HID event processing. */
    _activityToken = [[NSProcessInfo processInfo]
        beginActivityWithOptions:(NSActivityUserInitiatedAllowingIdleSystemSleep | NSActivityLatencyCritical)
                          reason:@"实时数位板输入处理"];

    /* Load saved preferences */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    TabletMapMode savedMode = (TabletMapMode)[defaults integerForKey:PREF_KEY_MAP_MODE];
    if (savedMode != MAP_MODE_FULL && savedMode != MAP_MODE_FORCE_PROPORTIONS) {
        savedMode = MAP_MODE_FULL;
    }

    _hid = [[TabletHIDManager alloc] init];
    _hid.delegate = self;
    _hid.mapMode = savedMode;

    NSNumber *savedDisplay = [defaults objectForKey:PREF_KEY_DISPLAY_ID];
    if (savedDisplay) {
        CGDirectDisplayID did = (CGDirectDisplayID)savedDisplay.unsignedIntValue;
        CGRect b = CGDisplayBounds(did);
        if (b.size.width > 0 && b.size.height > 0) {
            _hid.targetDisplayID = did;
        }
    }

    [self buildStatusBar];

    _prevInputMonitoring = [EventPoster hasInputMonitoringAccess];

    /* Start HID monitoring */
    [_hid start];

    /* Register sleep/wake/session notifications */
    NSNotificationCenter *wnc = [[NSWorkspace sharedWorkspace] notificationCenter];
    [wnc addObserver:self selector:@selector(onWillSleep:) name:NSWorkspaceWillSleepNotification object:nil];
    [wnc addObserver:self selector:@selector(onDidWake:) name:NSWorkspaceDidWakeNotification object:nil];
    [wnc addObserver:self selector:@selector(onSessionActive:) name:NSWorkspaceSessionDidBecomeActiveNotification object:nil];

    /* Listen for reopen notification when user double-clicks the app again */
    [[NSDistributedNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(onReopen:)
               name:REOPEN_NOTIFICATION
             object:nil];

    /* Async-signal-safe termination handlers */
    [self setupSignalHandlers];

    /* Consume one-time post-install marker if present. */
    BOOL firstInstall = NO;
    NSString *cachesDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (cachesDir) {
        NSString *markerPath = [cachesDir stringByAppendingPathComponent:@"com.tablet.driver.first_install"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:markerPath]) {
            [[NSFileManager defaultManager] removeItemAtPath:markerPath error:nil];
            firstInstall = YES;
        }
    }

    /* Update UI and request permissions once if missing */
    [self updateMenuState];
    if (firstInstall && ![self allPermissionsGranted]) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s->_shuttingDown) return;
            BOOL ax = [EventPoster hasAccessibilityAccess];
            BOOL im = [EventPoster hasInputMonitoringAccess];
            s->_promptedOnce = YES;
            /* Two-step guidance: request Accessibility first, then let the TCC
             * poll request Input Monitoring and jump to its pane once AX is on.
             * Requesting both at once stacks two system dialogs and fights over
             * which Settings pane opens. */
            if (!ax) {
                [EventPoster requestAccessibilityAccess];
                s->_guidedWaitingForAX = YES;
                NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
                [[NSWorkspace sharedWorkspace] openURL:url];
            } else if (!im) {
                [EventPoster requestInputMonitoringAccess];
                NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"];
                [[NSWorkspace sharedWorkspace] openURL:url];
            }
            [s updateMenuState];
            [s updateTCCPolling];
        });
    } else if (!_agentMode && ![self allPermissionsGranted]) {
        [self promptMissingPermissionsOnce];
    }
    [self updateTCCPolling];
}

- (void)ensureLoginItemRegistered {
    if (@available(macOS 13.0, *)) {
        /* Only register the installed copy; running the app from a build
         * directory or Downloads must not create a login item for that path. */
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        if (![bundlePath hasPrefix:@"/Applications/"]) return;

        SMAppService *service = [SMAppService mainAppService];
        SMAppServiceStatus status = service.status;
        if (status == SMAppServiceStatusNotRegistered || status == SMAppServiceStatusNotFound) {
            NSError *error = nil;
            if (![service registerAndReturnError:&error]) {
                NSLog(@"shuweiban: failed to register login item: %@", error);
            }
        }
    }
}

- (void)setupSignalHandlers {
    signal(SIGTERM, SIG_IGN);
    signal(SIGINT, SIG_IGN);

    __weak typeof(self) weakSelf = self;
    _sigTerm = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(_sigTerm, ^{
        [weakSelf cleanShutdownAndExit:0];
    });
    dispatch_resume(_sigTerm);

    _sigInt = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(_sigInt, ^{
        [weakSelf cleanShutdownAndExit:0];
    });
    dispatch_resume(_sigInt);
}

- (BOOL)allPermissionsGranted {
    return [EventPoster hasAccessibilityAccess] && [EventPoster hasInputMonitoringAccess];
}

- (void)promptMissingPermissionsOnce {
    if (_promptedOnce) return;
    _promptedOnce = YES;
    if (![EventPoster hasAccessibilityAccess]) {
        [EventPoster requestAccessibilityAccess];
        _guidedWaitingForAX = YES;
    } else if (![EventPoster hasInputMonitoringAccess]) {
        [EventPoster requestInputMonitoringAccess];
    }
}

- (void)buildStatusBar {
    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    _statusItem.button.image = createMenuBarIcon();
    _statusItem.button.toolTip = @"shuweiban";

    _menu = [[NSMenu alloc] initWithTitle:@"shuweiban"];

    _statusLine = [[NSMenuItem alloc] initWithTitle:@"未检测到数位板" action:nil keyEquivalent:@""];
    _statusLine.enabled = NO;
    [_menu addItem:_statusLine];

    [_menu addItem:[NSMenuItem separatorItem]];

    _permHeader = [[NSMenuItem alloc] initWithTitle:@"需要系统授权才能正常工作" action:nil keyEquivalent:@""];
    _permHeader.enabled = NO;
    [_menu addItem:_permHeader];

    _axItem = [[NSMenuItem alloc] initWithTitle:@"授权“辅助功能”…" action:@selector(openAccessibilitySettings:) keyEquivalent:@""];
    _axItem.target = self;
    [_menu addItem:_axItem];

    _imItem = [[NSMenuItem alloc] initWithTitle:@"授权“输入监控”…" action:@selector(openInputMonitoringSettings:) keyEquivalent:@""];
    _imItem.target = self;
    [_menu addItem:_imItem];

    [_menu addItem:[NSMenuItem separatorItem]];

    _modeFullItem = [[NSMenuItem alloc] initWithTitle:@"全屏映射" action:@selector(selectFullMode:) keyEquivalent:@""];
    _modeFullItem.target = self;
    [_menu addItem:_modeFullItem];

    _modePropItem = [[NSMenuItem alloc] initWithTitle:@"保持比例" action:@selector(selectProportionMode:) keyEquivalent:@""];
    _modePropItem.target = self;
    [_menu addItem:_modePropItem];

    _displaySubmenuItem = [[NSMenuItem alloc] initWithTitle:@"目标显示器" action:nil keyEquivalent:@""];
    _displaySubmenu = [[NSMenu alloc] initWithTitle:@"目标显示器"];
    _displaySubmenuItem.submenu = _displaySubmenu;
    [_menu addItem:_displaySubmenuItem];

    [_menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *reinitItem = [[NSMenuItem alloc] initWithTitle:@"重新初始化数位板" action:@selector(reinitTablet:) keyEquivalent:@""];
    reinitItem.target = self;
    [_menu addItem:reinitItem];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"退出驱动" action:@selector(quitDriver:) keyEquivalent:@""];
    quitItem.target = self;
    [_menu addItem:quitItem];

    _statusItem.menu = _menu;
    [self rebuildDisplayMenu];
}

- (void)rebuildDisplayMenu {
    [_displaySubmenu removeAllItems];
    uint32_t count = 0;
    CGGetActiveDisplayList(0, NULL, &count);
    if (count == 0) return;

    CGDirectDisplayID displays[16];
    if (count > 16) count = 16;
    CGGetActiveDisplayList(count, displays, &count);

    for (uint32_t i = 0; i < count; i++) {
        CGDirectDisplayID did = displays[i];
        CGRect b = CGDisplayBounds(did);
        BOOL isMain = CGDisplayIsMain(did);
        NSString *title = [NSString stringWithFormat:@"显示器 %u (%dx%d)%@",
                           i + 1,
                           (int)b.size.width,
                           (int)b.size.height,
                           isMain ? @" · 主屏" : @""];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(selectDisplay:) keyEquivalent:@""];
        item.target = self;
        item.tag = (NSInteger)did;
        item.state = (did == _hid.targetDisplayID) ? NSControlStateValueOn : NSControlStateValueOff;
        [_displaySubmenu addItem:item];
    }
}

- (void)updateMenuState {
    BOOL ax = [EventPoster hasAccessibilityAccess];
    BOOL im = [EventPoster hasInputMonitoringAccess];

    if (!ax || !im) {
        _statusLine.title = @"等待系统权限授权";
        _statusItem.length = NSVariableStatusItemLength;
        _statusItem.button.title = @" !";
        _statusItem.button.toolTip = @"shuweiban（等待系统权限授权）";
    } else if (_hid.connectedModelName) {
        _statusLine.title = [NSString stringWithFormat:@"已连接：%@", _hid.connectedModelName];
        _statusItem.length = NSSquareStatusItemLength;
        _statusItem.button.title = @"";
        _statusItem.button.toolTip = [NSString stringWithFormat:@"shuweiban（已连接：%@）", _hid.connectedModelName];
    } else {
        _statusLine.title = @"未检测到数位板";
        _statusItem.length = NSSquareStatusItemLength;
        _statusItem.button.title = @"";
        _statusItem.button.toolTip = @"shuweiban（未检测到数位板）";
    }

    BOOL showPerms = (!ax || !im || _hid.lastOpenFailedTCC);
    _permHeader.hidden = !showPerms;
    _axItem.hidden = ax;
    _imItem.hidden = im && !_hid.lastOpenFailedTCC;
    /* AX can be on while the separate PostEvent grant is still missing;
     * tell the user to toggle the existing switch off and on again. */
    _axItem.title = ([EventPoster isAXTrusted] && !ax)
        ? @"刷新“辅助功能”授权（关闭再开启开关）…"
        : @"授权“辅助功能”…";

    _modeFullItem.state = (_hid.mapMode == MAP_MODE_FULL) ? NSControlStateValueOn : NSControlStateValueOff;
    _modePropItem.state = (_hid.mapMode == MAP_MODE_FORCE_PROPORTIONS) ? NSControlStateValueOn : NSControlStateValueOff;

    [self rebuildDisplayMenu];
}

- (void)updateTCCPolling {
    BOOL needPoll = ![self allPermissionsGranted] || _hid.lastOpenFailedTCC || !_hid.isStarted;
    if (needPoll && !_tccTimer) {
        _tccTimer = [NSTimer scheduledTimerWithTimeInterval:1.5
                                                     target:self
                                                   selector:@selector(pollTCC:)
                                                   userInfo:nil
                                                    repeats:YES];
    } else if (!needPoll && _tccTimer) {
        [_tccTimer invalidate];
        _tccTimer = nil;
    }
}

- (void)pollTCC:(NSTimer *)timer {
    (void)timer;
    if (_guidedWaitingForAX && [EventPoster hasAccessibilityAccess]) {
        _guidedWaitingForAX = NO;
        if (![EventPoster hasInputMonitoringAccess]) {
            [EventPoster requestInputMonitoringAccess];
            NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"];
            [[NSWorkspace sharedWorkspace] openURL:url];
        }
    }

    BOOL imNow = [EventPoster hasInputMonitoringAccess];
    BOOL permissionJustGranted = (imNow && !_prevInputMonitoring);
    BOOL tccFailureUnhandled = (_hid.lastOpenFailedTCC && !_tccRestarted);

    if (imNow && (permissionJustGranted || tccFailureUnhandled)) {
        _prevInputMonitoring = YES;
        /* Restart cleanly via execv AT MOST ONCE if macOS previously denied IOHIDDeviceOpen,
         * so the process receives the refreshed TCC token without reboot or infinite loop. */
        if (_hid.lastOpenFailedTCC && !_tccRestarted && g_argv0[0] != '\0') {
            _tccRestarted = YES;
            [_hid stopAndRestoreMouseMode:NO];
            releaseSingleInstanceLock();
            if (_agentMode) {
                char *args[] = { g_argv0, "--agent", "--tcc-restarted", NULL };
                execv(g_argv0, args);
            } else {
                char *args[] = { g_argv0, "--tcc-restarted", NULL };
                execv(g_argv0, args);
            }
            /* execv failed: fall through to an in-process restart. */
        }
        [_hid stopAndRestoreMouseMode:NO];
        [_hid start];
    } else {
        _prevInputMonitoring = imNow;
        /* Throttled recovery for persistent failures (TCC token still stale
         * after the one-shot execv, or a non-permission open failure). Never
         * tear down and reopen the device every poll tick. */
        if (imNow && (_hid.lastOpenFailedTCC || !_hid.isStarted) && !_hid.isDeviceOpen) {
            NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
            if (now - _lastStartRetryTime >= 5.0) {
                _lastStartRetryTime = now;
                [_hid stopAndRestoreMouseMode:NO];
                [_hid start];
            }
        }
    }
    [self updateMenuState];
    [self updateTCCPolling];
}

#pragma mark - Menu Actions

- (void)openAccessibilitySettings:(id)sender {
    (void)sender;
    [EventPoster requestAccessibilityAccess];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)openInputMonitoringSettings:(id)sender {
    (void)sender;
    [EventPoster requestInputMonitoringAccess];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"];
    [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)selectFullMode:(id)sender {
    (void)sender;
    _hid.mapMode = MAP_MODE_FULL;
    [[NSUserDefaults standardUserDefaults] setInteger:MAP_MODE_FULL forKey:PREF_KEY_MAP_MODE];
    [self updateMenuState];
}

- (void)selectProportionMode:(id)sender {
    (void)sender;
    _hid.mapMode = MAP_MODE_FORCE_PROPORTIONS;
    [[NSUserDefaults standardUserDefaults] setInteger:MAP_MODE_FORCE_PROPORTIONS forKey:PREF_KEY_MAP_MODE];
    [self updateMenuState];
}

- (void)selectDisplay:(NSMenuItem *)sender {
    CGDirectDisplayID did = (CGDirectDisplayID)sender.tag;
    _hid.targetDisplayID = did;
    [[NSUserDefaults standardUserDefaults] setObject:@(did) forKey:PREF_KEY_DISPLAY_ID];
    [self rebuildDisplayMenu];
}

- (void)reinitTablet:(id)sender {
    (void)sender;
    if (![_hid reinitializeActiveDevice]) {
        [_hid stopAndRestoreMouseMode:NO];
        [_hid start];
    }
    [self updateMenuState];
}

- (void)quitDriver:(id)sender {
    (void)sender;
    [self cleanShutdownAndExit:0];
}

- (void)cleanShutdownAndExit:(int)exitCode {
    if (_shuttingDown) return;
    _shuttingDown = YES;
    [_tccTimer invalidate];
    _tccTimer = nil;
    [_hid stopAndRestoreMouseMode:YES];
    if (_activityToken) {
        [[NSProcessInfo processInfo] endActivity:_activityToken];
        _activityToken = nil;
    }
    releaseSingleInstanceLock();
    exit(exitCode);
}

#pragma mark - Notifications & Delegate

- (void)onWillSleep:(NSNotification *)n {
    (void)n;
    [_hid handleSystemWillSleep];
}

- (void)onDidWake:(NSNotification *)n {
    (void)n;
    [_hid handleSystemDidWake];
}

- (void)onSessionActive:(NSNotification *)n {
    (void)n;
    [_hid handleSystemDidWake];
}

- (void)onReopen:(NSNotification *)n {
    (void)n;
    [self popUpStatusMenu];
}

- (void)popUpStatusMenu {
    [self updateMenuState];
    if (![self allPermissionsGranted]) {
        [self promptMissingPermissionsOnce];
    }
    [NSApp activateIgnoringOtherApps:YES];
    if (_statusItem.button) {
        [_statusItem.button performClick:nil];
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    (void)sender;
    (void)flag;
    [self popUpStatusMenu];
    return NO;
}

- (void)tabletHIDManager:(TabletHIDManager *)manager
          didUpdateModel:(NSString *)modelName
               productID:(uint16_t)productID
           openFailedTCC:(BOOL)openFailedTCC {
    (void)manager; (void)modelName; (void)productID; (void)openFailedTCC;
    [self updateMenuState];
    [self updateTCCPolling];
}

- (void)tabletHIDManagerDidChangeDisplays:(TabletHIDManager *)manager {
    (void)manager;
    [self rebuildDisplayMenu];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    if (!_shuttingDown) {
        [_hid stopAndRestoreMouseMode:YES];
        releaseSingleInstanceLock();
    }
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        char exePath[PATH_MAX];
        uint32_t exeSize = sizeof(exePath);
        if (_NSGetExecutablePath(exePath, &exeSize) == 0) {
            char resolved[PATH_MAX];
            if (realpath(exePath, resolved) != NULL) {
                strncpy(g_argv0, resolved, sizeof(g_argv0) - 1);
            } else {
                strncpy(g_argv0, exePath, sizeof(g_argv0) - 1);
            }
            g_argv0[sizeof(g_argv0) - 1] = '\0';
        } else if (argc > 0 && argv[0]) {
            strncpy(g_argv0, argv[0], sizeof(g_argv0) - 1);
            g_argv0[sizeof(g_argv0) - 1] = '\0';
        }

        BOOL agentMode = NO;
        BOOL tccRestarted = NO;
        for (int i = 1; i < argc; i++) {
            if (strcmp(argv[i], "--version") == 0) {
                printf("shuweiban %s\n", APP_VERSION);
                return 0;
            }
            if (strcmp(argv[i], "--probe") == 0) {
                return [TabletHIDManager runProbe];
            }
            if (strcmp(argv[i], "--agent") == 0) {
                agentMode = YES;
            }
            if (strcmp(argv[i], "--tcc-restarted") == 0) {
                tccRestarted = YES;
            }
        }

        if (!acquireSingleInstanceLock()) {
            /* Already running. A manual double-click pops the status menu;
             * a login-time LaunchAgent start stays silent when another
             * instance (e.g. one launched from Finder) is already driving. */
            if (!agentMode) {
                [[NSDistributedNotificationCenter defaultCenter]
                    postNotificationName:REOPEN_NOTIFICATION
                                  object:nil
                                userInfo:nil
                      deliverImmediately:YES];
            }
            return 0;
        }

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [[AppDelegate alloc] initWithAgentMode:agentMode tccRestarted:tccRestarted];
        app.delegate = delegate;
        [app run];
        releaseSingleInstanceLock();
    }
    return 0;
}
