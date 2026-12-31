#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDLib.h>
#include "TabletModels.h"
#include "TabletMapper.h"

NS_ASSUME_NONNULL_BEGIN

@class TabletHIDManager;

@protocol TabletHIDManagerDelegate <NSObject>
@optional
- (void)tabletHIDManager:(TabletHIDManager *)manager
          didUpdateModel:(nullable NSString *)modelName
               productID:(uint16_t)productID
            openFailedTCC:(BOOL)openFailedTCC;
- (void)tabletHIDManagerDidChangeDisplays:(TabletHIDManager *)manager;
@end

@interface TabletHIDManager : NSObject

@property (nonatomic, weak, nullable) id<TabletHIDManagerDelegate> delegate;
@property (nonatomic, assign) TabletMapMode mapMode;
@property (nonatomic, assign) CGDirectDisplayID targetDisplayID;
@property (nonatomic, readonly, nullable) NSString *connectedModelName;
@property (nonatomic, readonly) uint16_t connectedProductID;
@property (nonatomic, readonly) BOOL isDeviceOpen;
@property (nonatomic, readonly) BOOL isStarted;
@property (nonatomic, readonly) BOOL lastOpenFailedTCC;
@property (nonatomic, readonly) BOOL initializationFailed;

- (BOOL)start;
- (void)stopAndRestoreMouseMode:(BOOL)restoreMouseMode;
- (BOOL)reinitializeActiveDevice;
- (void)handleSystemWillSleep;
- (void)handleSystemDidWake;

/* Non-destructive diagnostic probe (does not alter device mode or post events). */
+ (int)runProbe;

@end

NS_ASSUME_NONNULL_END
