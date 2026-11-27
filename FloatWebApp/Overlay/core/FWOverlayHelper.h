//
//  FWOverlayHelper.h
//  主 App 侧调用的桥接接口：启动 / 停止 / 查询浮层进程。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 启动浮层进程（以 root persona 派生自身可执行文件 -overlay 分支）。
BOOL FWStartOverlay(void);

/// 停止浮层进程。
BOOL FWStopOverlay(void);

/// 浮层进程是否在运行。
BOOL FWOverlayIsRunning(void);

/// 最近一次启动失败的原因（无失败时为 nil）。
NSString * _Nullable FWOverlayLastError(void);

/// 通知已在运行的浮层重新读取网址与尺寸。
void FWReloadOverlay(void);

/// 让浮层进程自行退出（动画 + terminateWithSuccess）。
void FWDismissOverlay(void);

NS_ASSUME_NONNULL_END
