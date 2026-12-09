import SwiftUI
import UIKit

@main
struct QuShuiYinApp: App {
    init() {
        UITextView.appearance().backgroundColor = .clear
        UITextView.appearance().textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}