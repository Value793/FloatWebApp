import SwiftUI

/// 主页：输入网址 + 调节悬浮窗尺寸 + 打开悬浮窗按钮。
struct ContentView: View {
    @EnvironmentObject var settings: SettingsStore
    @State private var urlInput: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("网址") {
                    TextField("https://example.com", text: $urlInput)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }

                Section("悬浮窗大小") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("宽度：\(Int(settings.windowWidth)) pt")
                        Slider(value: $settings.windowWidth, in: 150...500, step: 10)
                        Text("高度：\(Int(settings.windowHeight)) pt")
                        Slider(value: $settings.windowHeight, in: 200...700, step: 10)
                    }
                }

                Section {
                    Button("打开悬浮窗") {
                        saveAndLaunch()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("悬浮网页")
            .onAppear {
                urlInput = settings.url
            }
        }
    }

    private func saveAndLaunch() {
        settings.url = urlInput
        guard let url = settings.normalizedURL() else { return }

        #if targetEnvironment(simulator)
        // 模拟器可直接在当前窗口内打开悬浮预览
        FloatPreview.open(url: url,
                          size: CGSize(width: settings.windowWidth, height: settings.windowHeight))
        #else
        // 真机：启动系统桌面悬浮（SpringBoard 上方的独立悬浮窗）
        DesktopFloatManager.shared.launch(url: url,
                                          size: CGSize(width: settings.windowWidth,
                                                       height: settings.windowHeight))
        #endif
    }
}
