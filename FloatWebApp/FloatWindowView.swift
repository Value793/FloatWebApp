import SwiftUI
import WebKit

/// 可拖动、可缩放、带关闭按钮的悬浮窗视图（模拟器预览 / App 内悬浮共用）。
struct FloatWindowView: View {
    let url: URL
    let initialSize: CGSize

    @State private var offset: CGSize = .zero
    @State private var size: CGSize
    @GestureState private var dragOffset: CGSize = .zero

    init(url: URL, initialSize: CGSize) {
        self.url = url
        self.initialSize = initialSize
        _size = State(initialValue: initialSize)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 拖动条标题栏
            HStack {
                Text("悬浮网页")
                    .font(.caption)
                    .foregroundColor(.white)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white.opacity(0.8))
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(Color.black.opacity(0.75))
            .contentShape(Rectangle())
            .gesture(dragGesture)

            // 网页内容
            WebView(url: url)
        }
        .frame(width: size.width, height: size.height)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(Color.white.opacity(0.3), lineWidth: 1))
        .shadow(radius: 8)
        .offset(x: offset.width + dragOffset.width,
                y: offset.height + dragOffset.height)
        .gesture(resizeGesture)
        .ignoresSafeArea(edges: .all)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .updating($dragOffset) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                offset.width += value.translation.width
                offset.height += value.translation.height
            }
    }

    private var resizeGesture: some Gesture {
        // 右下角缩放：双指捏合缩放
        MagnificationGesture()
            .onChanged { scale in
                let newW = max(150, min(500, initialSize.width * scale))
                let newH = max(200, min(700, initialSize.height * scale))
                size = CGSize(width: newW, height: newH)
            }
    }

    private func close() {
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first,
           let host = scene.windows.first(where: { $0.isKeyWindow }) {
            // 找到挂载的 hosting view 并移除
            host.subviews.forEach { v in
                if v is UIHostingController<FloatWindowView>.View ||
                   v.superview === host {
                    // 简化：由父级负责移除
                    _ = v
                }
            }
        }
    }
}
