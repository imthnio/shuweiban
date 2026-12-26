#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include "TabletMapper.h"

@interface EventPoster : NSObject

@property (nonatomic, assign) uint16_t vendorID;
@property (nonatomic, assign) uint16_t productID;
@property (nonatomic, assign) uint16_t deviceID;
@property (nonatomic, assign) BOOL hasTilt;

+ (BOOL)hasAccessibilityAccess;
+ (BOOL)requestAccessibilityAccess;
+ (BOOL)isAXTrusted;
+ (BOOL)hasInputMonitoringAccess;
+ (BOOL)requestInputMonitoringAccess;

- (void)postAction:(const TabletAction *)action;

@end
