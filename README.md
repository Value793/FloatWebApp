# FloatWeb — 悬浮网页双版本

输入自定义 http/https 网址，在主页调整尺寸，构建两个独立的 iPhone 安装包。最低编译目标为 iOS 15；巨魔浮窗的适配目标是 iOS 16.1.1 + TrollStore，尚需目标 iPhone 验证显示及触摸。

| 安装包 | 安装方式 | 工作方式 |
| --- | --- | --- |
| FloatWebApp.ipa | TrollStore | 独立浮窗进程、系统窗口托管、网页交互与拖动缩放 |
| FloatWebPiP.ipa | 用自己的有效证书重新签名，再安装 | 使用公开 AVKit 画中画展示网页图像，交互请回到 App |

两者 bundle ID 分别为 `com.yg.floatweb` 和 `com.yg.floatweb.pip`，可同时安装。

## 1.1.1 修订

- 修正画中画主页在两个尺寸输入框加入同一个视图之前激活约束引发的启动异常。
- 两个版本采用用户提供的方形图片作 AppIcon，由系统应用圆角。
- 巨魔版只在明确的浮窗辅助命令下读取配置路径和 HOME，避免普通启动参数串扰；持久化尺寸先排除非有限数值并钳位，防止转换时退出。
- 两个版本的云端构建先运行模拟器冷启动及再次启动检查；画中画版另检查尺寸保存，巨魔版检查无效网址提示及异常尺寸恢复。通过后才归档各自的安装包。模拟器测试不替代目标 iPhone 的签名安装、跨 App 触摸、系统 PiP 和后台行为验证。

## 构建

仓库 Actions → **Build FloatWebApp IPA** → **Run workflow**。两项 macOS job 独立归档，完成后下载 `FloatWebApp-IPA` 和 `FloatWebPiP-IPA`。每份产物含 IPA 及 SHA-256；失败时另有构建日志。

巨魔版本归档后用 macOS `codesign` 作 ad-hoc 签名，嵌入并核对私有 entitlements。TrollStore 安装时再处理 CoreTrust 签名。此 ad-hoc 签名不等同于 Apple 开发者证书。PiP 版本没有私有 entitlements、没有签名证书或 provisioning profile，交给用户的签名工具处理。

本机有 Xcode + XcodeGen 时，可运行 `xcodegen generate`，然后分别构建 `FloatWebApp` / `FloatWebPiP` scheme。构建目标只纳入各自源码；早期 SwiftUI 入口与应用内窗口示例保留作历史参考，不参与巨魔版编译。

## 巨魔版使用

1. 把 `FloatWebApp.ipa` 传到目标 iPhone，在 TrollStore 中安装。
2. 打开“悬浮网页”，填写网址，调整宽高，点“开启悬浮窗”。
3. 收到进程就绪状态后，回主屏幕或切换到其他 App 检查显示。
4. 拖动顶栏移动浮窗，右下角调整大小，双击顶栏轮换预设尺寸；⟳ 刷新，✕ 关闭。主页也可关闭。
5. 改网址或尺寸后点“应用网址与尺寸”。SpringBoard 重启后从主页重新开启。

启动失败会回读浮窗进程的错误。进程运行状态不证明 WindowServer 已显示或触摸路由正常；这些行为需目标机确认。普通证书安装应选择 PiP 版。浮窗输入法、旋转、网站视频/DRM及需要摄像头麦克风的页面未作实机验证，当前按竖屏设计。

## 画中画版使用

1. 用支持的侧载工具及自己的有效证书签名 `FloatWebPiP.ipa`，安装后打开“网页画中画”。
2. 输入网址，载入网页；主页设置的是网页视口宽高。
3. 点“开始画中画”，等系统小窗出现，再切换 App。
4. PiP 的位置与最终尺寸由 iOS 管理。回到 App 可点按、输入、滚动网页，停止后释放会话。

画中画显示网页快照，目标采样约 2 帧/秒。iOS 在后台可能暂停 WKWebView 或快照回调，因此可能只保留最后一帧。受保护视频、部分 GPU 内容和系统禁止快照的页面可能显示空白。这一版本不承诺后台实时网页浏览，也不把主页视口尺寸表述为任意系统浮窗尺寸。

## 实现与来源

巨魔版入口为 `FloatWebApp/Overlay/core/main.m`：普通启动进入 UIKit 主页，`-overlay` 分支启动独立进程。主页把设置写入自身容器内的显式配置文件，将路径传给浮窗进程；root 写回时保留原文件所有者。私有框架和函数在运行时加载并检查，避免依赖非公开 SDK 链接存根。

跨 App 托管与触摸构造参考 [Lessica/TrollSpeed](https://github.com/Lessica/TrollSpeed/tree/a609be260c8261ead36509c3bc4ded8479da9c40)（MIT）、FakeTouch 和 [KIF](https://github.com/kif-framework/KIF)（Apache-2.0）。保留的来源说明与许可证见 `THIRD_PARTY_NOTICES.md` 和 `LICENSE-KIF.txt`；修改过的第三方文件在说明中列出。

PiP 版本仅用公开 API，细节见 `FloatWebPiP/README.md`。

## 验证范围

云端编译、归档、签名权限核对、IPA 结构/CRC 校验与 SHA-256 属于可自动验证的项目。iPhone 上的实际安装、浮窗覆盖、网页触摸、后台驻留和 PiP 连续刷新需另行实机验证。仓库与安装包不包含开发者证书、GitHub 凭据或用户网页账号。
