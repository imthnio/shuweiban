#if !defined(CGEventPost)
#error "Build with the test interception flags before running"
#endif
#import <Cocoa/Cocoa.h>
#import "EventPoster.h"
#include <assert.h>
#include <math.h>

/* Build with -DCGEventPost=captureTabletEvent. Exercise real Quartz events
 * without injecting a single click into the user's desktop. */
static int captured;

void captureTabletEvent(CGEventTapLocation tap, CGEventRef event) {
    assert(tap == kCGHIDEventTap);
    ++captured;
    assert(CGEventGetType(event) == kCGEventLeftMouseDragged);
    assert(CGEventGetIntegerValueField(event, kCGMouseEventSubtype) == kCGEventMouseSubtypeTabletPoint);
    assert(CGEventGetIntegerValueField(event, kCGMouseEventNumber) == 42);
    double x = CGEventGetDoubleValueField(event, kCGTabletEventTiltX);
    double y = CGEventGetDoubleValueField(event, kCGTabletEventTiltY);
    double p = CGEventGetDoubleValueField(event, kCGTabletEventPointPressure);
    fprintf(stderr, "Quartz pressure=%.4f tilt=(%.4f, %.4f)\n", p, x, y);
    assert(fabs(p - 0.75) < 0.001);
    assert(fabs(x + 0.5) < 0.001 && fabs(y - 1.0) < 0.001);
}

int main(void) {
    @autoreleasepool {
        EventPoster *poster = [[EventPoster alloc] init];
        poster.hasTilt = YES;
        TabletAction a = { .type=ACTION_LEFT_DRAG, .has_tablet_point=true,
            .event_number=42, .pressure=0.75, .tilt_x=-32, .tilt_y=72 };
        [poster postAction:&a];
        assert(captured == 1);
    }
    return 0;
}
