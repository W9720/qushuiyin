import Foundation

struct MediaItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let isVideo: Bool
    var cover: URL? = nil
    var title: String = ""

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
        case .noMedia: return "这个链接里没解析到视频或图片，换一个试试"
        }
    }
}

final class Extractor {

    static let shared = Extractor()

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
        let lower = link.lowercased()

        if lower.contains("douyin.com") || lower.contains("iesdouyin.com") {
            return try await douyin(link)
        }
        if lower.contains("tiktok.com") {
            return try await thirdParty(link)
        }
        if lower.contains("xiaohongshu.com") || lower.contains("xhslink.com") {
            return try await xiaohongshu(link)
        }
        if lower.contains(".mp4") || lower.contains(".mov") || lower.contains(".m3u8") {
            guard let u = URL(string: link) else { throw ExtractError.badLink }
            return [MediaItem(url: u, isVideo: true)]
        }
        if lower.contains(".jpg") || lower.contains(".jpeg") || lower.contains(".png") || lower.contains(".webp") {
            guard let u = URL(string: link) else { throw ExtractError.badLink }
            return [MediaItem(url: u, isVideo: false)]
        }
        return try await thirdParty(link)
    }

    // MARK: - 抖音

    private func douyin(_ link: String) async throws -> [MediaItem] {
        var id = Self.douyinId(from: link)
        if id == nil, let final = try? await finalURL(link) {
            id = Self.douyinId(from: final.absoluteString)
        }

        if let awemeId = id {
            if let html = try? await text("https://www.iesdouyin.com/share/video/\(awemeId)/") {
                let items = Self.parseRouterData(html)
                if !items.isEmpty { return items }
            }
            if let data = try? await data("https://www.iesdouyin.com/web/api/v2/aweme/iteminfo/?item_ids=\(awemeId)") {
                let items = Self.parseItemInfo(data)
                if !items.isEmpty { return items }
            }
        }
        return try await thirdParty(link)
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

    // MARK: - 解析 iesdouyin 分享页

    static func parseRouterData(_ html: String) -> [MediaItem] {
        guard let block = jsonBlock(after: "_ROUTER_DATA", in: html),
              let obj = jsonObject(block) else { return [] }
        return buildItems(from: obj)
    }

    static func parseItemInfo(_ data: Data) -> [MediaItem] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        return buildItems(from: obj)
    }

    static func buildItems(from obj: Any) -> [MediaItem] {
        var videos: [String] = []
        var images: [String] = []
        collect(from: obj, videos: &videos, images: &images, depth: 0)

        var result: [MediaItem] = []
        var seen = Set<String>()
        for v in videos where !seen.contains(v) {
            seen.insert(v)
            if let u = URL(string: v) {
                result.append(MediaItem(url: u, isVideo: true))
            }
        }
        if result.isEmpty {
            for i in images where !seen.contains(i) {
                seen.insert(i)
                if let u = URL(string: i) {
                    result.append(MediaItem(url: u, isVideo: false))
                }
            }
        }
        return result
    }

    static func collect(from obj: Any, videos: inout [String], images: inout [String], depth: Int) {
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
                        if let list = img["url_list"] as? [String], let first = list.first {
                            images.append(first)
                        }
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

    // MARK: - 小红书

    private func xiaohongshu(_ link: String) async throws -> [MediaItem] {
        let html = try await text(link)
        var items: [MediaItem] = []
        var seen = Set<String>()

        let videoPatterns = [
            "\"masterUrl\"\\s*:\\s*\"(http[^\"]+)\"",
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

        if items.isEmpty { throw ExtractError.noMedia }
        return items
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

    private func data(_ link: String) async throws -> Data {
        guard let u = URL(string: link) else { throw ExtractError.badLink }
        var req = URLRequest(url: u)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (d, _) = try await session.data(for: req)
            return d
        } catch {
            throw ExtractError.network
        }
    }

    // MARK: - 工具

    static func link(in text: String) -> String? {
        guard let m = firstMatch(pattern: "https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%\\-]+", in: text),
              m.count > 0 else { return nil }
        var s = m[0]
        let tails = ["，", "。", ",", ")", "）", "】", "\"", "'", "》"]
        var changed = true
        while changed {
            changed = false
            for t in tails where s.hasSuffix(t) {
                s.removeLast()
                changed = true
            }
        }
        return s.isEmpty ? nil : s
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
    }
}