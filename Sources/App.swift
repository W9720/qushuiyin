import SwiftUI
import UIKit

// MARK: - 品牌名（改这一行就能换 App 名字，全工程同步）
enum Brand {
    static let displayName = "簪花"
    static let tagline = "粘贴链接 · 一键提取无水印视频和图片"
}

// MARK: - 启动动画结束标记
// 用 Environment 传递（值类型，不涉及任何 actor 隔离），
// 这样 ContentView 不需要自定义 init，跨文件构造始终可用。
// key 名带前后缀，避免与未来系统新增的 EnvironmentValues 同名而编译失败。

private struct QSYSplashFinishedKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var qsySplashFinished: Bool {
        get { self[QSYSplashFinishedKey.self] }
        set { self[QSYSplashFinishedKey.self] = newValue }
    }
}

@main
struct QuShuiYinApp: App {
    init() {
        // 统一 TextEditor 外观（iOS 15～27 行为一致）
        UITextView.appearance().backgroundColor = .clear
        UITextView.appearance().textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @State private var showSplash = true

    var body: some View {
        ZStack {
            // 启动动画期间 splashFinished == false，ContentView 不会触发相册授权弹窗，
            // 避免系统权限弹窗压在启动动画上（iOS 15～27 行为一致）
            ContentView()
                .environment(\.qsySplashFinished, !showSplash)

            if showSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.45)) { showSplash = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
    }
}
