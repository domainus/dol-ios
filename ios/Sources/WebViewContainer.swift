import Foundation
import SwiftUI
import UIKit
import WebKit

@MainActor
final class ConsoleLogStore: ObservableObject {
    @Published private(set) var entries: [String] = []
    private let maxEntries = 300

    func append(_ level: String, message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] [\(level.uppercased())] \(message)"
        entries.append(line)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

struct WebViewContainer: UIViewRepresentable {
    let url: URL
    let reloadToken: UUID
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    let onSavedFile: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(modStore: modStore, logStore: logStore, onSavedFile: onSavedFile)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let weakHandler = WeakScriptMessageHandler(delegate: context.coordinator)
        contentController.add(weakHandler, name: "dolSave")
        contentController.add(weakHandler, name: "dolLog")

        let bridgeScript = WKUserScript(
            source: Self.bridgeJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(bridgeScript)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.067, green: 0.075, blue: 0.102, alpha: 1.0)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false

        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        context.coordinator.lastReloadToken = reloadToken
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        let modStore: ModStore
        let logStore: ConsoleLogStore
        let onSavedFile: (URL) -> Void
        var lastReloadToken: UUID = UUID()
        private var pendingDownloadDestination: URL?

        init(modStore: ModStore, logStore: ConsoleLogStore, onSavedFile: @escaping (URL) -> Void) {
            self.modStore = modStore
            self.logStore = logStore
            self.onSavedFile = onSavedFile
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "dolLog" {
                if let body = message.body as? [String: Any],
                   let level = body["level"] as? String,
                   let text = body["message"] as? String {
                    Task { @MainActor in
                        self.logStore.append(level, message: text)
                    }
                }
                return
            }

            if message.name == "dolSave" {
                guard let body = message.body as? [String: Any],
                      let filename = body["filename"] as? String,
                      let base64 = body["dataBase64"] as? String,
                      let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
                    return
                }
                Task { @MainActor in
                    if let savedURL = self.modStore.saveExportedData(data, suggestedFilename: filename) {
                        self.onSavedFile(savedURL)
                    }
                }
            }
        }

        // MARK: - WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.shouldPerformDownload {
                decisionHandler(.download)
                return
            }
            if let targetURL = navigationAction.request.url {
                let host = targetURL.host ?? ""
                if targetURL.scheme == "http" || targetURL.scheme == "https" {
                    if host != "127.0.0.1" && host != "localhost" && navigationAction.navigationType == .linkActivated {
                        UIApplication.shared.open(targetURL)
                        decisionHandler(.cancel)
                        return
                    }
                }
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            Task { @MainActor in
                self.logStore.append("error", message: "WebContent process terminated (likely memory pressure). Reloading...")
            }
            webView.reload()
        }

        private var provisionalRetryCount = 0

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            provisionalRetryCount = 0
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain,
               (nsErr.code == NSURLErrorCannotConnectToHost || nsErr.code == NSURLErrorNetworkConnectionLost),
               provisionalRetryCount < 3,
               let url = webView.url {
                provisionalRetryCount += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
                }
            } else {
                Task { @MainActor in
                    self.logStore.append("error", message: "Navigation failed: \(error.localizedDescription)")
                }
            }
        }

        // MARK: - WKDownloadDelegate

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            Task { @MainActor in
                self.modStore.ensureDirectories()
                let dest = self.modStore.savesDirectoryURL.appendingPathComponent(suggestedFilename)
                try? FileManager.default.removeItem(at: dest)
                self.pendingDownloadDestination = dest
                completionHandler(dest)
            }
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let dest = pendingDownloadDestination else { return }
            pendingDownloadDestination = nil
            Task { @MainActor in
                self.modStore.refreshSaves()
                self.modStore.statusBanner = "Saved to Files: saves/\(dest.lastPathComponent)"
                self.onSavedFile(dest)
            }
        }

        // MARK: - WKUIDelegate (JS alert / confirm / prompt for SugarCube & ModLoaderGui)

        private func topViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
            var top = keyWindow?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            return top
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard let presenter = topViewController() else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { tf in
                tf.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presenter.present(alert, animated: true)
        }
    }

    // Intercepts SugarCube 2 FileSaver (<a download> / blob:) exports and forwards JS errors to the native log panel.
    private static let bridgeJS = """
    (function() {
      if (window.__dolIOSBridgeInstalled) return;
      window.__dolIOSBridgeInstalled = true;

      function postLog(level, args) {
        try {
          var msg = Array.prototype.slice.call(args).map(function(a) {
            if (a instanceof Error) return a.stack || a.message;
            if (typeof a === 'object') {
              try { return JSON.stringify(a); } catch (_) { return String(a); }
            }
            return String(a);
          }).join(' ');
          window.webkit.messageHandlers.dolLog.postMessage({ level: level, message: msg });
        } catch (_) {}
      }

      ['warn', 'error'].forEach(function(lvl) {
        var orig = console[lvl];
        console[lvl] = function() {
          postLog(lvl, arguments);
          return orig && orig.apply(console, arguments);
        };
      });

      window.addEventListener('error', function(e) {
        postLog('error', [e.message + ' (' + (e.filename || '') + ':' + (e.lineno || 0) + ')']);
      });
      window.addEventListener('unhandledrejection', function(e) {
        postLog('error', ['Unhandled rejection:', e.reason]);
      });

      function sendBlobToNative(blob, filename) {
        var reader = new FileReader();
        reader.onloadend = function() {
          var result = String(reader.result || '');
          var comma = result.indexOf(',');
          var base64 = comma >= 0 ? result.slice(comma + 1) : result;
          window.webkit.messageHandlers.dolSave.postMessage({
            filename: filename || 'dol-save.save',
            dataBase64: base64
          });
        };
        reader.readAsDataURL(blob);
      }

      var origClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function() {
        try {
          var href = this.getAttribute('href') || this.href || '';
          if (this.hasAttribute('download') && (href.indexOf('blob:') === 0 || href.indexOf('data:') === 0)) {
            var filename = this.getAttribute('download') || 'dol-save.save';
            fetch(href).then(function(r) { return r.blob(); }).then(function(blob) {
              sendBlobToNative(blob, filename);
            }).catch(function(err) {
              postLog('error', ['Save bridge fetch failed:', err]);
            });
            return;
          }
        } catch (err) {
          postLog('error', ['Save bridge error:', err]);
        }
        return origClick.apply(this, arguments);
      };
    })();
    """
}
