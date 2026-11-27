# FloatWebPiP build5 变更与验证

- 保留签名版原有本地网页、尺寸设置与 sample-buffer PiP。
- 新增底部服务器菜单；用户自定义服务器 origin、API_TOKEN、目标网页和宽高。
- API_TOKEN 保存至设备钥匙串；支持创建远端会话、HLS 原生播放器及系统 PiP、停止 DELETE、迟到创建响应回收、错误后手动重连。
- 服务端提供 Docker/Compose、HTTPS 反代说明、独立 Chromium 渲染和 ffmpeg HLS、容量与固定 TTL 回收。
- 服务器与本地页面状态独立，不共享 Cookie；启动一种播放会停止另一种。

实际验证（Ubuntu 24.04 arm64）：
- npm test：10 passed、0 failed、1 skipped（真实集成检查另跑）。
- npm run test:integration：1 passed、0 failed。
- 真实 Chromium + ffmpeg 打开动态页面，无播放客户端请求 6.5 秒后清单推进、TS 哈希变化、解码 RGB 像素哈希变化；销毁后文件清空。
- 安装依赖首次遇到 apt 锁，待 ffmpeg 安装完成后再次安装成功。

尚待完成：
- macOS Xcode 编译、新增菜单/本地页启动与尺寸回归 UI 测试、IPA 打包。
- Docker 镜像构建和真实 HTTPS 服务器部署。
- iPhone 安装、画中画、切换 App/锁屏、网络中断与会话过期验收。

使用：部署 server，配置 HTTPS PUBLIC_BASE_URL 和随机 API_TOKEN；App 的服务器页填相同地址与密钥，再输入目标网页、连接并播放，点播放器 PiP 按钮。

服务默认 8fps、2 秒 HLS 片段、有数秒延迟；当前无网页声音和远程交互，WebSocket 被阻断。远端网页更新独立于 iPhone WKWebView，观看仍取决于网络与系统媒体播放状态。

源代码当前为 build5 / 1.1.1。本地是源码快照而非 git checkout。云端构建需上传变更到 Value793/FloatWebApp 并触发既有 Actions；尚未创建提交或推送。
