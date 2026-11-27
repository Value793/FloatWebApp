//
//  FWOverlayRootViewController.h
//  浮层根控制器：承载 WKWebView + 标题栏 + 缩放手柄。
//

#import <UIKit/UIKit.h>
#import "FWOverlayPrefs.h"

NS_ASSUME_NONNULL_BEGIN

@interface FWOverlayRootViewController : UIViewController

/// 直接使用给定配置渲染浮窗；prefs 为空时从 UserDefaults 读取。
- (instancetype)initWithPrefs:(nullable FWOverlayPrefs *)prefs;

/// 重新读取网址与尺寸（主 App 修改设置后由通知触发）。
- (void)reloadFromPrefs;

/// 隐藏浮窗（锁屏或用户关闭时）。
- (void)setOverlayHidden:(BOOL)hidden;

@end

NS_ASSUME_NONNULL_END
