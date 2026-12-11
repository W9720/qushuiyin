import SwiftUI
import UIKit

/// 点空白处收键盘。
///
/// 不用 `.simultaneousGesture`：它会把点击输入框的那一下也一起算进去，
/// 结果刚点进 TextEditor 键盘就被收掉，完全没法编辑。
/// 这里下沉到 UIKit，用 `cancelsTouchesInView = false` 的 window 级手势，
/// 并在 delegate 里把落在文本控件上的点击放行。
struct KeyboardDismissModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.background(KeyboardDismissHost())
    }
}

extension View {
    func dismissKeyboardOnTap() -> some View {
        modifier(KeyboardDismissModifier())
    }
}

private struct KeyboardDismissHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = HostView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class HostView: UIView {
        private var installed = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard !installed, let window = self.window else { return }
            installed = true
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
        }

        @objc private func handleTap() {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil, from: nil, for: nil
            )
        }
    }
}

extension KeyboardDismissHost.HostView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // 落在文本输入控件上的点击不拦，否则点一下输入框键盘就没了
        var node: UIView? = touch.view
        while let current = node {
            if current is UITextView || current is UITextField {
                return false
            }
            if let control = current as? UIControl, control.isUserInteractionEnabled {
                return false
            }
            node = current.superview
        }
        return true
    }
}
