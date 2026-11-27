//
//  TSEventFetcher.h
//  触摸事件注入器：把 SpringBoard 层收到的 HID 触摸转成 UITouch 并派发给浮层进程。
//

#import <UIKit/UIKit.h>

@interface TSEventFetcher : NSObject

+ (NSInteger)receiveAXEventID:(NSInteger)eventId
           atGlobalCoordinate:(CGPoint)coordinate
               withTouchPhase:(UITouchPhase)phase
                     inWindow:(UIWindow *)window
                       onView:(UIView *)view;

@end
