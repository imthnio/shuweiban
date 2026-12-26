#import "HIDManager.h"
#import "EventPoster.h"
#import <AppKit/AppKit.h>
#include <mach/mach_time.h>

static uint64_t s_timebase_numer = 0;
static uint64_t s_timebase_denom = 0;

static double monotonicSecondsNow(void) {
    if (s_timebase_denom == 0) {
        mach_timebase_info_data_t info;
        mach_timebase_info(&info);
        s_timebase_numer = info.numer;
        s_timebase_denom = info.denom;
    }
    double ns = (double)mach_absolute_time() * ((double)s_timebase_numer / (double)s_timebase_denom);
    return ns * 1e-9;
}

static uint32_t getIntProperty(IOHIDDeviceRef device, CFStringRef key) {
    CFTypeRef ref = IOHIDDeviceGetProperty(device, key);
    if (!ref || CFGetTypeID(ref) != CFNumberGetTypeID()) return 0;
    int64_t val = 0;
    CFNumberGetValue((CFNumberRef)ref, kCFNumberSInt64Type, &val);
    return (val > 0) ? (uint32_t)val : 0;
}

static NSString *getStringProperty(IOHIDDeviceRef device, CFStringRef key) {
    CFTypeRef ref = IOHIDDeviceGetProperty(device, key);
    if (!ref || CFGetTypeID(ref) != CFStringGetTypeID()) return nil;
    return (__bridge NSString *)ref;
}

static BOOL deviceHasPenUsage(IOHIDDeviceRef device) {
    uint32_t maxFeat = getIntProperty(device, CFSTR(kIOHIDMaxFeatureReportSizeKey));
    CFTypeRef pairsRef = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDDeviceUsagePairsKey));
    if (pairsRef && CFGetTypeID(pairsRef) == CFArrayGetTypeID()) {
        NSArray *pairs = (__bridge NSArray *)pairsRef;
        for (id item in pairs) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *dict = (NSDictionary *)item;
            uint32_t page = [dict[@kIOHIDDeviceUsagePageKey] unsignedIntValue];
            uint32_t usage = [dict[@kIOHIDDeviceUsageKey] unsignedIntValue];
            /* Match vendor pen digitizer page 0xFF0D (usage 1/2) or standard HID Digitizer Pen (0x000D/1..2).
             * Explicitly reject auxiliary 0xFF00/0x80 interfaces (which have maxFeat=1) and touch-only pairs. */
            if (page == 0xFF0D && (usage == 0x0001 || usage == 0x0002)) {
                return (maxFeat == 0 || maxFeat >= 2);
            }
            if (page == 0x000D && (usage == 0x0001 || usage == 0x0002)) {
                return YES;
            }
        }
        return NO;
    }
    uint32_t pPage = getIntProperty(device, CFSTR(kIOHIDPrimaryUsagePageKey));
    uint32_t pUsage = getIntProperty(device, CFSTR(kIOHIDPrimaryUsageKey));
    if (pPage == 0xFF0D && (pUsage == 0x0001 || pUsage == 0x0002)) return (maxFeat == 0 || maxFeat >= 2);
    if (pPage == 0x000D && (pUsage == 0x0001 || pUsage == 0x0002)) return YES;
    return NO;
}

static void inspectElementRanges(IOHIDDeviceRef device, uint32_t *outMaxX, uint32_t *outMaxY, uint32_t *outMaxP) {
    *outMaxX = 0;
    *outMaxY = 0;
    *outMaxP = 0;
    CFArrayRef elems = IOHIDDeviceCopyMatchingElements(device, NULL, kIOHIDOptionsTypeNone);
    if (!elems) return;
    CFIndex n = CFArrayGetCount(elems);
    for (CFIndex i = 0; i < n; i++) {
        IOHIDElementRef el = (IOHIDElementRef)CFArrayGetValueAtIndex(elems, i);
        uint32_t page = IOHIDElementGetUsagePage(el);
        uint32_t usage = IOHIDElementGetUsage(el);
        CFIndex lmax = IOHIDElementGetLogicalMax(el);
        if (lmax <= 0) continue;
        if ((page == 0x0001 || page == 0xFF0D) && usage == 0x0030 && (uint32_t)lmax > *outMaxX) *outMaxX = (uint32_t)lmax;
        if ((page == 0x0001 || page == 0xFF0D) && usage == 0x0031 && (uint32_t)lmax > *outMaxY) *outMaxY = (uint32_t)lmax;
        if ((page == 0x000D || page == 0xFF0D) && usage == 0x0030 && (uint32_t)lmax > *outMaxP) *outMaxP = (uint32_t)lmax;
    }
    CFRelease(elems);
}

static BOOL setDeviceModeWithRetry(IOHIDDeviceRef device, uint8_t modeByte, int attempts) {
    uint8_t report[2] = { 0x02, modeByte };
    for (int i = 0; i < attempts; i++) {
        IOReturn kr = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0x02, report, sizeof(report));
        if (kr == kIOReturnSuccess) {
            return YES;
        }
        usleep(50000); /* 50ms backoff */
    }
    return NO;
}

static void onDeviceMatched(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device);
static void onDeviceRemoved(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device);
static void onInputReport(void *ctx, IOReturn result, void *sender, IOHIDReportType type,
                          uint32_t reportID, uint8_t *report, CFIndex reportLength);
static void onDisplayReconfigured(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *ctx);

@interface TabletHIDManager ()
- (void)handleDeviceMatched:(IOHIDDeviceRef)device;
- (void)openMatchedDevice:(IOHIDDeviceRef)device retryAttempt:(int)attempt;
- (void)handleDeviceRemoved:(IOHIDDeviceRef)device;
- (void)handleInputReport:(uint8_t *)report length:(CFIndex)len;
- (void)refreshDisplayBounds;
- (void)flushActions:(const TabletAction *)actions count:(size_t)count;
- (void)restartManagerForRecovery;
@end

@implementation TabletHIDManager {
    IOHIDManagerRef _hidManager;
    IOHIDDeviceRef _activeDevice;
    TabletSpec _activeSpec;
    uint8_t *_reportBuffer;
    size_t _reportBufferSize;
    TabletStateMachine _stateMachine;
    TabletRect _displayRect;
    EventPoster *_poster;
    BOOL _started;
    BOOL _sleeping;
    BOOL _deviceWasOpenBeforeSleep;
    BOOL _displayCallbackRegistered;
    NSString *_connectedModelName;
    uint16_t _connectedProductID;
    BOOL _lastOpenFailedTCC;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _poster = [[EventPoster alloc] init];
        _mapMode = MAP_MODE_FULL;
        _targetDisplayID = CGMainDisplayID();
        TabletStateInit(&_stateMachine, [NSEvent doubleClickInterval]);
        [self refreshDisplayBounds];
    }
    return self;
}

- (void)dealloc {
    [self stopAndRestoreMouseMode:NO];
    free(_reportBuffer);
    _reportBuffer = NULL;
}

- (NSString *)connectedModelName {
    return _connectedModelName;
}

- (uint16_t)connectedProductID {
    return _connectedProductID;
}

- (BOOL)isDeviceOpen {
    return _activeDevice != NULL;
}

- (BOOL)isStarted {
    return _started;
}

- (BOOL)lastOpenFailedTCC {
    return _lastOpenFailedTCC;
}

- (void)setTargetDisplayID:(CGDirectDisplayID)targetDisplayID {
    _targetDisplayID = targetDisplayID;
    [self refreshDisplayBounds];
}

- (void)refreshDisplayBounds {
    CGDirectDisplayID did = _targetDisplayID;
    CGRect bounds = CGDisplayBounds(did);
    if (bounds.size.width <= 0 || bounds.size.height <= 0) {
        did = CGMainDisplayID();
        _targetDisplayID = did;
        bounds = CGDisplayBounds(did);
    }
    _displayRect.x = bounds.origin.x;
    _displayRect.y = bounds.origin.y;
    _displayRect.width = bounds.size.width;
    _displayRect.height = bounds.size.height;
    _stateMachine.double_click_interval_sec = [NSEvent doubleClickInterval];
}

- (void)flushActions:(const TabletAction *)actions count:(size_t)count {
    for (size_t i = 0; i < count; i++) {
        [_poster postAction:&actions[i]];
    }
}

- (void)resetStateAndEmitReleases {
    TabletAction actions[TABLET_MAX_ACTIONS];
    size_t n = TabletStateReset(&_stateMachine, actions, TABLET_MAX_ACTIONS);
    [self flushActions:actions count:n];
}

- (void)notifyDelegate {
    if ([self.delegate respondsToSelector:@selector(tabletHIDManager:didUpdateModel:productID:openFailedTCC:)]) {
        [self.delegate tabletHIDManager:self
                         didUpdateModel:_connectedModelName
                              productID:_connectedProductID
                          openFailedTCC:_lastOpenFailedTCC];
    }
}

- (BOOL)start {
    if (_started) return YES;

    if (!_displayCallbackRegistered) {
        CGDisplayRegisterReconfigurationCallback(onDisplayReconfigured, (__bridge void *)self);
        _displayCallbackRegistered = YES;
    }

    [self refreshDisplayBounds];

    _hidManager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!_hidManager) return NO;

    /* CRITICAL: Match by VendorID ONLY (0x056A) because devices like CTL-472
     * report PrimaryUsagePage=1/PrimaryUsage=2 (Mouse) with the vendor digitizer
     * collection (0xFF0D/0x0001) as a secondary top-level collection. */
    NSDictionary *match = @{ @kIOHIDVendorIDKey: @(TABLET_VENDOR_ID) };
    IOHIDManagerSetDeviceMatching(_hidManager, (__bridge CFDictionaryRef)match);
    IOHIDManagerRegisterDeviceMatchingCallback(_hidManager, onDeviceMatched, (__bridge void *)self);
    IOHIDManagerRegisterDeviceRemovalCallback(_hidManager, onDeviceRemoved, (__bridge void *)self);
    IOHIDManagerScheduleWithRunLoop(_hidManager, CFRunLoopGetMain(), kCFRunLoopCommonModes);

    IOReturn kr = IOHIDManagerOpen(_hidManager, kIOHIDOptionsTypeNone);
    if (kr != kIOReturnSuccess) {
        _lastOpenFailedTCC = (kr == kIOReturnNotPermitted);
        [self notifyDelegate];
        IOHIDManagerUnscheduleFromRunLoop(_hidManager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        CFRelease(_hidManager);
        _hidManager = NULL;
        return NO;
    }

    /* Manager opened successfully: any earlier TCC open failure is stale.
     * Device-level failures are re-recorded in openMatchedDevice:. */
    _lastOpenFailedTCC = NO;
    _started = YES;
    /* Match callback automatically fires on runloop for already-connected devices. */
    return YES;
}

- (void)closeActiveDeviceRestoreMouseMode:(BOOL)restoreMouseMode {
    if (!_activeDevice) return;

    [self resetStateAndEmitReleases];

    uint8_t dummy = 0;
    uint8_t *buf = (_reportBuffer && _reportBufferSize > 0) ? _reportBuffer : &dummy;
    CFIndex bufLen = (_reportBuffer && _reportBufferSize > 0) ? (CFIndex)_reportBufferSize : 1;
    IOHIDDeviceRegisterInputReportCallback(_activeDevice, buf, bufLen, NULL, NULL);
    IOHIDDeviceUnscheduleFromRunLoop(_activeDevice, CFRunLoopGetMain(), kCFRunLoopCommonModes);

    if (restoreMouseMode) {
        setDeviceModeWithRetry(_activeDevice, 0x01, 2);
    }

    IOHIDDeviceClose(_activeDevice, kIOHIDOptionsTypeNone);
    CFRelease(_activeDevice);
    _activeDevice = NULL;
    _connectedModelName = nil;
    _connectedProductID = 0;
}

- (void)stopAndRestoreMouseMode:(BOOL)restoreMouseMode {
    [self closeActiveDeviceRestoreMouseMode:restoreMouseMode];

    if (_hidManager) {
        IOHIDManagerRegisterDeviceMatchingCallback(_hidManager, NULL, NULL);
        IOHIDManagerRegisterDeviceRemovalCallback(_hidManager, NULL, NULL);
        IOHIDManagerUnscheduleFromRunLoop(_hidManager, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        IOHIDManagerClose(_hidManager, kIOHIDOptionsTypeNone);
        CFRelease(_hidManager);
        _hidManager = NULL;
    }

    if (_displayCallbackRegistered) {
        CGDisplayRemoveReconfigurationCallback(onDisplayReconfigured, (__bridge void *)self);
        _displayCallbackRegistered = NO;
    }

    _started = NO;
}

- (BOOL)reinitializeActiveDevice {
    if (!_activeDevice) return NO;
    [self resetStateAndEmitReleases];
    return setDeviceModeWithRetry(_activeDevice, 0x02, 3);
}

- (void)handleSystemWillSleep {
    _sleeping = YES;
    _deviceWasOpenBeforeSleep = (_activeDevice != NULL);
    [self resetStateAndEmitReleases];
}

- (void)handleSystemDidWake {
    _sleeping = NO;
    if (!_activeDevice) {
        /* Device disappeared while asleep. If it was open before sleep, restart
         * the manager once so a device that failed to re-trigger matching is
         * re-enumerated instead of leaving the driver dead until replug. */
        if (_deviceWasOpenBeforeSleep && _started) {
            _deviceWasOpenBeforeSleep = NO;
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s && s->_started && !s->_sleeping && !s->_activeDevice) {
                    [s restartManagerForRecovery];
                }
            });
        }
        return;
    }
    _deviceWasOpenBeforeSleep = NO;
    /* Hardware resets to mouse mode across sleep; re-send tablet mode with staggered retries. */
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (s && s->_activeDevice && !s->_sleeping) {
            setDeviceModeWithRetry(s->_activeDevice, 0x02, 3);
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (s && s->_activeDevice && !s->_sleeping) {
            /* If the handle went stale across sleep, re-enumerate once. */
            if (!setDeviceModeWithRetry(s->_activeDevice, 0x02, 3)) {
                [s restartManagerForRecovery];
            }
        }
    });
}

- (void)restartManagerForRecovery {
    if (_sleeping) return;
    [self stopAndRestoreMouseMode:NO];
    [self start];
    [self notifyDelegate];
}

- (void)handleDeviceMatched:(IOHIDDeviceRef)device {
    if (!device) return;
    uint32_t vid = getIntProperty(device, CFSTR(kIOHIDVendorIDKey));
    uint32_t pid = getIntProperty(device, CFSTR(kIOHIDProductIDKey));
    if (vid != TABLET_VENDOR_ID) return;

    const TabletSpec *known = TabletFindSpec((uint16_t)pid);
    if (known && known->is_touch_only) return;
    if (!deviceHasPenUsage(device)) return;

    /* Already driving this exact device? */
    if (_activeDevice == device) return;
    /* Already driving another tablet? Ignore secondary interface. */
    if (_activeDevice != NULL) return;

    [self openMatchedDevice:device retryAttempt:0];
}

- (void)openMatchedDevice:(IOHIDDeviceRef)device retryAttempt:(int)attempt {
    if (!device || _activeDevice == device || _activeDevice != NULL || !_started) return;

    uint32_t pid = getIntProperty(device, CFSTR(kIOHIDProductIDKey));
    const TabletSpec *known = TabletFindSpec((uint16_t)pid);

    /* macOS 10.15+: MUST open with kIOHIDOptionsTypeNone (0), never SeizeDevice. */
    IOReturn kr = IOHIDDeviceOpen(device, kIOHIDOptionsTypeNone);
    if (kr != kIOReturnSuccess) {
        BOOL tccFailure = (kr == kIOReturnNotPermitted);
        if (tccFailure) {
            _lastOpenFailedTCC = YES;
        }
        [self notifyDelegate];
        if (!tccFailure && attempt < 3) {
            /* Transient failures (hub reset during hot-plug, brief exclusive
             * access by another client) recover with a short backoff retry. */
            CFRetain(device);
            double delay = (attempt == 0) ? 0.5 : ((attempt == 1) ? 1.5 : 3.0);
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (s) {
                    [s openMatchedDevice:device retryAttempt:attempt + 1];
                }
                CFRelease(device);
            });
        }
        return;
    }

    _lastOpenFailedTCC = NO;
    CFRetain(device);
    _activeDevice = device;

    uint32_t maxIn = getIntProperty(device, CFSTR(kIOHIDMaxInputReportSizeKey));
    if (known) {
        _activeSpec = *known;
        _connectedModelName = [NSString stringWithUTF8String:known->model_name];
    } else {
        NSString *prod = getStringProperty(device, CFSTR(kIOHIDProductKey));
        uint32_t dx = 0, dy = 0, dp = 0;
        inspectElementRanges(device, &dx, &dy, &dp);
        _activeSpec = TabletMakeFallbackSpec((uint16_t)pid, prod.UTF8String, maxIn, dx, dy, dp);
        _connectedModelName = (prod.length > 0) ? prod : @"通用数位板";
    }

    size_t needed = (maxIn > 64) ? (size_t)maxIn : 64;
    if (needed > _reportBufferSize) {
        uint8_t *newBuf = realloc(_reportBuffer, needed);
        if (!newBuf) {
            /* Cannot register an input callback without a valid buffer. */
            CFRelease(_activeDevice);
            _activeDevice = NULL;
            _connectedModelName = nil;
            _connectedProductID = 0;
            IOHIDDeviceClose(device, kIOHIDOptionsTypeNone);
            [self notifyDelegate];
            return;
        }
        _reportBuffer = newBuf;
        _reportBufferSize = needed;
    }

    _connectedProductID = (uint16_t)pid;
    _poster.vendorID = TABLET_VENDOR_ID;
    _poster.productID = (uint16_t)pid;
    _poster.deviceID = 1;
    _poster.hasTilt = _activeSpec.has_tilt;

    IOHIDDeviceScheduleWithRunLoop(_activeDevice, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOHIDDeviceRegisterInputReportCallback(_activeDevice, _reportBuffer, (CFIndex)_reportBufferSize,
                                           onInputReport, (__bridge void *)self);

    /* Switch tablet firmware to absolute tablet packet mode ({0x02, 0x02}),
     * and re-assert once after 1.0s for slow USB hubs during hot-plug. */
    setDeviceModeWithRetry(_activeDevice, 0x02, 3);
    IOHIDDeviceRef openedDev = _activeDevice;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (s && s->_activeDevice == openedDev && !s->_sleeping) {
            setDeviceModeWithRetry(s->_activeDevice, 0x02, 2);
        }
    });

    [self notifyDelegate];
}

- (void)handleDeviceRemoved:(IOHIDDeviceRef)device {
    if (!_activeDevice || _activeDevice != device) return;
    [self closeActiveDeviceRestoreMouseMode:NO];
    [self notifyDelegate];
}

- (void)handleInputReport:(uint8_t *)report length:(CFIndex)len {
    if (_sleeping || !report || len <= 0) return;

    TabletPacket pkt;
    if (!TabletDecodePacket(&_activeSpec, report, (size_t)len, &pkt)) {
        return;
    }

    TabletAction actions[TABLET_MAX_ACTIONS];
    size_t n = TabletStateProcess(&_stateMachine,
                                  &_activeSpec,
                                  &pkt,
                                  _displayRect,
                                  _mapMode,
                                  monotonicSecondsNow(),
                                  actions,
                                  TABLET_MAX_ACTIONS);
    [self flushActions:actions count:n];
}

+ (int)runProbe {
    BOOL ax = [EventPoster hasAccessibilityAccess];
    BOOL im = [EventPoster hasInputMonitoringAccess];
    printf("permissions: accessibility=%s input_monitoring=%s\n",
           ax ? "granted" : "missing",
           im ? "granted" : "missing");

    IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    if (!mgr) {
        printf("error: IOHIDManagerCreate failed\n");
        return 1;
    }
    NSDictionary *match = @{ @kIOHIDVendorIDKey: @(TABLET_VENDOR_ID) };
    IOHIDManagerSetDeviceMatching(mgr, (__bridge CFDictionaryRef)match);
    IOReturn kr = IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone);
    printf("hid_manager_open: 0x%08x\n", (unsigned int)kr);
    if (kr == kIOReturnNotPermitted) {
        printf("note: 输入监控权限按当前调用进程判定；从终端运行 --probe 时归属终端，"
               "不代表已安装驱动进程的授权状态。\n");
    }

    CFSetRef devSet = IOHIDManagerCopyDevices(mgr);
    int matched = 0;
    if (devSet) {
        CFIndex count = CFSetGetCount(devSet);
        const void **vals = calloc((size_t)(count > 0 ? count : 1), sizeof(void *));
        CFSetGetValues(devSet, vals);
        for (CFIndex i = 0; i < count; i++) {
            IOHIDDeviceRef dev = (IOHIDDeviceRef)vals[i];
            uint32_t vid = getIntProperty(dev, CFSTR(kIOHIDVendorIDKey));
            uint32_t pid = getIntProperty(dev, CFSTR(kIOHIDProductIDKey));
            uint32_t maxIn = getIntProperty(dev, CFSTR(kIOHIDMaxInputReportSizeKey));
            uint32_t maxFeat = getIntProperty(dev, CFSTR(kIOHIDMaxFeatureReportSizeKey));
            uint32_t pPage = getIntProperty(dev, CFSTR(kIOHIDPrimaryUsagePageKey));
            uint32_t pUsage = getIntProperty(dev, CFSTR(kIOHIDPrimaryUsageKey));
            BOOL penUsage = deviceHasPenUsage(dev);
            const TabletSpec *spec = TabletFindSpec((uint16_t)pid);
            BOOL skip = (spec && spec->is_touch_only) || !penUsage;
            NSString *prod = getStringProperty(dev, CFSTR(kIOHIDProductKey)) ?: @"unknown";

            printf("device[%ld]: vid=0x%04x pid=0x%04x product=\"%s\" primary=0x%x/0x%x maxIn=%u maxFeat=%u penUsage=%s matched=%s",
                   (long)i, vid, pid, prod.UTF8String, pPage, pUsage, maxIn, maxFeat,
                   penUsage ? "yes" : "no",
                   skip ? "no" : "yes");
            if (spec) {
                printf(" spec=\"%s\" proto=%s max=%ux%u pressure=%u",
                       spec->model_name, TabletProtocolName(spec->protocol),
                       spec->max_x, spec->max_y, spec->max_pressure);
            }
            printf("\n");
            if (!skip) matched++;
        }
        free(vals);
        CFRelease(devSet);
    }

    IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
    CFRelease(mgr);
    printf("matched_pen_devices: %d\n", matched);
    return 0;
}

@end

static void onDeviceMatched(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)result; (void)sender;
    TabletHIDManager *mgr = (__bridge TabletHIDManager *)ctx;
    [mgr handleDeviceMatched:device];
}

static void onDeviceRemoved(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef device) {
    (void)result; (void)sender;
    TabletHIDManager *mgr = (__bridge TabletHIDManager *)ctx;
    [mgr handleDeviceRemoved:device];
}

static void onInputReport(void *ctx, IOReturn result, void *sender, IOHIDReportType type,
                          uint32_t reportID, uint8_t *report, CFIndex reportLength) {
    (void)sender; (void)type; (void)reportID;
    if (result != kIOReturnSuccess) return;
    TabletHIDManager *mgr = (__bridge TabletHIDManager *)ctx;
    [mgr handleInputReport:report length:reportLength];
}

static void onDisplayReconfigured(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *ctx) {
    (void)display; (void)flags;
    TabletHIDManager *mgr = (__bridge TabletHIDManager *)ctx;
    dispatch_async(dispatch_get_main_queue(), ^{
        [mgr refreshDisplayBounds];
        if ([mgr.delegate respondsToSelector:@selector(tabletHIDManagerDidChangeDisplays:)]) {
            [mgr.delegate tabletHIDManagerDidChangeDisplays:mgr];
        }
    });
}
