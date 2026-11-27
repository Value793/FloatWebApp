// Touch construction adapted from TrollSpeed/FakeTouch/KIF; see THIRD_PARTY_NOTICES.
#import "TSEventFetcher.h"
#import "UIEvent+Private.h"
#import "UIApplication+Private.h"
#import "UITouch-KIFAdditions.h"

@implementation TSEventFetcher
+ (NSInteger)receiveAXEventID:(NSInteger)eventId
          atGlobalCoordinate:(CGPoint)coordinate
              withTouchPhase:(UITouchPhase)phase
                    inWindow:(UIWindow *)window
                      onView:(UIView *)view
{
    // Initialize only after UIApplication exists. A +load touch pool crashes -check.
    static NSMutableDictionary<NSNumber *, UITouch *> *touches;
    if (!touches) touches = [NSMutableDictionary dictionary];
    NSNumber *key = @(eventId);
    UITouch *touch = touches[key];
    if (phase == UITouchPhaseBegan) {
        if (!view) return 0; // Preserve touches outside the floating content.
        touch = [[UITouch alloc] initAtPoint:coordinate inWindow:window onView:view];
        if (!touch) return 0;
        touches[key] = touch;
    } else if (!touch) {
        return 0;
    }
    [touch setLocationInWindow:coordinate];
    [touch setPhaseAndUpdateTimestamp:phase];
    UIApplication *application = UIApplication.sharedApplication;
    UIEvent *event = [application _touchesEvent];
    [event _clearTouches];
    for (UITouch *active in touches.allValues) {
        [event _addTouch:active forDelayedDelivery:NO];
    }
    [application sendEvent:event];
    if (phase == UITouchPhaseEnded || phase == UITouchPhaseCancelled) {
        [touches removeObjectForKey:key];
    } else {
        [touch setPhaseAndUpdateTimestamp:UITouchPhaseStationary];
    }
    return 1;
}
@end
