//
//  FWOverlayAppDelegate.h
//  浮层进程的 app delegate：建窗口、注册到 SpringBoard 的 accessibility window hosting。
//

#import <UIKit/UIKit.h>

@interface FWOverlayAppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

@end
