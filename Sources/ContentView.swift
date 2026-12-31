import SwiftUI
import AVKit
import AVFoundation
import UIKit
import Photos
import UniformTypeIdentifiers
import ImageIO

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
            // iOS 15 没有 scrollDismissesKeyboard，用 window 级手势兜住
            .dismissKeyboardOnTap()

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
    var headers: [String: String] = [:]

    @StateObject private var holder = PlayerHolder()

    // 显式构造器：本结构体含 private 存储属性，自动合成的 memberwise init 会降级为 private
    init(url: URL, headers: [String: String] = [:]) {
        self.url = url
        self.headers = headers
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
        // 抖音 CDN 校验 Referer，AVPlayerItem(url:) 发不出自定义头，
        // 用 AVURLAsset 的 HTTP 头选项带上，否则预览就是一块黑屏。
        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: url)
        } else {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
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

    private var liveCount: Int {
        vm.items.filter { $0.isLive }.count
    }

    private var allSelected: Bool {
        !vm.items.isEmpty && vm.selected.count == vm.items.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("② 提取成功")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                if liveCount > 0 {
                    Text("实况 \(liveCount)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 0.30, green: 0.85, blue: 0.62))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(red: 0.30, green: 0.85, blue: 0.62).opacity(0.16)))
                }
                Spacer()
                Text(imageCount > 0 && imageCount == vm.items.count
                     ? "共 \(vm.items.count) 张 · 已选 \(vm.selected.count)"
                     : "共 \(vm.items.count) 个 · 已选 \(vm.selected.count)")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.5))
            }

            // 多张时给「全选 / 全不选」一行，避免 15 张要一张张点
            if vm.items.count > 1 {
                HStack(spacing: 10) {
                    Button(action: { vm.toggleSelectAll() }) {
                        HStack(spacing: 5) {
                            Image(systemName: allSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12, weight: .bold))
                            Text(allSelected ? "全不选" : "全选")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(allSelected
                                         ? Color(red: 0.30, green: 0.85, blue: 0.62)
                                         : .white.opacity(0.75))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(PlainButtonStyle())
                    Spacer()
                    Text("点一下图就能勾选 / 取消")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.38))
                }
            }

            // 原来这里要求 headers.isEmpty 才给预览，但抖音解析结果必然带 Referer 头，
            // 条件永远不成立，导致「解析成功却看不到播放器」。改成带上请求头直接预览。
            if let first = vm.items.first, first.isVideo, vm.items.count == 1 {
                InlineVideoView(url: first.url, headers: first.headers)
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
                    .overlay(alignment: .topLeading) {
                        if first.isLive {
                            Text("实况")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                                .padding(8)
                        }
                    }
            }

            if vm.items.count > 1 {
                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(vm.items) { item in
                        cell(item)
                            .onTapGesture { vm.toggle(item) }
                    }
                }
            }

            // 真的按得动的保存按钮：按下立刻变「保存中」并禁用，避免以为没反应
            Button(action: { vm.saveSelected() }) {
                HStack(spacing: 8) {
                    if vm.isSaving {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        Text(vm.saveProgress.isEmpty ? "保存中…" : vm.saveProgress)
                            .font(.system(size: 15, weight: .bold))
                    } else {
                        Image(systemName: "square.and.arrow.down.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(vm.selected.isEmpty
                             ? "请先选图"
                             : "保存选中的 \(vm.selected.count) 个")
                            .font(.system(size: 15, weight: .bold))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(vm.isSaving || vm.selected.isEmpty
                              ? Color.white.opacity(0.12)
                              : Color(red: 0.20, green: 0.62, blue: 0.45))
                )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(vm.isSaving || vm.selected.isEmpty)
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

    @ViewBuilder
    private func cell(_ item: MediaItem) -> some View {
        let picked = vm.selected.contains(item.id)
        ZStack(alignment: .topTrailing) {
            if item.isVideo {
                ZStack {
                    Color.white.opacity(0.10)
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 26))
                        .foregroundColor(.white.opacity(0.85))
                }
                .frame(height: 96)
            } else {
                // 抖音图床校验 Referer，AsyncImage 带不了请求头会 403 显示空白，
                // 所以换成自己带 header 的加载器
                RemoteImage(url: item.url, headers: item.headers)
                    .frame(height: 96)
                    .frame(maxWidth: .infinity)
            }

            // 未选中时压一层暗罩，选中态一眼分得清
            if !picked {
                Color.black.opacity(0.45)
                    .frame(height: 96)
            }

            HStack(spacing: 3) {
                if item.isLive {
                    Text("实况")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                }
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(picked ? Color(red: 0.30, green: 0.85, blue: 0.62) : .white.opacity(0.85))
                    .background(Circle().fill(Color.black.opacity(0.35)).frame(width: 17, height: 17))
            }
            .padding(5)
        }
        .frame(height: 96)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(picked ? Color(red: 0.30, green: 0.85, blue: 0.62) : .clear, lineWidth: 2)
        )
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
    /// 用户勾选的条目。默认全选，用户可以点掉不想存的
    @Published var selected: Set<UUID> = []

    private var toastTask: Task<Void, Never>? = nil

    // 一进 App 就先问相册权限，这样点保存不会「第一下没反应」
    func preparePermission() {
        Task {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .notDetermined {
                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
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
        selected = []

        Task {
            do {
                let result = try await Extractor.shared.extract(from: input)
                self.items = result
                // 默认全选，用户想省事直接点保存即可
                self.selected = Set(result.map { $0.id })
                if result.isEmpty {
                    self.errorMessage = ExtractError.noMedia.errorDescription
                } else {
                    self.showToast("已提取 \(result.count) 个，可勾选后再保存")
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

    // MARK: 勾选

    func toggle(_ item: MediaItem) {
        haptic()
        if selected.contains(item.id) {
            selected.remove(item.id)
        } else {
            selected.insert(item.id)
        }
    }

    func toggleSelectAll() {
        haptic()
        if selected.count == items.count {
            selected = []
        } else {
            selected = Set(items.map { $0.id })
        }
    }

    /// 只保存被勾选的条目
    func saveSelected() {
        guard !isSaving else { return }
        let list = items.filter { selected.contains($0.id) }
        guard !list.isEmpty else {
            showToast("先勾选要保存的图片或视频")
            return
        }

        isSaving = true
        saveProgress = "准备中…"
        haptic()
        Task {
            var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .notDetermined {
                status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
            guard status == .authorized || status == .limited else {
                self.isSaving = false
                self.saveProgress = ""
                self.showPermissionAlert = true
                return
            }

            var ok = 0
            var downgraded = 0
            var reasons: [String] = []
            for (index, item) in list.enumerated() {
                self.saveProgress = "保存中 \(index + 1)/\(list.count)"
                let result = await self.save(item)
                if result.ok { ok += 1 }
                if item.isLive && result.liveDowngraded {
                    downgraded += 1
                    if !result.reason.isEmpty && !reasons.contains(result.reason) {
                        reasons.append(result.reason)
                    }
                }
            }
            self.isSaving = false
            self.saveProgress = ""
            self.savedCount = ok

            if ok == list.count && downgraded == 0 {
                self.showToast("已保存 \(ok) 个到相册 ✅")
            } else if ok == list.count {
                let detail = reasons.isEmpty ? "" : "（\(reasons.joined(separator: "、"))）"
                self.showToast("已保存 \(ok) 个，\(downgraded) 个实况退化为静图\(detail)")
            } else if ok > 0 {
                self.showToast("保存了 \(ok)/\(list.count) 个，其余的源地址可能失效了")
            } else {
                self.showToast("保存失败：网络或源地址失效，稍后再试")
            }
        }
    }

    /// 下载到临时文件并给出「按真实文件头嗅探」的扩展名。
    /// 下载失败返回 nil，外层按失败计数，不抛错中断整批保存。
    private func download(_ url: URL, headers: [String: String], isVideo: Bool) async -> URL? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (tmp, resp) = try? await URLSession.shared.download(for: req) else { return nil }
        // CDN 失效时会回 403/404 的错误页，不校验状态码就会把一段 HTML
        // 当成图片/视频存进相册（表现为「保存成功但相册里没有」或存进一张乱码图）
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }

        // 先落成无扩展名文件，嗅完再定名，避免扩展名和真实格式不符被相册静默丢弃
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try? FileManager.default.removeItem(at: raw)
        do {
            try FileManager.default.moveItem(at: tmp, to: raw)
        } catch {
            guard (try? FileManager.default.copyItem(at: tmp, to: raw)) != nil else { return nil }
            try? FileManager.default.removeItem(at: tmp)
        }

        let ext = Self.fileExtension(for: raw, isVideo: isVideo)
        let dst = raw.appendingPathExtension(ext)
        try? FileManager.default.removeItem(at: dst)
        guard (try? FileManager.default.moveItem(at: raw, to: dst)) != nil else {
            try? FileManager.default.removeItem(at: raw)
            return nil
        }
        return dst
    }

    /// 保存结果：ok 是是否入库成功，liveDowngraded 表示实况组装失败退化成了静图
    struct SaveOutcome {
        var ok: Bool
        var liveDowngraded: Bool = false
        var reason: String = ""
    }

    private func save(_ item: MediaItem) async -> SaveOutcome {
        // 实况图：图和一段 3 秒视频都要落盘，再组装成系统认可的实况图资源对
        if item.isLive, let live = item.pairedVideo {
            // 图和动态片并发下载：实况要落两个文件，串行等于把网络时间翻倍
            async let photoTask = download(item.url, headers: item.headers, isVideo: false)
            async let videoTask = download(live, headers: item.headers, isVideo: true)
            let photoPath = await photoTask
            let videoPath = await videoTask
            defer {
                if let p = photoPath { try? FileManager.default.removeItem(at: p) }
                if let v = videoPath { try? FileManager.default.removeItem(at: v) }
            }
            guard let p = photoPath, let v = videoPath else {
                return SaveOutcome(ok: false, liveDowngraded: true)
            }

            // 关键：抖音原图/原视频不带动实况所需的元数据，
            // 必须补齐静图的 MakerNote 与视频的 still-image-time 轨，否则相册只认成静图。
            do {
                let pair = try await LivePhotoAssembler.assemble(photoURL: p, videoURL: v)
                defer {
                    try? FileManager.default.removeItem(at: pair.photo)
                    try? FileManager.default.removeItem(at: pair.video)
                }
                if await saveLivePhoto(photo: pair.photo, video: pair.video) {
                    return SaveOutcome(ok: true)
                }
                // 元数据都对了还是写不进去，说明相册拒绝，退回静图并提示
                let fallback = await saveStillFallback(p)
                return SaveOutcome(ok: fallback, liveDowngraded: true, reason: "相册拒绝写入实况")
            } catch {
                let reason = (error as? LocalizedError)?.errorDescription ?? "组装失败"
                let fallback = await saveStillFallback(p)
                return SaveOutcome(ok: fallback, liveDowngraded: true, reason: reason)
            }
        }

        guard let tmp = await download(item.url, headers: item.headers, isVideo: item.isVideo) else {
            return SaveOutcome(ok: false)
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        // 抖音图床的图是 webp，照片库对 webp 支持不稳（部分系统版本直接丢弃）。
        // 统一转成 JPEG 再入库，避免「保存成功但相册里没有」。
        if !item.isVideo, tmp.pathExtension.lowercased() == "webp",
           let jpg = Self.convertToJPEG(tmp) {
            defer { try? FileManager.default.removeItem(at: jpg) }
            return SaveOutcome(ok: await saveAsset(jpg, isVideo: false))
        }
        return SaveOutcome(ok: await saveAsset(tmp, isVideo: item.isVideo))
    }

    /// 任意格式静图转 JPEG（webp/heic/png 都吃）
    private static func convertToJPEG(_ url: URL) -> URL? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".jpg")
        try? FileManager.default.removeItem(at: dst)
        guard let dest = CGImageDestinationCreateWithURL(dst as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: dst)
            return nil
        }
        return dst
    }

    /// 实况退化时的静图兜底：原图可能是 webp，相册对 webp 支持不稳，
    /// 直接入库会出现「提示成功但相册没有」，所以先转 JPEG 再存。
    private func saveStillFallback(_ file: URL) async -> Bool {
        if file.pathExtension.lowercased() == "webp", let jpg = Self.convertToJPEG(file) {
            defer { try? FileManager.default.removeItem(at: jpg) }
            return await saveAsset(jpg, isVideo: false)
        }
        return await saveAsset(file, isVideo: false)
    }

    /// 普通图片 / 视频入库
    private func saveAsset(_ file: URL, isVideo: Bool) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            PHPhotoLibrary.shared().performChanges({
                if isVideo {
                    _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
                } else if PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: file) == nil,
                          let image = UIImage(contentsOfFile: file.path) {
                    // 极少数无法识别的格式再兜底走 UIImage
                    _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
            }, completionHandler: { ok, _ in
                cont.resume(returning: ok)
            })
        }
    }

    /// 实况图入库：creationRequestForAsset() + 两个 resource，
    /// 这是系统唯一认的实况图写入方式，只写图片会退化成一帧静止图。
    private func saveLivePhoto(photo: URL, video: URL) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.shouldMoveFile = false
                req.addResource(with: .photo, fileURL: photo, options: opts)
                req.addResource(with: .pairedVideo, fileURL: video, options: opts)
            }, completionHandler: { ok, _ in
                cont.resume(returning: ok)
            })
        }
    }

    /// 判定落盘扩展名：直接读文件头做嗅探（下载下来的临时文件常常没有扩展名），
    /// 嗅不出来再按媒体类型兜底。不猜错格式，避免相册导入时静默失败。
    private static func fileExtension(for url: URL, isVideo: Bool) -> String {
        if let head = magicBytes(of: url) {
            if head.count >= 8, head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 {
                // ftyp 后面四字节是品牌。heic/heix/mif1 这些是 HEIF 静图，
                // 一律当 mp4 会把它命名成 .mp4，相册按视频解析直接失败。
                let brand = head.count >= 12
                    ? (String(bytes: head[8..<12], encoding: .ascii) ?? "").lowercased()
                    : ""
                let heif: Set<String> = ["heic", "heix", "heim", "heis", "hevc",
                                        "hevx", "hevm", "mif1", "msf1", "avif"]
                if heif.contains(brand) { return "heic" }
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
