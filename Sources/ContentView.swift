import SwiftUI
import AVKit
import AVFoundation
import UIKit
import Photos
import UniformTypeIdentifiers

// MARK: - 主界面

struct ContentView: View {
    /// 启动动画是否结束（由 RootView 注入）。结束前不弹相册授权，避免系统弹窗压在启动动画上。
    @Environment(\.qsySplashFinished) private var splashFinished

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
            if splashFinished { vm.preparePermission() }
        }
        .onChange(of: splashFinished) { finished in
            if finished { vm.preparePermission() }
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
                Text(Brand.displayName)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
            }
            Text(Brand.tagline)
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
                    Text("我欲见你 又何惧一两个春秋...")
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

/// 内联播放器：AVPlayer 只建一次（@State 存引用类型会在每次 body 求值时重建实例），
/// 离开时暂停并清空，避免反复 new AVPlayer 造成的实例泄漏 / 黑屏
final class PlayerHolder: ObservableObject {
    let player = AVPlayer()
}

struct InlineVideoView: View {
    let url: URL

    @StateObject private var holder = PlayerHolder()

    // 显式构造器：本结构体含 private 存储属性，自动合成的 memberwise init 会降级为 private
    init(url: URL) {
        self.url = url
    }

    private var player: AVPlayer { holder.player }

    var body: some View {
        VideoPlayer(player: player)
            .onAppear { load() }
            .onChange(of: url) { _ in load() }
            .onDisappear {
                player.pause()
                player.replaceCurrentItem(with: nil)
            }
    }

    private func load() {
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }
}

/// 带请求头的图片加载器。
/// AsyncImage 无法附加 Referer，抖音/小红书图床会直接 403，
/// 图集就表现为「解析成功但缩略图全空白」。
struct RemoteImage: View {
    let url: URL
    var headers: [String: String] = [:]

    @State private var image: UIImage? = nil
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.white.opacity(0.10)
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if failed {
                Image(systemName: "photo")
                    .font(.system(size: 22))
                    .foregroundColor(.white.opacity(0.45))
            } else {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white.opacity(0.6)))
            }
        }
        .clipped()
        .task(id: url) { await load() }
    }

    private func load() async {
        if let cached = ImageCache.shared.object(forKey: url as NSURL) {
            image = cached
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            if let img = UIImage(data: data) {
                ImageCache.shared.setObject(img, forKey: url as NSURL)
                image = img
            } else {
                failed = true
            }
        } catch {
            failed = true
        }
    }
}

/// 缩略图内存缓存，图集翻来覆去重建时不用重复下载
final class ImageCache {
    static let shared: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 120
        return c
    }()
    private init() {}
}

struct ResultCard: View {
    @ObservedObject var vm: ExtractViewModel

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    }

    private var imageCount: Int {
        vm.items.filter { !$0.isVideo }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("② 提取成功")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
                if imageCount > 0 {
                    Text("共 \(vm.items.count) 张图")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.5))
                } else {
                    Text("共 \(vm.items.count) 个")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.5))
                }
            }

            if let first = vm.items.first, first.isVideo, vm.items.count == 1, first.headers.isEmpty {
                InlineVideoView(url: first.url)
                    .frame(height: 250)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            // 单张图也要给预览，不然图集只有 1 张时界面上什么都看不到
            if let first = vm.items.first, !first.isVideo, vm.items.count == 1 {
                RemoteImage(url: first.url, headers: first.headers)
                    .frame(height: 250)
                    .frame(maxWidth: .infinity)
                    .clipped()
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
                            // 抖音图床校验 Referer，AsyncImage 带不了请求头会 403 显示空白，
                            // 所以换成自己带 header 的加载器
                            RemoteImage(url: item.url, headers: item.headers)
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
        ("checkmark.seal.fill", "DEV BY@喜爱民谣"),
        ("checkmark.seal.fill", "欲其善其事必先利其器"),
        ("checkmark.seal.fill", "玫瑰的爱满街都泛滥 野草的情卑微如尘埃"),
        ("info.circle.fill", "第一次点保存要在弹窗里点「允许访问相册」"),
        ("info.circle.fill", "只保存你自己有权限保存的内容")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("声明")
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
            let ext = Self.fileExtension(for: tmp, isVideo: item.isVideo)
            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + ext)
            try? FileManager.default.removeItem(at: dst)
            // 跨卷 / 沙盒沙箱场景下 move 可能失败，退回拷贝，避免抛错中断保存
            do {
                try FileManager.default.moveItem(at: tmp, to: dst)
            } catch {
                try FileManager.default.copyItem(at: tmp, to: dst)
                try? FileManager.default.removeItem(at: tmp)
            }
            defer { try? FileManager.default.removeItem(at: dst) }

            let target = dst
            let isVideo = item.isVideo
            // 走回调版 performChanges（iOS 8+）+ continuation，
            // 不用 async 版本，彻底规避各档 SDK 可用性标注差异
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHPhotoLibrary.shared().performChanges({
                    // 统一走「文件 URL」入口：不把整张图解码进内存，避免大图 OOM 闪退
                    if isVideo {
                        _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: target)
                    } else if PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: target) == nil,
                              let image = UIImage(contentsOfFile: target.path) {
                        // 极少数无法识别的格式再兜底走 UIImage
                        _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                }, completionHandler: { ok, err in
                    if let err = err {
                        cont.resume(throwing: err)
                    } else if ok {
                        cont.resume()
                    } else {
                        cont.resume(throwing: ExtractError.noMedia)
                    }
                })
            }
            return true
        } catch {
            return false
        }
    }

    /// 判定落盘扩展名：直接读文件头做嗅探（下载下来的临时文件常常没有扩展名），
    /// 嗅不出来再按媒体类型兜底。不猜错格式，避免相册导入时静默失败。
    private static func fileExtension(for url: URL, isVideo: Bool) -> String {
        if let head = magicBytes(of: url) {
            if head.count >= 8, head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 {
                return "mp4"          // ftyp
            }
            if head.count >= 3, head[0] == 0xFF, head[1] == 0xD8, head[2] == 0xFF {
                return "jpg"          // JPEG SOI
            }
            if head.count >= 8, head[0] == 0x89, head[1] == 0x50, head[2] == 0x4E, head[3] == 0x47 {
                return "png"          // PNG
            }
            if head.count >= 2, head[0] == 0x47, head[1] == 0x49 {
                return "gif"          // GIF
            }
            if head.count >= 12, head[0] == 0x52, head[1] == 0x49, head[2] == 0x46, head[3] == 0x46,
               head[8] == 0x57, head[9] == 0x45, head[10] == 0x42, head[11] == 0x50 {
                return "webp"         // RIFF....WEBP
            }
        }
        if let type = UTType(filenameExtension: url.pathExtension),
           type.conforms(to: isVideo ? .movie : .image),
           let ext = type.preferredFilenameExtension {
            return ext
        }
        return isVideo ? "mp4" : "jpg"
    }

    /// 读文件前 16 字节
    private static func magicBytes(of url: URL) -> [UInt8]? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let d = try? fh.read(upToCount: 16), !d.isEmpty else { return nil }
        return [UInt8](d)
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
