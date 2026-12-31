import Foundation
import UIKit
import WebKit

/// 抖音图集作品里，实况动态片（`images[i].video`）只出现在签名接口的响应里，
/// `a_bogus` 由页面 JS 现算。未签名的请求实测全部拿不到：
/// iteminfo 返回 11110、web/aweme/detail 返回 403、detail 与作者作品列表返回空体。
///
/// 这里开一个不上屏的 WKWebView 打开作品页，注入脚本截获 XHR / fetch 的响应体，
/// 从中取出 `images` 数组，用完立刻销毁，不做任何界面呈现。
final class DouyinWebProbe: NSObject, WKScriptMessageHandler {

    static let shared = DouyinWebProbe()

    private var webView: WKWebView?
    private var completion: (([[String: Any]]) -> Void)?
    private var settled = false
    private var timeoutWork: DispatchWorkItem?

    /// 页面脚本：包裹 XHR 与 fetch，凡响应体里带 "images" 的 JSON 都回传原生层。
    private static let hookJS = """
    (function () {
      function cap(url, text) {
        try {
          if (!url || typeof text !== 'string' || text.length < 50) return;
          if (text.indexOf('"images"') < 0) return;
          window.webkit.messageHandlers.cap.postMessage(text);
        } catch (e) {}
      }
      var rawOpen = XMLHttpRequest.prototype.open;
      var rawSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function (m, u) {
        this.__capUrl = u;
        return rawOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function () {
        var xhr = this;
        xhr.addEventListener('load', function () {
          cap(xhr.__capUrl || xhr.responseURL, xhr.responseText);
        });
        return rawSend.apply(this, arguments);
      };
      if (window.fetch) {
        var rawFetch = window.fetch;
        window.fetch = function () {
          var url = (arguments[0] && arguments[0].url) ? arguments[0].url : String(arguments[0]);
          return rawFetch.apply(this, arguments).then(function (resp) {
            resp.clone().text().then(function (t) { cap(url, t); }).catch(function () {});
            return resp;
          });
        };
      }
    })();
    """

    /// 打开作品页并等待截获，拿不到就返回空数组。completion 保证只调一次。
    func fetchImages(awemeId: String,
                     timeout: TimeInterval = 12,
                     completion: @escaping ([[String: Any]]) -> Void) {
        DispatchQueue.main.async {
            // 同一时刻只跑一个探测，避免互相覆盖回调
            guard self.webView == nil else {
                completion([])
                return
            }
            // 注释页与图文页路由不同，note 在实测里能正常出数据
            guard let url = URL(string: "https://www.douyin.com/note/\(awemeId)") else {
                completion([])
                return
            }

            self.completion = completion
            self.settled = false

            let controller = WKUserContentController()
            controller.add(self, name: "cap")
            controller.addUserScript(WKUserScript(source: Self.hookJS,
                                                  injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: false))

            let config = WKWebViewConfiguration()
            config.userContentController = controller
            config.allowsInlineMediaPlayback = true

            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844),
                                 configuration: config)
            view.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
                + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
            view.isHidden = true
            self.webView = view
            view.load(URLRequest(url: url))

            let work = DispatchWorkItem { [weak self] in self?.finish([]) }
            self.timeoutWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
        }
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "cap",
              let text = message.body as? String,
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let images = Self.extractImages(obj) else { return }

        // `aweme_detail` 就是最终答案：有没有动态片都以它为准。
        // 全静态的图集也能立刻收工，不必等满超时。
        if text.contains("\"aweme_detail\"") {
            finish(images)
            return
        }
        // 其他响应只要有一张带 video 就收工；全静态的继续等详情
        if images.contains(where: { ($0["video"] as? [String: Any]) != nil }) {
            finish(images)
        }
    }

    /// 递归找出第一个像样的 images 数组（每个元素都有 uri 或 url_list）
    private static func extractImages(_ obj: Any, depth: Int = 0) -> [[String: Any]]? {
        guard depth < 12 else { return nil }
        if let dict = obj as? [String: Any] {
            if let images = dict["images"] as? [[String: Any]], !images.isEmpty,
               images.allSatisfy({ $0["uri"] != nil || $0["url_list"] != nil }) {
                return images
            }
            for value in dict.values {
                if let found = extractImages(value, depth: depth + 1) { return found }
            }
        } else if let list = obj as? [Any] {
            for value in list {
                if let found = extractImages(value, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private func finish(_ images: [[String: Any]]) {
        guard !settled else { return }
        settled = true
        timeoutWork?.cancel()
        timeoutWork = nil
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "cap")
        webView = nil
        let block = completion
        completion = nil
        block?(images)
    }
}
