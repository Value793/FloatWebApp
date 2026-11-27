# 网页画中画（普通签名版）

## build5：保留本地功能，新增服务器页面

底部「本地网页」保留现有 WKWebView 浏览、视口和快照 PiP；「服务器」为独立页面，可自定义服务器 origin、API 密钥、远端网页 URL、偶数视口宽高（240–1920，总面积不超过 2073600）。API 密钥保存到本机钥匙串，其余设置本机持久化。开始一种播放模式会停止另一种播放，页面状态仍保留。

先部署同工程 server/ 中的服务，填写有效 HTTPS 的 PUBLIC_BASE_URL 与 API_TOKEN。App 连接时调用 POST /sessions，首个 HLS 清单准备完毕后使用 AVPlayerViewController 播放；通过播放器内系统画中画按钮进入 PiP。停止时请求 DELETE，网络失败或系统结束 App 时由服务 TTL 回收。创建中停止会忽略旧响应并清理迟到会话，不以旧结果替换新播放。

服务端 Chromium 独立执行网页，后台画面更新不依赖 iPhone 的 WKWebView。远端登录状态不与本地浏览器共享；当前服务输出无声音、默认 8fps、HLS 有数秒延迟，不含远程鼠标键盘和 WebSocket 页面支持。iOS 网络、媒体播放和系统 PiP 条件仍影响观看，真实 iPhone 后台与锁屏表现待验收。服务器页面重新连接通过「停止并释放会话」后再「连接并播放」完成。

以下是原有本地模式的说明。


独立 UIKit App，最低 iOS 15，面向 iPhone 竖屏。使用系统公开的 sample-buffer Picture in Picture API，可由常规开发或分发证书签名。此目录没有 TrollStore 依赖、私有 entitlement 或桥接头。

输入完整的 `http://` / `https://` 地址并点“打开”。在主页输入网页视口宽、高后点“应用尺寸”；宽为 240–1920 点，高为 160–1920 点。下方 WKWebView 可直接点按、输入、缩放和滚动，整个逻辑视口按比例缩放以适应预览区域。应用视口、切换 PiP、系统浮窗调整尺寸及快照调度均保留当前页面，不触发强制重载；“打开”和新窗口链接是明确的导航操作。

点“开始画中画”后，App 激活播放音频会话，提交首帧并观察系统 `isPictureInPicturePossible`，就绪后才调用 `startPictureInPicture()`。页面上有真实可见的源预览层，请保持它在窗口中。点“停止”或关闭系统浮窗会停止快照、释放图像池并停用所持有的音频会话，网页仍保留在 App 内。

**浮窗本体展示网页图像。网页点按、输入和滚动要返回 App 操作。** 系统决定 PiP 的最终大小、位置、宽高比限制与控制按钮，主页设置的是网页布局视口，并非固定浮窗尺寸。

**后台网页可能被冻结或暂停快照，PiP 可能只保留最后一帧。** 音频后台模式和 PiP 没有给予 WKWebView 持续后台运行权限；这里没有静音音频循环、后台任务续期、私有权限注入或后台刷新承诺。正常情况下仅有一个逻辑在途快照；`takeSnapshot` 请求没有取消接口，5 秒超时后停止显示链调度，前台可废弃旧请求的结果并尝试一次替代快照，回到前台会重置这次恢复机会。旧请求继续计入实际未回调请求，连同替代请求总计最多两个；收到真实回调后才从实际计数移除，迟到的旧结果会被丢弃。回到前台后会尝试恢复更新。受保护视频、DRM、WebGL 和个别页面的截图内容取决于 WebKit/系统支持。

## 源码与状态处理

- `FloatWebPiPApp.swift`：独立 `@main`、UIApplicationDelegate 与主窗口；使用传统 AppDelegate 生命周期，不需要 SceneDelegate 或 storyboard。
- `PiPBrowserViewController.swift`：中文界面、严格 http/https 地址校验、视口设置持久化、可交互 WKWebView、导航与 HTTP 错误、网页进程终止提示；没有自动错误重载。
- `SnapshotFrameRenderer.swift`：可见 `AVSampleBufferDisplayLayer` 源视图、视口缩放、BGRA `CVPixelBufferPool`、带主机时钟 PTS 的 `CMSampleBuffer`。输出最大边约 1024 像素，使用偶数尺寸与最多 4 个图像缓冲，遇背压丢弃当次帧。
- `WebPictureInPictureCoordinator.swift`：`ContentSource(sampleBufferDisplayLayer:playbackDelegate:)`、主线程 `CADisplayLink` 快照调度，`preferredFrameRateRange` 以屏幕 `maximumFramesPerSecond` 为最大值与首选值，最低值为屏幕上限与 30 中较小者。该设置表示调度目标，实际快照帧率受 WebKit 截图速度、系统调度与渲染背压影响，并不保证达到屏幕刷新率。正常快照串行，超时替代期间实际未回调请求最多两个；另有 KVO 就绪检查、准备超时、播放/暂停、停止和音频中断清理、恢复 App 界面。后台网页是否继续运行仍由 iOS/WebKit 决定。
- `Info.plist`：构建变量形式的 bundle 标识/名称/版本，`UIBackgroundModes = [audio]`，允许 HTTP Web 内容，竖屏和 arm64。

五个必选 `AVPictureInPictureSampleBufferPlaybackDelegate` 方法均实现；直播时间范围在首帧前返回 `.invalid`，有画面后返回 `CMTimeRange(start: .zero, duration: .positiveInfinity)`，没有时间轴跳转。开始、暂停、停止及首帧状态变化调用 `invalidatePlaybackState()`；跳转请求始终调用 completion。同步播放状态查询由锁保护，WebKit、UIKit 与 AVKit 的变更在主队列执行。源层保留最后图像，停止后清空排队帧和像素池；后台无音频节目需要延续，后台音频禁止查询返回 true。

## 给工程集成方

本目录是普通签名 target 的唯一源目录，不要同时纳入 Overlay target 的另一个 `@main`。建议构建设置：

```yaml
IPHONEOS_DEPLOYMENT_TARGET: "15.0"
SWIFT_VERSION: "5.0"
TARGETED_DEVICE_FAMILY: "1"
GENERATE_INFOPLIST_FILE: NO
INFOPLIST_FILE: FloatWebPiP/Info.plist
PRODUCT_BUNDLE_IDENTIFIER: com.example.FloatWebPiP
PRODUCT_NAME: 网页画中画
MARKETING_VERSION: "1.0.0"
CURRENT_PROJECT_VERSION: "1"
SUPPORTED_PLATFORMS: "iphoneos iphonesimulator"
SUPPORTS_MACCATALYST: NO
SWIFT_OBJC_BRIDGING_HEADER: ""
CODE_SIGN_ENTITLEMENTS: ""
```

仅将四个 Swift 文件加入 Compile Sources；将 Info.plist 作为 target 的信息文件，README 排除出资源阶段。框架为 UIKit、WebKit、AVKit、AVFoundation、CoreMedia、CoreVideo（Swift 自动链接通常足够）。常规签名的 team、profile 与证书由工程/工作流选择，导出签名 IPA 的流程由上层工程负责。本目录没有 project.yml、GitHub Actions 或签名密钥。

## 设备验收清单与当前验证范围

历史 build3 已完成 CI 编译与启动检查；这些结果属于 build3，未据此认定当前 build5 改动已通过构建或真机验收。当前 build5 的 iOS 编译、签名导出及设备表现仍待验证。服务器 Node 常规测试 10 项与真实 Chromium/ffmpeg 动态 HLS 集成测试 1 项已通过，包含解码 RGB 像素变化与清理检查。用户自报设备为 iPhone 16 Pro Max、iOS 27.3，此设备与系统信息尚未独立核验。集成后应在支持 PiP 的真实 iPhone 上完成：

1. 验证 https、普通 http、错误协议、无主机、无效端口与空地址；验证尺寸上下界和非整数输入。
2. 打开可滚动页面，输入表单后修改视口并开始/停止 PiP，确认没有意外重载，源预览在屏幕中真实可见。
3. 验证首帧与系统就绪前等待、系统不允许 PiP 的错误提示、停止准备，以及运行中的关闭/暂停/恢复。
4. 验证前后台切换；记录后台持续刷新或最后一帧的实际表现，确认 UI 提示与实际情况一致。
5. 验证网络错误、HTTP 4xx/5xx、网页进程终止、快照错误、音频中断，以及系统浮窗返回 App。
6. 检查关闭 PiP 后显示链调度已停止，音频会话释放，第二次启动重新准备首帧；验证正常快照串行、5 秒超时替代与迟到回调丢弃，实际未回调请求始终最多两个。

## 已核对的公开 API

- [AVPictureInPictureSampleBufferPlaybackDelegate](https://developer.apple.com/documentation/avkit/avpictureinpicturesamplebufferplaybackdelegate)
- [sample-buffer ContentSource 初始化](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller/contentsource-swift.class/init(samplebufferdisplaylayer:playbackdelegate:))
- [实时播放时间范围](https://developer.apple.com/documentation/avkit/avpictureinpicturesamplebufferplaybackdelegate/pictureinpicturecontrollertimerangeforplayback(_:))
- [invalidatePlaybackState](https://developer.apple.com/documentation/avkit/avpictureinpicturecontroller/invalidateplaybackstate())
- [skipByInterval 与 completion](https://developer.apple.com/documentation/avkit/avpictureinpicturesamplebufferplaybackdelegate/pictureinpicturecontroller(_:skipbyinterval:completion:))
- [后台音频状态查询](https://developer.apple.com/documentation/avkit/avpictureinpicturesamplebufferplaybackdelegate/pictureinpicturecontrollershouldprohibitbackgroundaudioplayback(_:))

开始实现前已审视当前技能 catalog 与已装 host/MCP 工具：catalog 无 iOS 开发技能，Android phone MCP 与本任务无关，因此未加载不匹配技能，也未操作手机；使用 glob/read/edit/write 检查与实现、web_fetch 核对 Apple 公开文档。所有产物限制在 FloatWebPiP 目录；没有执行 bash、读取凭据、提交或推送。
