import SwiftUI
import AVKit
import UIKit
import Photos

// MARK: - 主界面

struct ContentView: View {
    @StateObject private var vm = ExtractViewModel()

    var body: some View {
        ZStack {
            BackgroundView()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    HeaderView()
                    InputCard(vm: vm)

                    if vm.isLoading {
                        LoadingCard()
                    }
                    if let msg = vm.errorMessage {
                        MessageCard(text: msg)
                    }
                    if !vm.items.isEmpty {
                        ResultCard(vm: vm)
                    }
                    TipCard()
                }
                .padding(.horizontal, 18)
                .padding(.top, 28)
                .padding(.bottom, 48)
            }

            if !vm.toast.isEmpty {
                VStack {
                    Spacer()
                    ToastView(text: vm.toast)
                        .padding(.bottom, 46)
                        .transition(.opacity)
                }
            }
        }
        .onAppear {
            vm.preparePermission()
        }
        .alert(isPresented: $vm.showPermissionAlert) {
            Alert(
                title: Text("需要相册权限"),
                message: Text("去设置里把「照片」权限打开，才能保存到相册"),
                primaryButton: .default(Text("去设置")) { vm.openSettings() },
                secondaryButton: .cancel(Text("知道了"))
            )
        }
    }
}

// MARK: - 背景

struct BackgroundView: View {
    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.09).ignoresSafeArea()
            LinearGradient(
                colors: [
                    Color(red: 0.35, green: 0.22, blue: 0.85).opacity(0.55),
                    Color(red: 0.10, green: 0.45, blue: 0.85).opacity(0.28),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            Circle()
                .fill(Color(red: 0.95, green: 0.30, blue: 0.60).opacity(0.22))
                .frame(width: 280, height: 280)
                .blur(radius: 70)
                .offset(x: 130, y: -230)
            Circle()
                .fill(Color(red: 0.20, green: 0.80, blue: 0.95).opacity(0.18))
                .frame(width: 240, height: 240)
                .blur(radius: 80)
                .offset(x: -140, y: 260)
        }
    }
}

// MARK: - 标题

struct HeaderView: View {
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                Text("一键去水印")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
            }
            Text("粘贴链接 · 一键提取无水印视频和图片")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.62))
        }
        .padding(.bottom, 6)
    }
}

// MARK: - 输入卡

struct InputCard: View {
    @ObservedObject var vm: ExtractViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("① 粘贴分享链接")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
                Button(action: { vm.pasteFromClipboard() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 12, weight: .semibold))
                        Text("粘贴")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(PlainButtonStyle())
            }

            ZStack(alignment: .topLeading) {
                if vm.linkText.isEmpty {
                    Text("把链接粘到这里，什么网站都行…")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.32))
                        .padding(.horizontal, 13)
                        .padding(.top, 18)
                }
                TextEditor(text: $vm.linkText)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(height: 96)
                    .padding(.horizontal, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )

            Button(action: { vm.run() }) {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text(vm.isLoading ? "提取中…" : "一键提取")
                        .font(.system(size: 17, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.55, green: 0.35, blue: 1.0), Color(red: 0.20, green: 0.55, blue: 1.0)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .shadow(color: Color(red: 0.45, green: 0.35, blue: 1.0).opacity(0.5), radius: 14, x: 0, y: 8)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(vm.isLoading)
            .opacity(vm.isLoading ? 0.65 : 1)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22)
                .fill(Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }
}

// MARK: - 加载

struct LoadingCard: View {
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
            Text("正在解析链接，请稍等…")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.8))
            Spacer()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
    }
}

// MARK: - 提示

struct MessageCard: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.orange.opacity(0.15)))
    }
}

// MARK: - 结果

struct ResultCard: View {
    @ObservedObject var vm: ExtractViewModel

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("② 提取成功")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
                Text("共 \(vm.items.count) 个")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.5))
            }

            if let first = vm.items.first, first.isVideo, vm.items.count == 1, first.headers.isEmpty {
                VideoPlayer(player: AVPlayer(url: first.url))
                    .frame(height: 250)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            if vm.items.count > 1 {
                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(vm.items) { item in
                        if item.isVideo {
                            ZStack {
                                Color.white.opacity(0.10)
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundColor(.white.opacity(0.85))
                            }
                            .frame(height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        } else {
                            AsyncImage(url: item.url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Color.white.opacity(0.10)
                            }
                            .frame(height: 96)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }

            // 真的按得动的保存按钮：按下立刻变「保存中」并禁用，避免以为没反应
            Button(action: { vm.saveAll() }) {
                HStack(spacing: 8) {
                    if vm.isSaving {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        Text(vm.saveProgress.isEmpty ? "保存中…" : vm.saveProgress)
                            .font(.system(size: 15, weight: .bold))
                    } else {
                        Image(systemName: "square.and.arrow.down.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(vm.savedCount > 0 ? "再保存一次" : "保存到相册")
                            .font(.system(size: 15, weight: .bold))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(vm.isSaving
                              ? Color(red: 0.16, green: 0.45, blue: 0.36)
                              : Color(red: 0.20, green: 0.62, blue: 0.45))
                )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(vm.isSaving)
            .simultaneousGesture(TapGesture().onEnded { vm.haptic() })

            Button(action: { vm.copyLinks() }) {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 13, weight: .bold))
                    Text("复制直链")
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

// MARK: - 说明

struct TipCard: View {
    private let rows: [(String, String)] = [
        ("checkmark.seal.fill", "什么链接都能试：抖音、快手、TikTok、小红书、B站、微博，其他网站也能抓"),
        ("checkmark.seal.fill", "视频直链（.mp4）、图片直链可以直接粘"),
        ("checkmark.seal.fill", "图片帖、图集能一次全部提取"),
        ("info.circle.fill", "第一次点保存要在弹窗里点「允许访问相册」"),
        ("info.circle.fill", "只保存你自己有权限保存的内容")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("使用说明")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.55))
            ForEach(0..<rows.count, id: \.self) { i in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: rows[i].0)
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 0.45, green: 0.75, blue: 1.0))
                        .padding(.top, 1)
                    Text(rows[i].1)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.04)))
    }
}

// MARK: - 小提示条

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
    }
}

// MARK: - 逻辑

@MainActor
final class ExtractViewModel: ObservableObject {
    @Published var linkText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil
    @Published var items: [MediaItem] = []
    @Published var toast: String = ""

    @Published var isSaving: Bool = false
    @Published var saveProgress: String = ""
    @Published var savedCount: Int = 0
    @Published var showPermissionAlert: Bool = false

    private var toastTask: Task<Void, Never>? = nil

    // 一进 App 就先问相册权限，这样点保存不会「第一下没反应」
    func preparePermission() {
        Task {
            let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            if status == .notDetermined {
                _ = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            }
        }
    }

    func pasteFromClipboard() {
        if let s = UIPasteboard.general.string, !s.isEmpty {
            linkText = s
        } else {
            showToast("剪贴板里没有文字")
        }
    }

    func haptic() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
    }

    func run() {
        let input = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            errorMessage = "先把分享链接粘贴进来"
            return
        }
        isLoading = true
        errorMessage = nil
        items = []
        savedCount = 0

        Task {
            do {
                let result = try await Extractor.shared.extract(from: input)
                self.items = result
                if result.isEmpty {
                    self.errorMessage = ExtractError.noMedia.errorDescription
                } else {
                    self.showToast("已提取 \(result.count) 个，点保存到相册")
                }
            } catch {
                if let e = error as? ExtractError {
                    self.errorMessage = e.errorDescription
                } else {
                    self.errorMessage = "解析失败，检查网络或换一个链接试试"
                }
            }
            self.isLoading = false
        }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    func saveAll() {
        guard !isSaving else { return }
        let list = items
        guard !list.isEmpty else { return }

        isSaving = true
        saveProgress = "准备中…"
        haptic()
        Task {
            var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            if status == .notDetermined {
                status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            }
            guard status == .authorized || status == .limited else {
                self.isSaving = false
                self.saveProgress = ""
                self.showPermissionAlert = true
                return
            }

            var ok = 0
            for (index, item) in list.enumerated() {
                self.saveProgress = "保存中 \(index + 1)/\(list.count)"
                if await self.save(item) { ok += 1 }
            }
            self.isSaving = false
            self.saveProgress = ""
            self.savedCount = ok

            if ok == list.count {
                self.showToast("已全部保存到相册 ✅")
            } else if ok > 0 {
                self.showToast("保存了 \(ok)/\(list.count) 个，其余的源地址可能失效了")
            } else {
                self.showToast("保存失败：网络或源地址失效，稍后再试")
            }
        }
    }

    private func save(_ item: MediaItem) async -> Bool {
        do {
            var req = URLRequest(url: item.url)
            for (key, value) in item.headers {
                req.setValue(value, forHTTPHeaderField: key)
            }
            let (tmp, _) = try await URLSession.shared.download(for: req)
            let ext = item.isVideo ? "mp4" : "jpg"
            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + ext)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.moveItem(at: tmp, to: dst)

            try await PHPhotoLibrary.shared().performChanges {
                if item.isVideo {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: dst)
                } else if let image = UIImage(contentsOfFile: dst.path) {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
            }
            try? FileManager.default.removeItem(at: dst)
            return true
        } catch {
            return false
        }
    }

    func copyLinks() {
        let text = items.map { $0.url.absoluteString }.joined(separator: "\n")
        UIPasteboard.general.string = text
        showToast("直链已复制，可以贴到浏览器下载")
    }

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled {
                self.toast = ""
            }
        }
    }
}