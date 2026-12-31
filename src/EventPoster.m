#import "EventPoster.h"
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/hidsystem/IOHIDLib.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#include <mach/mach_time.h>

@implementation EventPoster {
    CGEventSourceRef _source;
    mach_timebase_info_data_t _timebase;
    uint64_t _lastProximitySerial;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        mach_timebase_info(&_timebase);
        _vendorID = TABLET_VENDOR_ID;
        _productID = 0x037A;
        _deviceID = 1;
        _lastProximitySerial = 1;
    }
    return self;
}

- (void)dealloc {
    if (_source) {
        CFRelease(_source);
        _source = NULL;
    }
}

+ (BOOL)hasAccessibilityAccess {
    if (@available(macOS 10.15, *)) {
        /* A driver that only synthesizes events needs the PostEvent TCC grant.
         * On recent macOS AXIsProcessTrusted() can be true while
         * CGPreflightPostEventAccess() is still false (separate TCC records),
         * which used to make the driver look authorized while CGEventPost was
         * silently dropped. Treat PostEvent as the source of truth. */
        return CGPreflightPostEventAccess();
    }
    return AXIsProcessTrusted();
}

+ (BOOL)requestAccessibilityAccess {
    if (@available(macOS 10.15, *)) {
        if (CGPreflightPostEventAccess()) return YES;
        BOOL granted = CGRequestPostEventAccess();
        if (!AXIsProcessTrusted()) {
            NSDictionary *opts = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
        }
        return granted;
    }
    NSDictionary *opts = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
}

+ (BOOL)isAXTrusted {
    return AXIsProcessTrusted();
}

+ (BOOL)hasInputMonitoringAccess {
    if (@available(macOS 10.15, *)) {
        return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted;
    }
    return YES;
}

+ (BOOL)requestInputMonitoringAccess {
    if (@available(macOS 10.15, *)) {
        return IOHIDRequestAccess(kIOHIDRequestTypeListenEvent);
    }
    return YES;
}

static CGEventFlags currentKeyboardModifiers(void) {
    CGEventFlags live = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
    const CGEventFlags mask =
        kCGEventFlagMaskAlphaShift |
        kCGEventFlagMaskShift |
        kCGEventFlagMaskControl |
        kCGEventFlagMaskAlternate |
        kCGEventFlagMaskCommand |
        kCGEventFlagMaskNumericPad |
        kCGEventFlagMaskSecondaryFn;
    return live & mask;
}

- (uint64_t)currentTimestampNS {
    uint64_t t = mach_absolute_time();
    if (_timebase.denom == 0) return t;
    return (t / _timebase.denom) * _timebase.numer +
           ((t % _timebase.denom) * _timebase.numer) / _timebase.denom;
}

- (void)attachProximityFields:(CGEventRef)event action:(const TabletAction *)action {
    int64_t capMask = NX_TABLET_CAPABILITY_DEVICEIDMASK |
                      NX_TABLET_CAPABILITY_ABSXMASK |
                      NX_TABLET_CAPABILITY_ABSYMASK |
                      NX_TABLET_CAPABILITY_BUTTONSMASK |
                      NX_TABLET_CAPABILITY_PRESSUREMASK;
    if (_hasTilt) {
        capMask |= NX_TABLET_CAPABILITY_TILTXMASK | NX_TABLET_CAPABILITY_TILTYMASK;
    }

    CGEventSetIntegerValueField(event, kCGTabletProximityEventVendorID, _vendorID);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventTabletID, _productID);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventPointerID, action->is_eraser ? 1 : 0);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventDeviceID, _deviceID);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventSystemTabletID, 1);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventVendorPointerType, action->is_eraser ? 0x082A : 0x0822);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventVendorPointerSerialNumber, 0);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventVendorUniqueID, _lastProximitySerial);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventCapabilityMask, capMask);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventPointerType, action->pointer_type);
    CGEventSetIntegerValueField(event, kCGTabletProximityEventEnterProximity, action->enter_proximity ? 1 : 0);
}

- (void)attachPointFields:(CGEventRef)event action:(const TabletAction *)action {
    CGEventSetIntegerValueField(event, kCGTabletEventPointX, action->raw_x);
    CGEventSetIntegerValueField(event, kCGTabletEventPointY, action->raw_y);
    CGEventSetIntegerValueField(event, kCGTabletEventPointZ, 0);
    CGEventSetIntegerValueField(event, kCGTabletEventPointButtons, action->buttons_mask);
    CGEventSetDoubleValueField(event, kCGTabletEventPointPressure, action->pressure);
    CGEventSetDoubleValueField(event, kCGTabletEventTiltX,
                               _hasTilt ? fmax(-1.0, fmin(1.0, action->tilt_x / 64.0)) : 0.0);
    CGEventSetDoubleValueField(event, kCGTabletEventTiltY,
                               _hasTilt ? fmax(-1.0, fmin(1.0, action->tilt_y / 64.0)) : 0.0);
    CGEventSetIntegerValueField(event, kCGTabletEventRotation, 0);
    CGEventSetIntegerValueField(event, kCGTabletEventTangentialPressure, 0);
    CGEventSetIntegerValueField(event, kCGTabletEventDeviceID, _deviceID);
    CGEventSetIntegerValueField(event, kCGTabletEventVendor1, 0);
    CGEventSetIntegerValueField(event, kCGTabletEventVendor2, 0);
    CGEventSetIntegerValueField(event, kCGTabletEventVendor3, 0);
}

- (void)postAction:(const TabletAction *)action {
    if (!action || action->type == ACTION_NONE) return;
    if (!_source) {
        _source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    }

    CGEventRef event = CGEventCreate(_source);
    if (!event) return;

    CGEventSetTimestamp(event, [self currentTimestampNS]);
    CGEventSetFlags(event, currentKeyboardModifiers());

    CGPoint loc = CGPointMake(action->x, action->y);

    if (action->type == ACTION_PROXIMITY_ENTER || action->type == ACTION_PROXIMITY_LEAVE) {
        if (action->type == ACTION_PROXIMITY_ENTER) {
            _lastProximitySerial++;
        }
        CGEventSetType(event, kCGEventTabletProximity);
        CGEventSetLocation(event, loc);
        [self attachProximityFields:event action:action];
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
        return;
    }

    CGEventType cgType = kCGEventMouseMoved;
    CGMouseButton cgBtn = kCGMouseButtonLeft;
    switch (action->type) {
        case ACTION_MOUSE_MOVE:  cgType = kCGEventMouseMoved;          cgBtn = kCGMouseButtonLeft;   break;
        case ACTION_LEFT_DOWN:   cgType = kCGEventLeftMouseDown;       cgBtn = kCGMouseButtonLeft;   break;
        case ACTION_LEFT_DRAG:   cgType = kCGEventLeftMouseDragged;    cgBtn = kCGMouseButtonLeft;   break;
        case ACTION_LEFT_UP:     cgType = kCGEventLeftMouseUp;         cgBtn = kCGMouseButtonLeft;   break;
        case ACTION_RIGHT_DOWN:  cgType = kCGEventRightMouseDown;      cgBtn = kCGMouseButtonRight;  break;
        case ACTION_RIGHT_DRAG:  cgType = kCGEventRightMouseDragged;   cgBtn = kCGMouseButtonRight;  break;
        case ACTION_RIGHT_UP:    cgType = kCGEventRightMouseUp;        cgBtn = kCGMouseButtonRight;  break;
        case ACTION_MIDDLE_DOWN: cgType = kCGEventOtherMouseDown;      cgBtn = kCGMouseButtonCenter; break;
        case ACTION_MIDDLE_DRAG: cgType = kCGEventOtherMouseDragged;   cgBtn = kCGMouseButtonCenter; break;
        case ACTION_MIDDLE_UP:   cgType = kCGEventOtherMouseUp;        cgBtn = kCGMouseButtonCenter; break;
        default:
            CFRelease(event);
            return;
    }

    CGEventSetType(event, cgType);
    CGEventSetLocation(event, loc);
    CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, cgBtn);
    CGEventSetIntegerValueField(event, kCGMouseEventNumber, action->event_number);
    CGEventSetIntegerValueField(event, kCGMouseEventClickState, action->click_state);
    CGEventSetIntegerValueField(event, kCGMouseEventDeltaX, (int64_t)llround(action->dx));
    CGEventSetIntegerValueField(event, kCGMouseEventDeltaY, (int64_t)llround(action->dy));
    CGEventSetDoubleValueField(event, kCGMouseEventPressure, action->pressure);

    if (action->has_tablet_point) {
        CGEventSetIntegerValueField(event, kCGMouseEventSubtype, kCGEventMouseSubtypeTabletPoint);
        [self attachPointFields:event action:action];
    }

    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

@end
