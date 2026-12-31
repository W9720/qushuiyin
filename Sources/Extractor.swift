import Foundation

struct MediaItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let isVideo: Bool
    var cover: URL? = nil
    var title: String = ""
    var headers: [String: String] = [:]
    /// 实况图（Live Photo）的动态部分。有值就说明这张图能按实况图存进相册。
    var pairedVideo: URL? = nil

    /// 是不是实况图
    var isLive: Bool { !isVideo && pairedVideo != nil }

    static func == (lhs: MediaItem, rhs: MediaItem) -> Bool {
        lhs.url.absoluteString == rhs.url.absoluteString
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(url.absoluteString)
    }
}

enum ExtractError: LocalizedError {
    case badLink
    case network
    case noMedia

    var errorDescription: String? {
        switch self {
        case .badLink: return "没找到链接，先复制分享链接再进来"
        case .network: return "网络连接失败，检查一下网络再试"
        case .noMedia: return "这个网址里没找到能下载的视频或图片，换一个链接试试"
        }
    }
}

/// 解析器：无状态（session 本身线程安全），显式标 Sendable 以便跨并发域调用
final class Extractor: @unchecked Sendable {

    static let shared = Extractor()

    enum Platform {
        case douyin, tiktok, xhs, kuaishou, weibo, bilibili, generic
    }

    private let session: URLSession
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 60
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1",
            "Accept-Language": "zh-CN,zh;q=0.9"
        ]
        session = URLSession(configuration: cfg)
    }

    // MARK: - 入口

    func extract(from input: String) async throws -> [MediaItem] {
        guard let link = Self.link(in: input) else { throw ExtractError.badLink }
        let platform = Self.platform(of: link)

        // 1. 平台专门解析
        if let items = try? await run(platform, link), !items.isEmpty {
            return items
        }
        // 2. 本身就是媒体直链
        if let items = try? await directMedia(link), !items.isEmpty {
            return items
        }
        // 3. 通用网页抓取（任何网站兜底）
        if let items = try? await scrape(link), !items.isEmpty {
            return items
        }
        // 4. 第三方通用解析
        if let items = try? await thirdParty(link), !items.isEmpty {
            return items
        }
        throw ExtractError.noMedia
    }

    private func run(_ platform: Platform, _ link: String) async throws -> [MediaItem] {
        switch platform {
        case .douyin: return try await douyin(link)
        case .tiktok: return try await thirdParty(link)
        case .xhs: return try await xiaohongshu(link)
        case .kuaishou: return try await kuaishou(link)
        case .weibo: return try await weibo(link)
        case .bilibili: return try await bilibili(link)
        case .generic: return try await generic(link)
        }
    }

    static func platform(of link: String) -> Platform {
        let l = link.lowercased()
        if l.contains("douyin.com") || l.contains("iesdouyin") { return .douyin }
        if l.contains("tiktok.com") { return .tiktok }
        if l.contains("xiaohongshu") || l.contains("xhslink") { return .xhs }
        if l.contains("kuaishou") || l.contains("chenzhongtech") { return .kuaishou }
        if l.contains("weibo") { return .weibo }
        if l.contains("bilibili") || l.contains("b23.tv") { return .bilibili }
        return .generic
    }

    // MARK: - 通用

    private func generic(_ link: String) async throws -> [MediaItem] {
        let final = (try? await finalURL(link)) ?? Self.fallbackURL(link, base: "https://example.com")
        if let items = try? await directMedia(final.absoluteString), !items.isEmpty {
            return items
        }
        let items = try await scrape(final.absoluteString)
        if items.isEmpty { throw ExtractError.noMedia }
        return items
    }

    /// 兜底 URL：原串不合法时退回一个确定能构造的地址，避免强制解包
    static func fallbackURL(_ link: String, base: String) -> URL {
        if let u = URL(string: link) { return u }
        if let u = URL(string: base) { return u }
        return URL(fileURLWithPath: "/")
    }

    /// 判断链接本身是不是 .mp4 / .jpg 这种直链
    private func directMedia(_ link: String) async throws -> [MediaItem] {
        guard let u = URL(string: link) else { return [] }

        let path = u.path.lowercased()
        if path.hasSuffix(".mp4") || path.hasSuffix(".mov") || path.hasSuffix(".m4v") {
            return [MediaItem(url: u, isVideo: true)]
        }
        if path.hasSuffix(".jpg") || path.hasSuffix(".jpeg") || path.hasSuffix(".png") || path.hasSuffix(".webp") || path.hasSuffix(".heic") {
            return [MediaItem(url: u, isVideo: false)]
        }

        var req = URLRequest(url: u)
        req.httpMethod = "HEAD"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (_, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() else {
            return []
        }
        let real = resp.url ?? u
        if type.hasPrefix("video") {
            return [MediaItem(url: real, isVideo: true)]
        }
        if type.hasPrefix("image") {
            return [MediaItem(url: real, isVideo: false)]
        }
        return []
    }

    /// 抓网页，从里面把视频/图片地址捞出来
    private func scrape(_ link: String) async throws -> [MediaItem] {
        let html = try await text(link)
        var videos: [String] = []
        var images: [String] = []
        var seen = Set<String>()

        func addVideo(_ raw: String) {
            let s = Self.unescape(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard s.hasPrefix("http"), !s.contains(".m3u8"), !seen.contains(s) else { return }
            seen.insert(s)
            videos.append(s)
        }

        func addImage(_ raw: String) {
            let s = Self.unescape(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard s.hasPrefix("http"), !seen.contains(s) else { return }
            seen.insert(s)
            images.append(s)
        }

        // og:video
        let ogVideoPatterns = [
            "<meta[^>]+property=[\"']og:video(?::url|:secure_url)?[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']og:video(?::url|:secure_url)?[\"']"
        ]
        for p in ogVideoPatterns {
            for m in Self.matches(pattern: p, in: html) where m.count > 1 { addVideo(m[1]) }
        }

        // <video src> / <source src>
        for m in Self.matches(pattern: "<video[^>]+src=[\"']([^\"']+)[\"']", in: html) where m.count > 1 { addVideo(m[1]) }
        for m in Self.matches(pattern: "<source[^>]+src=[\"']([^\"']+)[\"']", in: html) where m.count > 1 { addVideo(m[1]) }

        // JSON 里常见字段（只收 mp4）
        let keys = ["playAddr", "play_url", "playUrl", "video_url", "videoUrl", "masterUrl", "master_url", "hdUrl", "srcNoMark", "photoUrl", "videoSrc", "mp4"]
        for key in keys {
            let p = "\"\(key)\"\\s*:\\s*\"(https?:[^\"]+)\""
            for m in Self.matches(pattern: p, in: html) where m.count > 1 {
                let s = Self.unescape(m[1])
                if s.contains(".mp4") || s.contains(".mov") { addVideo(s) }
            }
        }

        // 裸的 mp4 地址
        for m in Self.matches(pattern: "(https?://[^\"'\\\\\\s<>]+\\.mp4[^\"'\\\\\\s<>]*)", in: html) where m.count > 1 {
            addVideo(m[1])
        }

        if videos.isEmpty {
            for m in Self.matches(pattern: "<meta[^>]+property=[\"']og:image[\"'][^>]+content=[\"']([^\"']+)[\"']", in: html) where m.count > 1 {
                addImage(m[1])
            }
            for m in Self.matches(pattern: "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']og:image[\"']", in: html) where m.count > 1 {
                addImage(m[1])
            }
        }

        var items: [MediaItem] = []
        for v in videos.prefix(10) {
            if let u = URL(string: v) { items.append(MediaItem(url: u, isVideo: true)) }
        }
        if items.isEmpty {
            for i in images.prefix(10) {
                if let u = URL(string: i) { items.append(MediaItem(url: u, isVideo: false)) }
            }
        }
        return items
    }

    // MARK: - 抖音

    private func douyin(_ link: String) async throws -> [MediaItem] {
        var id = Self.douyinId(from: link)
        var resolved = link
        if id == nil, let final = try? await finalURL(link) {
            resolved = final.absoluteString
            id = Self.douyinId(from: resolved)
        }

        if let awemeId = id {
            // ① APP feed 接口优先：这是唯一会下发图集实况动态片（images[i].video）的接口。
            // 分享页 _ROUTER_DATA 对图文作品把这块裁掉了，images[i] 只剩 uri/url_list/宽高。
            // 视频作品命中后立刻返回，不再打分享页、更不进实况探测，保证秒解析。
            var feedItems: [MediaItem] = []
            for aid in ["6383", "1128"] {
                for host in ["https://api5-normal-c-hl.amemv.com", "https://aweme.snssdk.com"] {
                    guard let feed = try? await data("\(host)/aweme/v1/feed/?aweme_id=\(awemeId)&aid=\(aid)",
                                                     referer: "https://www.douyin.com/") else { continue }
                    let items = Self.parseFeed(feed, awemeId: awemeId)
                    guard !items.isEmpty else { continue }
                    // 视频 / 带实况的图文：数据已经齐了，直接返回
                    if items.contains(where: { $0.isVideo }) { return Self.douyinHeaders(items) }
                    if items.contains(where: { $0.isLive }) { return Self.douyinHeaders(items) }
                    // 只有静态图的图文：留作兜底，再给实况探测一次机会
                    feedItems = items
                    break
                }
                if !feedItems.isEmpty { break }
            }

            // 图文（note / slides）和普通视频用的分享页不同，按短链解析出的真实路径优先，
            // 尽量一次请求命中，避免串行打三个页面。
            let order: [String] = resolved.contains("/slides/") ? ["slides", "note", "video"]
                : (resolved.contains("/note/") ? ["note", "slides", "video"]
                                               : ["video", "note", "slides"])
            let pages = order.map { "https://www.iesdouyin.com/share/\($0)/\(awemeId)/" }
            var fallback: [MediaItem] = feedItems
            // feed 已经给出图集就不要再打分享页：分享页对图文只给静态封面，
            // 动态片本来就取不到，多打一次纯属浪费一到两秒。
            if fallback.isEmpty {
                for page in pages {
                    guard let html = try? await text(page) else { continue }
                    let items = Self.parseRouterData(html)
                    guard !items.isEmpty else { continue }
                    // 三个分享页装的是同一个作品，取到第一个非空就够
                    fallback = items
                    break
                }
            }

            // 图集实况的死角：分享页把 images[i].video 裁掉了，feed 又没命中这条作品时，
            // 未签名的接口一个都取不到动态片（实测 iteminfo 11110、detail 403/空体、
            // 作者作品列表 0 条）。只对「纯图且没有实况」的图文作品才开探测，
            // 视频作品绝不进这里，否则每条视频都要白等一次超时。
            if !fallback.isEmpty,
               fallback.contains(where: { !$0.isVideo }),
               !fallback.contains(where: { $0.isLive }),
               let probed = await Self.probeImages(awemeId: awemeId) {
                let items = Self.buildItems(from: ["images": probed])
                if items.contains(where: { $0.isLive }) { return Self.douyinHeaders(items) }
            }
            if !fallback.isEmpty { return Self.douyinHeaders(fallback) }

            if let data = try? await data("https://www.iesdouyin.com/web/api/v2/aweme/iteminfo/?item_ids=\(awemeId)") {
                let items = Self.parseItemInfo(data)
                if !items.isEmpty { return Self.douyinHeaders(items) }
            }
        }
        if let items = try? await thirdParty(link), !items.isEmpty { return items }
        let items = try await scrape(link)
        if items.isEmpty { throw ExtractError.noMedia }
        return items
    }

    /// 抖音的图床和视频 CDN 都校验 Referer，不带就会 403，
    /// 表现就是「解析出来了但保存失败」，所以统一补上。
    static func douyinHeaders(_ items: [MediaItem]) -> [MediaItem] {
        items.map { it in
            var m = it
            m.headers["Referer"] = "https://www.douyin.com/"
            m.headers["User-Agent"] = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
            return m
        }
    }

    /// 用隐藏 WKWebView 取作品详情里的 images 数组（含实况动态片）。
    /// 页面加载慢或没等到响应就返回 nil，不影响主流程。
    static func probeImages(awemeId: String, timeout: TimeInterval = 12) async -> [[String: Any]]? {
        await withCheckedContinuation { (continuation: CheckedContinuation<[[String: Any]]?, Never>) in
            DouyinWebProbe.shared.fetchImages(awemeId: awemeId, timeout: timeout) { images in
                continuation.resume(returning: images.isEmpty ? nil : images)
            }
        }
    }

    static func douyinId(from text: String) -> String? {
        let patterns = [
            "/(?:video|note|slides)/(\\d{15,25})",
            "modal_id=(\\d{15,25})",
            "item_ids=(\\d{15,25})",
            "(\\d{19})"
        ]
        for p in patterns {
            if let m = firstMatch(pattern: p, in: text), m.count > 1, !m[1].isEmpty {
                return m[1]
            }
        }
        return nil
    }

    static func parseRouterData(_ html: String) -> [MediaItem] {
        guard let block = jsonBlock(after: "_ROUTER_DATA", in: html),
              let obj = jsonObject(block) else { return [] }
        return buildItems(from: obj)
    }

    static func parseItemInfo(_ data: Data) -> [MediaItem] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        return buildItems(from: obj)
    }

    /// 解析 APP feed 接口的返回。feed 会顺带返回一整屏别的作品，
    /// 必须先把目标作品单独摘出来，否则会把别人的视频也捡进来。
    static func parseFeed(_ data: Data, awemeId: String) -> [MediaItem] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["aweme_list"] as? [[String: Any]], !list.isEmpty else { return [] }
        // 必须精确命中目标作品：feed 返回的是一屏推荐流，目标作品不一定在列。
        // 曾经这里用 `?? list.first` 兜底，结果 feed 没命中时会拿别人的作品冒充，
        // 既可能给出错误内容，也会让实况判定跟着错。
        guard let item = list.first(where: { ($0["aweme_id"] as? String) == awemeId }) else {
            return []
        }
        // 实况标记：作品级或图片级 live_photo_type = 1 / clip_type = 5
        let imageList = (item["images"] as? [[String: Any]]) ?? []
        let liveHint = (item["live_photo_type"] as? Int) == 1
            || (item["clip_type"] as? Int) == 5
            || imageList.contains {
                ($0["live_photo_type"] as? Int) == 1 || ($0["clip_type"] as? Int) == 5
            }
        return buildItems(from: item, liveHint: liveHint)
    }

    static func buildItems(from obj: Any, liveHint: Bool = false) -> [MediaItem] {
        var videos: [String] = []
        var images: [(still: String, live: String?)] = []
        collect(from: obj, videos: &videos, images: &images, depth: 0)

        var result: [MediaItem] = []
        var seen = Set<String>()

        // 关键：图文作品（图集）在抖音里同时带 images 和一个合成视频的 play_addr，
        // 以前是「有视频就优先出视频」，导致图集被当成单条视频返回。
        // 这里改成有图先出图。
        if !images.isEmpty {
            // 实况图兜底：作品级 live_photo_type / clip_type 已明确标成实况，
            // 但 images[i].video 被接口裁掉（分享页 _ROUTER_DATA 就是裁的）时，
            // 才拿顶层那段 play_addr 顶上。
            // 不能再无条件「单图 + 有视频 = 实况」：图文作品的顶层 play_addr
            // 往往是配乐片或封面视频，硬配只会产出一个假的实况，保存时被判成静图。
            let liveFallback: URL? = (liveHint && images.count == 1 && images[0].live == nil)
                ? videos.first.flatMap { URL(string: $0) }
                : nil

            for i in images where !seen.contains(i.still) {
                seen.insert(i.still)
                guard let u = URL(string: i.still) else { continue }
                var item = MediaItem(url: u, isVideo: false)
                // 实况图：同一张图自带一段 3 秒动态视频，配对存进相册才是真实况
                if let live = i.live, let lv = URL(string: live) {
                    item.pairedVideo = lv
                } else if let lv = liveFallback {
                    item.pairedVideo = lv
                }
                result.append(item)
            }
            if !result.isEmpty { return result }
        }

        // 视频作品只出一条：collect 会把 play_addr / play_addr_h264 / download_addr
        // 以及 bit_rate 里每种清晰度的地址全捡出来，一个作品变成好几条，
        // 预览还容易撞上 HLS 或带水印的地址（放不出来）。这里直接挑唯一一条无水印直链。
        if let single = primaryVideoURL(from: obj) {
            return [MediaItem(url: single, isVideo: true)]
        }

        for v in videos where !seen.contains(v) {
            seen.insert(v)
            if let u = URL(string: v) {
                result.append(MediaItem(url: u, isVideo: true))
            }
        }
        return result
    }

    /// 从视频节点里挑唯一一条可播地址：优先无水印 play_addr，其次 h264，最后 download_addr。
    /// 只认 http(s) 的 mp4 直链，排除 HLS 与带水印地址——前者 AVPlayer 打不开，
    /// 后者存下来是带水印版本。
    static func primaryVideoURL(from obj: Any, depth: Int = 0) -> URL? {
        guard depth < 8 else { return nil }
        if let dict = obj as? [String: Any] {
            if let video = dict["video"] as? [String: Any], let url = pickFromVideoNode(video) {
                return url
            }
            for value in dict.values {
                if let found = primaryVideoURL(from: value, depth: depth + 1) { return found }
            }
        } else if let list = obj as? [Any] {
            for value in list {
                if let found = primaryVideoURL(from: value, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func pickFromVideoNode(_ video: [String: Any]) -> URL? {
        for key in ["play_addr_h264", "play_addr", "download_addr", "play_addr_265"] {
            guard let node = video[key] as? [String: Any],
                  let list = node["url_list"] as? [String] else { continue }
            for raw in list {
                if let url = cleanVideoURL(raw) { return url }
            }
        }
        return nil
    }

    private static func cleanVideoURL(_ raw: String) -> URL? {
        guard raw.hasPrefix("http") else { return nil }
        let clean = raw
            .replacingOccurrences(of: "playwm", with: "play")
            .replacingOccurrences(of: "&watermark=1", with: "")
        guard !clean.contains(".m3u8"), !clean.contains("watermark=1") else { return nil }
        return URL(string: clean)
    }

    static func collect(
        from obj: Any,
        videos: inout [String],
        images: inout [(still: String, live: String?)],
        depth: Int
    ) {
        guard depth < 40 else { return }
        if let dict = obj as? [String: Any] {
            for (key, value) in dict {
                if key == "play_addr" || key == "play_addr_h264" || key == "play_addr_265" {
                    if let d = value as? [String: Any],
                       let list = d["url_list"] as? [String],
                       let first = list.first {
                        let clean = first
                            .replacingOccurrences(of: "playwm", with: "play")
                            .replacingOccurrences(of: "&watermark=1", with: "")
                        videos.append(clean)
                    }
                    continue
                }
                if key == "images", let arr = value as? [[String: Any]] {
                    for img in arr {
                        guard let list = img["url_list"] as? [String], !list.isEmpty else { continue }
                        // 一条图通常给 webp / jpeg 多档。优先取 jpeg 或 heic：
                        // 静图要重编码进苹果相册，webp 多一道解码，失败面更大。
                        let still = list.first {
                            let l = $0.lowercased()
                            return l.contains("heic") || l.contains("jpeg") || l.contains(".jpg")
                        } ?? list[0]
                        // 实况动态片的位置各版客户端不一致（video / video_info / 甚至无嵌套），
                        // 所以整棵子树递归找，命中任何非图片后缀的播放地址都算。
                        let live = findVideoURL(in: img, depth: 0)
                        images.append((still: still, live: live))
                    }
                    continue
                }
                collect(from: value, videos: &videos, images: &images, depth: depth + 1)
            }
        } else if let arr = obj as? [Any] {
            for value in arr {
                collect(from: value, videos: &videos, images: &images, depth: depth + 1)
            }
        }
    }

    /// 从 video / video_info 结构里挖出无水印播放地址
    static func playURL(in dict: [String: Any]) -> String? {
        for key in ["play_addr", "play_addr_h264", "play_addr_265"] {
            if let d = dict[key] as? [String: Any],
               let list = d["url_list"] as? [String],
               let first = list.first, !first.isEmpty {
                return first
                    .replacingOccurrences(of: "playwm", with: "play")
                    .replacingOccurrences(of: "&watermark=1", with: "")
            }
        }
        if let list = dict["url_list"] as? [String], let first = list.first, !first.isEmpty,
           first.contains("http") {
            return first
        }
        return nil
    }

    /// 在单张图的结构里递归找「动态片」地址。
    /// 抖音实况图的视频挂在 images[i] 下的不同层级，各版本客户端不一致，
    /// 所以整棵子树扫一遍：只认明确是视频的字段，或带视频后缀的 URL。
    static func findVideoURL(in obj: Any, depth: Int) -> String? {
        guard depth < 8 else { return nil }
        if let dict = obj as? [String: Any] {
            // 优先看明确语义的字段
            for key in ["play_addr", "play_addr_h264", "play_addr_265"] {
                if let d = dict[key] as? [String: Any],
                   let list = d["url_list"] as? [String],
                   let first = list.first, !first.isEmpty {
                    return first
                        .replacingOccurrences(of: "playwm", with: "play")
                        .replacingOccurrences(of: "&watermark=1", with: "")
                }
            }
            // 再看 url_list 里有没有视频后缀的条目
            if let list = dict["url_list"] as? [String] {
                for u in list where isVideoLink(u) {
                    return u
                        .replacingOccurrences(of: "playwm", with: "play")
                        .replacingOccurrences(of: "&watermark=1", with: "")
                }
            }
            // 再按容器名精确下探：APP feed 接口里动态片固定在 images[i].video.play_addr，
            // 提前按名字找可以避免先把 interaction_stickers / mask_url_list 之类扫进来
            for key in ["video", "video_info", "video_play_addr", "video_download_addr"] {
                if let v = dict[key], let found = findVideoURL(in: v, depth: depth + 1) {
                    return found
                }
            }
            for (_, value) in dict {
                if let found = findVideoURL(in: value, depth: depth + 1) { return found }
            }
        } else if let arr = obj as? [Any] {
            for value in arr {
                if let found = findVideoURL(in: value, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    /// 判断一条 URL 是不是视频（图集的图是 webp/jpeg/heic，不能当动态片）
    static func isVideoLink(_ url: String) -> Bool {
        let lower = url.lowercased()
        if lower.contains(".mp4") || lower.contains(".mov") || lower.contains(".m3u8") {
            return true
        }
        // 抖音视频站常见标记
        if lower.contains("/play/") || lower.contains("video/tos") || lower.contains("aweme/v1/play") {
            return true
        }
        return false
    }

    // MARK: - 小红书

    private func xiaohongshu(_ link: String) async throws -> [MediaItem] {
        let html = try await text(link)
        var items: [MediaItem] = []
        var seen = Set<String>()

        let videoPatterns = [
            "\"masterUrl\"\\s*:\\s*\"(http[^\"]+)\"",
            "\"master_url\"\\s*:\\s*\"(http[^\"]+)\"",
            "\"url\"\\s*:\\s*\"(http[^\"]+?\\.mp4[^\"]*)\""
        ]
        for p in videoPatterns {
            for m in Self.matches(pattern: p, in: html) where m.count > 1 {
                let raw = Self.unescape(m[1])
                if let u = URL(string: raw), !seen.contains(raw) {
                    seen.insert(raw)
                    items.append(MediaItem(url: u, isVideo: true))
                }
            }
        }

        if items.isEmpty {
            let imgPatterns = [
                "\"urlDefault\"\\s*:\\s*\"(http[^\"]+)\"",
                "\"url\"\\s*:\\s*\"(http[^\"]+?sns-webpic[^\"]*)\""
            ]
            for p in imgPatterns {
                for m in Self.matches(pattern: p, in: html) where m.count > 1 {
                    let raw = Self.unescape(m[1])
                    if let u = URL(string: raw), !seen.contains(raw) {
                        seen.insert(raw)
                        items.append(MediaItem(url: u, isVideo: false))
                    }
                }
            }
        }

        if items.isEmpty {
            let fallback = (try? await scrape(link)) ?? []
            if !fallback.isEmpty { return fallback }
            throw ExtractError.noMedia
        }
        return items
    }

    // MARK: - 快手

    private func kuaishou(_ link: String) async throws -> [MediaItem] {
        let final = (try? await finalURL(link)) ?? Self.fallbackURL(link, base: "https://example.com")
        let s = final.absoluteString

        if let m = Self.firstMatch(pattern: "/short-video/([0-9A-Za-z_-]+)", in: s), m.count > 1 {
            let photoId = m[1]
            if let d = try? await data("https://v.m.chenzhongtech.com/fw/photo/\(photoId)"),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                var items: [MediaItem] = []
                if let mv = obj["mainMvUrls"] as? [[String: Any]],
                   let urlStr = mv.first?["url"] as? String,
                   let u = URL(string: urlStr) {
                    items.append(MediaItem(url: u, isVideo: true))
                }
                if let ext = obj["ext_params"] as? [String: Any],
                   let atlas = ext["atlas"] as? [String] {
                    for a in atlas {
                        if let u = URL(string: a) { items.append(MediaItem(url: u, isVideo: false)) }
                    }
                }
                if !items.isEmpty { return items }
            }
        }

        let items = try await scrape(s)
        if items.isEmpty { throw ExtractError.noMedia }
        return items
    }

    // MARK: - 微博

    private func weibo(_ link: String) async throws -> [MediaItem] {
        let html = try await text(link)
        var items: [MediaItem] = []
        var seen = Set<String>()

        for m in Self.matches(pattern: "\"(?:video_url|stream_url)\"\\s*:\\s*\"([^\"]+)\"", in: html) where m.count > 1 {
            var s = Self.unescape(m[1]).replacingOccurrences(of: "\\\\", with: "")
            if s.hasPrefix("//") { s = "https:" + s }
            guard s.hasPrefix("http"), !seen.contains(s), let u = URL(string: s) else { continue }
            seen.insert(s)
            var item = MediaItem(url: u, isVideo: true)
            item.headers = ["Referer": "https://weibo.com"]
            items.append(item)
        }

        if items.isEmpty {
            let fallback = (try? await scrape(link)) ?? []
            if !fallback.isEmpty { return fallback }
            throw ExtractError.noMedia
        }
        return items
    }

    // MARK: - 哔哩哔哩

    private func bilibili(_ link: String) async throws -> [MediaItem] {
        let final = (try? await finalURL(link)) ?? Self.fallbackURL(link, base: "https://www.bilibili.com")
        var bvid: String? = nil
        if let m = Self.firstMatch(pattern: "BV([0-9A-Za-z]{10})", in: final.absoluteString), m.count > 1 {
            bvid = "BV" + m[1]
        }
        guard let bv = bvid else { throw ExtractError.noMedia }

        guard let d1 = try? await data("https://api.bilibili.com/x/web-interface/view?bvid=\(bv)", referer: "https://www.bilibili.com"),
              let o1 = try? JSONSerialization.jsonObject(with: d1) as? [String: Any],
              let dataObj = o1["data"] as? [String: Any],
              let cid = dataObj["cid"] as? Int else {
            throw ExtractError.noMedia
        }

        let title = (dataObj["title"] as? String) ?? ""
        let pic = (dataObj["pic"] as? String) ?? ""

        guard let d2 = try? await data("https://api.bilibili.com/x/player/playurl?bvid=\(bv)&cid=\(cid)&qn=64&fnval=1&fourk=0", referer: "https://www.bilibili.com"),
              let o2 = try? JSONSerialization.jsonObject(with: d2) as? [String: Any],
              let d2data = o2["data"] as? [String: Any],
              let durl = d2data["durl"] as? [[String: Any]],
              let first = durl.first,
              let urlStr = first["url"] as? String,
              let u = URL(string: urlStr) else {
            throw ExtractError.noMedia
        }

        var item = MediaItem(url: u, isVideo: true)
        item.headers = ["Referer": "https://www.bilibili.com", "User-Agent": userAgent]
        item.title = title
        if !pic.isEmpty { item.cover = URL(string: pic) }
        return [item]
    }

    // MARK: - 第三方通用解析（TikTok 等）

    private func thirdParty(_ link: String) async throws -> [MediaItem] {
        let encoded = link.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? link
        guard let api = URL(string: "https://www.tikwm.com/api/?url=\(encoded)&hd=1") else {
            throw ExtractError.badLink
        }
        guard let d = try? await data(api.absoluteString) else { throw ExtractError.network }
        guard let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let payload = obj["data"] as? [String: Any] else {
            throw ExtractError.noMedia
        }

        var items: [MediaItem] = []
        if let play = payload["play"] as? String, let u = Self.absolute(play) {
            var m = MediaItem(url: u, isVideo: true)
            if let c = payload["cover"] as? String { m.cover = Self.absolute(c) }
            m.title = (payload["title"] as? String) ?? ""
            items.append(m)
        }
        if let imgs = payload["images"] as? [String] {
            for i in imgs {
                if let u = Self.absolute(i) {
                    items.append(MediaItem(url: u, isVideo: false))
                }
            }
        }
        if items.isEmpty { throw ExtractError.noMedia }
        return items
    }

    static func absolute(_ s: String) -> URL? {
        if s.hasPrefix("http") { return URL(string: s) }
        return URL(string: "https://www.tikwm.com" + s)
    }

    // MARK: - 网络

    private func finalURL(_ link: String) async throws -> URL {
        guard let u = URL(string: link) else { throw ExtractError.badLink }
        var req = URLRequest(url: u)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (_, resp) = try await session.data(for: req)
            return resp.url ?? u
        } catch {
            throw ExtractError.network
        }
    }

    private func text(_ link: String) async throws -> String {
        let d = try await data(link)
        return String(data: d, encoding: .utf8) ?? ""
    }

    private func data(_ link: String, referer: String? = nil) async throws -> Data {
        guard let u = URL(string: link) else { throw ExtractError.badLink }
        var req = URLRequest(url: u)
        // 解析链路最多串行几个请求，单个挂住不能拖住整体，压到 15 秒
        req.timeoutInterval = 15
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer = referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (d, resp) = try await session.data(for: req)
            // 403/404 也会带一段 HTML 回来，不校验状态码会把错误页当 JSON 解，
            // 白白多跑一轮 host/aid 组合
            if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw ExtractError.network
            }
            return d
        } catch {
            throw ExtractError.network
        }
    }

    // MARK: - 工具

    static func link(in text: String) -> String? {
        guard let m = firstMatch(pattern: "https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%\\-]+", in: text),
              let head = m.first, !head.isEmpty else { return nil }
        var s = head
        let tails = ["，", "。", ",", ")", "）", "】", "\"", "'", "》"]
        var changed = true
        while changed {
            changed = false
            for t in tails where s.hasSuffix(t) && !s.isEmpty {
                s.removeLast()
                changed = true
            }
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func firstMatch(pattern: String, in text: String) -> [String]? {
        let list = matches(pattern: pattern, in: text)
        return list.first
    }

    static func matches(pattern: String, in text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let ns = text as NSString
        let results = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return results.map { r in
            (0..<r.numberOfRanges).map { idx in
                let range = r.range(at: idx)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
        }
    }

    static func jsonBlock(after key: String, in html: String) -> String? {
        guard let keyRange = html.range(of: key) else { return nil }
        guard let start = html[keyRange.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < html.endIndex {
            let ch = html[index]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[start...index])
                    }
                }
            }
            index = html.index(after: index)
        }
        return nil
    }

    static func jsonObject(_ s: String) -> Any? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\u003D", with: "=")
            .replacingOccurrences(of: "\\u0026", with: "&")
    }
}