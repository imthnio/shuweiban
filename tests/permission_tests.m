/* Drive the app's permission transitions without opening a device or Settings. */
#import "EventPoster.h"
static BOOL canPost, canListen;
@interface TestPermissions : EventPoster
@end
@implementation TestPermissions
+ (BOOL)hasAccessibilityAccess { return canPost; }
+ (BOOL)hasInputMonitoringAccess { return canListen; }
+ (BOOL)isAXTrusted { return canPost; }
@end
#define EventPoster TestPermissions
#define main driverMain
#import "AppMain.m"
#undef main
#undef EventPoster

@interface TestDevice : TabletHIDManager
@property BOOL running;
@property BOOL restored;
@end
@implementation TestDevice
- (BOOL)start { self.running = YES; return YES; }
- (BOOL)isStarted { return self.running; }
- (void)stopAndRestoreMouseMode:(BOOL)restore {
    self.running = NO;
    self.restored = restore;
}
@end

int main(void) {
    @autoreleasepool {
        AppDelegate *app = [[AppDelegate alloc] initWithAgentMode:YES tccRestarted:YES];
        TestDevice *device = [TestDevice new];
        [app setValue:device forKey:@"hid"];
        canListen = YES;
        [app pollTCC:nil];
        assert(!device.running);
        [app reinitTablet:nil];
        assert(!device.running);
        canPost = YES;
        [app pollTCC:nil];
        assert(device.running);
        canListen = NO;
        [app pollTCC:nil];
        assert(!device.running && device.restored);
        canListen = YES;
        [app pollTCC:nil];
        assert(device.running);
        [app onSessionInactive:nil];
        assert(!device.running && device.restored);
        [app pollTCC:nil];
        assert(!device.running);
        [app onSessionActive:nil];
        assert(device.running);
        [[app valueForKey:@"tccTimer"] invalidate];
        puts("Permission transitions passed.");
    }
    return 0;
}
