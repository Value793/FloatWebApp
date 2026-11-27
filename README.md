# 悬浮网页 App（FloatWebApp）— TrollStore 无电脑打包版

一个 iOS 应用：打开后输入网址，网页以悬浮小窗显示；主页可设置悬浮窗大小。
适用于 **TrollStore** 安装，全程用手机操作，无需 Mac。

## 文件结构

```
FloatWebApp/
├── project.yml                    # XcodeGen 工程配置（云端自动生成 .xcodeproj）
├── .github/workflows/build.yml    # GitHub Actions 自动打包脚本
├── FloatWebApp/
│   ├── FloatWebAppApp.swift       # App 入口
│   ├── ContentView.swift          # 主页：网址 + 尺寸 + 启动
│   ├── SettingsStore.swift        # 设置持久化
│   ├── WebView.swift              # WKWebView 封装
│   ├── FloatWindowView.swift      # 可拖动/缩放/关闭的悬浮窗
│   ├── FloatPreview.swift         # 模拟器预览
│   ├── DesktopFloatManager.swift  # 真机桌面悬浮（独立 UIWindow）
│   └── Info.plist                 # 已配置 ATS 允许任意 http
```

## 无电脑打包 + 安装（TrollStore）

### 第 1 步：上传到 GitHub（用手机完成）

用手机浏览器登录 GitHub，新建一个空仓库 `FloatWebApp`，把本目录所有文件上传（或用 Working Copy / GitHub 官方 App 推送）。

### 第 2 步：触发云端打包

1. 进入仓库 → `Actions` 标签 → 点 `Build FloatWebApp IPA` → `Run workflow`。
2. macOS 云端会自动：装 XcodeGen → 生成 `.xcodeproj` → `xcodebuild archive` → 打包出 `FloatWebApp.ipa`。
3. 跑完后到该 workflow 的 `Artifacts` 下载 `FloatWebApp-IPA.zip`，解压得到 `FloatWebApp.ipa`。

### 第 3 步：装到 iPhone（TrollStore）

1. 把 `FloatWebApp.ipa` 传到目标 iPhone（AirDrop / 网盘 / 社交软件）。
2. 在 iPhone 打开 **TrollStore** → `+` / `Install` → 选 ipa。
3. 装好后桌面出现图标，点开即可。首次打开若提示不受信任：`设置 → 通用 → VPN与设备管理 → 信任`。

> TrollStore 永久签名，无需续签、重启不掉签。

## 能力说明

| 功能 | 状态 |
|------|------|
| 输入网址，网页悬浮显示 | ✅ |
| 主页滑块设置悬浮窗大小 | ✅ |
| 悬浮窗拖动 / 双指缩放 / 关闭 | ✅ |
| 应用内悬浮 | ✅ |
| 主屏桌面悬浮（回 Home 仍显示） | ✅ |
| 覆盖第三方 App（微信/游戏等） | ❌ 需越狱 + SpringBoard Tweak |

> iOS 系统级限制：任何 App（含 TrollStore 安装的）都无法把自己的窗口悬浮在其它 App 之上。
> 这是 iOS 安全模型，非签名所能突破；唯一解是越狱 + Tweak（见 `DesktopFloatManager.swift` 内注释路径）。
