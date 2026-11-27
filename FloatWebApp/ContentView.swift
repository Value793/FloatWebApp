import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var settings: SettingsStore
    @State private var urlInput = ""
    @State private var running = false
    @State private var busy = false
    @State private var message = "输入网址后开启浮窗"
    @State private var alertMessage = ""
    @State private var showAlert = false
    @Environment(\.scenePhase) private var scenePhase

    private var maximumWidth: Double { max(150, min(500, Double(UIScreen.main.bounds.width))) }
    private var maximumHeight: Double { max(200, min(700, Double(UIScreen.main.bounds.height) - 40)) }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("网址")) {
                    TextField("https://example.com", text: $urlInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.done)
                }
                Section(header: Text("悬浮窗大小"), footer: Text("单位为屏幕逻辑点。浮窗中也可拖动右下角调整大小。")) {
                    Text("宽度：\(Int(settings.windowWidth)) pt")
                    Slider(value: $settings.windowWidth, in: 150...maximumWidth, step: 1)
                    Text("高度：\(Int(settings.windowHeight)) pt")
                    Slider(value: $settings.windowHeight, in: 200...maximumHeight, step: 1)
                }
                Section {
                    Button(running ? "应用网址与尺寸" : "开启悬浮窗", action: launch)
                        .disabled(busy)
                    Button("关闭悬浮窗", role: .destructive, action: stop)
                        .disabled(busy || !running)
                    if busy { ProgressView("正在处理…") }
                    Text(message).font(.footnote).foregroundColor(.secondary)
                }
                Section(header: Text("使用方法")) {
                    Text("开启后返回主屏幕或切换 App。拖动浮窗顶栏移动，拖右下角缩放，点 ✕ 关闭。")
                    Text("此版本使用 TrollStore 私有窗口接口，面向 iOS 16.1.1。进程状态只代表浮窗进程运行，显示与网页触摸效果以目标 iPhone 实测为准。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("作者：@ZX404")
                    .font(.footnote)
                    .foregroundColor(.gray)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(UIColor.systemGroupedBackground))
            }
            .navigationTitle("悬浮网页 · 巨魔版")
        }
        .navigationViewStyle(.stack)
        .onAppear {
            urlInput = settings.url
            settings.windowWidth = min(maximumWidth, max(150, settings.windowWidth))
            settings.windowHeight = min(maximumHeight, max(200, settings.windowHeight))
            refreshState()
        }
        .onChange(of: scenePhase) { phase in if phase == .active { refreshState() } }
        .alert("悬浮网页", isPresented: $showAlert) { Button("知道了", role: .cancel) {} }
            message: { Text(alertMessage) }
    }

    private func refreshState() {
        running = FWOverlayIsRunning()
        if let error = FWOverlayLastError(), !error.isEmpty { message = error }
        else { message = running ? "浮窗进程运行中，可切换 App 查看" : "浮窗已关闭" }
    }

    private func launch() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        settings.url = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = settings.normalizedURL() else {
            fail("请输入有效的 http 或 https 网站地址")
            return
        }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard FWPublishOverlaySettings(url.absoluteString, settings.windowWidth, settings.windowHeight) else {
            fail("保存浮窗设置失败，请检查 App 存储空间后重试")
            return
        }
        busy = true
        message = "正在启动浮窗进程…"
        guard FWStartOverlay() else {
            busy = false
            fail(FWOverlayLastError() ?? "浮窗启动失败，请确认使用 TrollStore 安装")
            return
        }
        checkLaunch(attempt: 0)
    }

    private func checkLaunch(attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if FWOverlayIsRunning() {
                busy = false
                refreshState()
            } else if let error = FWOverlayLastError(), !error.isEmpty {
                busy = false
                fail(error)
            } else if attempt < 15 {
                checkLaunch(attempt: attempt + 1)
            } else {
                busy = false
                fail("启动后未收到进程就绪状态。请确认通过 TrollStore 安装；若已安装，请记录 iOS 版本与错误现象。")
            }
        }
    }

    private func stop() {
        busy = true
        if !FWStopOverlay() { fail(FWOverlayLastError() ?? "停止浮窗失败") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            busy = false
            refreshState()
        }
    }

    private func fail(_ text: String) {
        message = text
        alertMessage = text
        showAlert = true
    }
}
