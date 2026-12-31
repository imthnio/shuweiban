#if !defined(IOHIDDeviceSetReport) || !defined(CGEventPost)
#error "Build with the test interception flags before running"
#endif
/* Optional smoke test with a connected tablet. See README for build flags.
 * Never send a feature report to the tablet or events to the desktop. */
#import "HIDManager.h"
#include <assert.h>

static int requests;
static BOOL allowMode;
IOReturn recordMode(IOHIDDeviceRef dev, IOHIDReportType type, CFIndex rid,
                    const uint8_t *bytes, CFIndex len) {
    assert(dev && type == kIOHIDReportTypeFeature && rid == 2 && len == 2 && bytes[0] == 2);
    ++requests;
    return allowMode ? kIOReturnSuccess : kIOReturnError;
}
void discardEvent(CGEventTapLocation tap, CGEventRef event) {
    (void)tap;
    (void)event;
}

static void pump(double seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void) {
    @autoreleasepool {
        TabletHIDManager *manager = [TabletHIDManager new];
        assert([manager start]);
        pump(0.6);
        assert(requests > 0 && "Connect a supported tablet to run this test");
        fprintf(stderr, "Rejected mode switch: connected=%s\n",
                manager.connectedModelName.UTF8String ?: "none");
        assert(manager.initializationFailed && !manager.isDeviceOpen && !manager.connectedModelName);
        [manager stopAndRestoreMouseMode:NO];

        allowMode = YES;
        [manager handleSystemWillSleep];
        requests = 0;
        assert([manager start]);
        pump(0.4);
        assert(requests == 0);
        [manager handleSystemDidWake];
        pump(2.3);
        assert(manager.isDeviceOpen && manager.connectedModelName && requests > 0);
        fprintf(stderr, "After simulated wake: %s\n", manager.connectedModelName.UTF8String);
        assert(!manager.initializationFailed);
        [manager handleSystemWillSleep];
        assert(!manager.isDeviceOpen);
        [manager handleSystemDidWake];
        pump(0.5);
        assert(manager.isDeviceOpen);
        [manager stopAndRestoreMouseMode:YES];
        assert(!manager.isDeviceOpen && !manager.isStarted);
    }
    return 0;
}
