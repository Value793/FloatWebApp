#import "FWOverlayAppDelegate.h"
#import "FWOverlayWindow.h"
#import "FWOverlayRootViewController.h"
#import "UIWindow+Private.h"
#import <objc/runtime.h>

@interface FWOverlayAppDelegate ()
@property (nonatomic, strong) id windowHost;
@end

@implementation FWOverlayAppDelegate
- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions
{
    FWOverlayPrefs *prefs = [FWOverlayPrefs loadFromStandardDefaults];
    self.window = [[FWOverlayWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = [[FWOverlayRootViewController alloc] initWithPrefs:prefs];
    self.window.windowLevel = 10000010;
    [self.window makeKeyAndVisible];
    Class hostClass = objc_getClass("SBSAccessibilityWindowHostingController");
    self.windowHost = [[hostClass alloc] init];
    SEL selector = NSSelectorFromString(@"registerWindowWithContextID:atLevel:");
    if (!self.windowHost || ![self.windowHost respondsToSelector:selector] ||
        ![self.window respondsToSelector:@selector(_contextId)]) {
        @throw [NSException exceptionWithName:@"FloatWebHostingError"
                         reason:@"系统窗口托管接口缺失" userInfo:nil];
    }
    unsigned int context = [self.window _contextId];
    double level = self.window.windowLevel;
    if (context == 0) {
        @throw [NSException exceptionWithName:@"FloatWebHostingError"
                         reason:@"系统窗口 context 尚未创建" userInfo:nil];
    }
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:"v@:Id"];
    NSInvocation *call = [NSInvocation invocationWithMethodSignature:signature];
    call.target = self.windowHost; // Keep the hosting controller alive with the delegate.
    call.selector = selector;
    [call setArgument:&context atIndex:2];
    [call setArgument:&level atIndex:3];
    [call invoke];
    return YES;
}
@end
