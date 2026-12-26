import Foundation
import SwiftUI
import UIKit
import WebKit

@MainActor
final class ConsoleLogStore: ObservableObject {
    @Published private(set) var entries: [String] = []
    private let maxEntries = 300

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func append(_ level: String, message: String) {
        let line = "[\(Self.timeFormatter.string(from: Date()))] [\(level.uppercased())] \(message)"
        entries.append(line)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}

struct InGameSaveSlot: Identifiable, Codable, Equatable {
    let kind: String // "autosave" or "slot"
    let index: Int
    let title: String
    let dateMs: Double
    let occupied: Bool

    var id: String { "\(kind)-\(index)" }

    var label: String {
        kind == "autosave" ? "Autosave" : "Slot \(index + 1)"
    }

    var date: Date? {
        dateMs > 0 ? Date(timeIntervalSince1970: dateMs / 1000.0) : nil
    }
}

@MainActor
final class WebViewBridge: ObservableObject {
    weak var webView: WKWebView?

    func applyResponsiveLayout(
        scale: Double,
        iPadReadingLayout: Bool,
        twoFingerSidebarGesture: Bool = true,
        numberKeyChoices: Bool = true
    ) {
        guard let webView else { return }
        let clampedScale = min(max(scale, 0.8), 1.5)
        let readingFlag = iPadReadingLayout ? "true" : "false"
        let swipeFlag = twoFingerSidebarGesture ? "true" : "false"
        let numKeyFlag = numberKeyChoices ? "true" : "false"
        let js = """
        window.__dolApplyResponsiveLayout && window.__dolApplyResponsiveLayout(\(clampedScale), \(readingFlag));
        window.__dolConfigureInput && window.__dolConfigureInput(\(swipeFlag), \(numKeyFlag));
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func toggleSidebar() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolToggleSidebar && window.__dolToggleSidebar();", completionHandler: nil)
    }

    func inspectSaveSlots() async -> [InGameSaveSlot] {
        guard let webView else { return [] }
        do {
            let result = try await webView.callAsyncJavaScript(
                "return await window.__dolInspectSaveSlots();",
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            guard let jsonStr = result as? String,
                  let data = jsonStr.data(using: .utf8) else {
                return []
            }
            return (try? JSONDecoder().decode([InGameSaveSlot].self, from: data)) ?? []
        } catch {
            return []
        }
    }

    func exportSingleSlot(kind: String, index: Int) async throws -> String {
        guard let webView else {
            throw NSError(domain: "DoLWebBridge", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not loaded yet."
            ])
        }
        let result = try await webView.callAsyncJavaScript(
            "return await window.__dolExportSingleSlot(kind, idx);",
            arguments: ["kind": kind, "idx": index],
            in: nil,
            contentWorld: .page
        )
        guard let jsonStr = result as? String, !jsonStr.isEmpty else {
            throw NSError(domain: "DoLWebBridge", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Slot is empty or SugarCube Save API is not ready."
            ])
        }
        return jsonStr
    }

    func importSingleSlot(kind: String, index: Int, slotJSON: String) async throws {
        guard let webView else {
            throw NSError(domain: "DoLWebBridge", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not loaded yet."
            ])
        }
        let result = try await webView.callAsyncJavaScript(
            "return await window.__dolImportSingleSlot(kind, idx, slotJSON);",
            arguments: ["kind": kind, "idx": index, "slotJSON": slotJSON],
            in: nil,
            contentWorld: .page
        )
        if let ok = result as? Bool, !ok {
            throw NSError(domain: "DoLWebBridge", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "Could not restore save into that slot."
            ])
        }
    }

    func deleteSingleSlot(kind: String, index: Int) async -> Bool {
        guard let webView else { return false }
        let res = try? await webView.callAsyncJavaScript(
            "return await window.__dolDeleteSingleSlot(kind, idx);",
            arguments: ["kind": kind, "idx": index],
            in: nil,
            contentWorld: .page
        )
        return (res as? Bool) ?? false
    }

    func exportCloudState() async throws -> String {
        guard let webView else {
            throw NSError(domain: "DoLWebBridge", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not loaded yet."
            ])
        }
        let result = try await webView.callAsyncJavaScript(
            "return await window.__dolExportCloudState();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = result as? String else {
            throw NSError(domain: "DoLWebBridge", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Failed to serialize game save storage."
            ])
        }
        return jsonString
    }

    func importCloudState(payloadJSON: String) async throws {
        guard let webView else {
            throw NSError(domain: "DoLWebBridge", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not loaded yet."
            ])
        }
        _ = try await webView.callAsyncJavaScript(
            "return await window.__dolImportCloudState(payload);",
            arguments: ["payload": payloadJSON],
            in: nil,
            contentWorld: .page
        )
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
    let effectiveScale: Double
    let iPadReadingLayout: Bool
    let twoFingerSidebarGesture: Bool
    let numberKeyChoices: Bool
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    @ObservedObject var bridge: WebViewBridge
    let onSavedFile: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            modStore: modStore,
            logStore: logStore,
            bridge: bridge,
            effectiveScale: effectiveScale,
            iPadReadingLayout: iPadReadingLayout,
            twoFingerSidebarGesture: twoFingerSidebarGesture,
            numberKeyChoices: numberKeyChoices,
            onSavedFile: onSavedFile
        )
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

        bridge.webView = webView
        context.coordinator.lastReloadToken = reloadToken
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        bridge.webView = webView
        context.coordinator.effectiveScale = effectiveScale
        context.coordinator.iPadReadingLayout = iPadReadingLayout
        context.coordinator.twoFingerSidebarGesture = twoFingerSidebarGesture
        context.coordinator.numberKeyChoices = numberKeyChoices

        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        } else {
            bridge.applyResponsiveLayout(
                scale: effectiveScale,
                iPadReadingLayout: iPadReadingLayout,
                twoFingerSidebarGesture: twoFingerSidebarGesture,
                numberKeyChoices: numberKeyChoices
            )
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        let modStore: ModStore
        let logStore: ConsoleLogStore
        let bridge: WebViewBridge
        var effectiveScale: Double
        var iPadReadingLayout: Bool
        var twoFingerSidebarGesture: Bool
        var numberKeyChoices: Bool
        let onSavedFile: (URL) -> Void
        var lastReloadToken: UUID = UUID()
        private var pendingDownloadDestination: URL?
        private var provisionalRetryCount = 0

        init(
            modStore: ModStore,
            logStore: ConsoleLogStore,
            bridge: WebViewBridge,
            effectiveScale: Double,
            iPadReadingLayout: Bool,
            twoFingerSidebarGesture: Bool,
            numberKeyChoices: Bool,
            onSavedFile: @escaping (URL) -> Void
        ) {
            self.modStore = modStore
            self.logStore = logStore
            self.bridge = bridge
            self.effectiveScale = effectiveScale
            self.iPadReadingLayout = iPadReadingLayout
            self.twoFingerSidebarGesture = twoFingerSidebarGesture
            self.numberKeyChoices = numberKeyChoices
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

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            provisionalRetryCount = 0
            let scale = effectiveScale
            let reading = iPadReadingLayout
            let swipe = twoFingerSidebarGesture
            let numKeys = numberKeyChoices
            Task { @MainActor in
                self.bridge.applyResponsiveLayout(
                    scale: scale,
                    iPadReadingLayout: reading,
                    twoFingerSidebarGesture: swipe,
                    numberKeyChoices: numKeys
                )
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain,
               (nsErr.code == NSURLErrorCannotConnectToHost || nsErr.code == NSURLErrorNetworkConnectionLost),
               provisionalRetryCount < 4,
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
                self.modStore.latestExportedSaveURL = dest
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

    // Native bridge:
    // 1. Responsive iPhone / iPad scaling + safe-area CSS
    // 2. Reliable SugarCube Save-to-Disk interception (anchor click, delegated click, saveAs)
    // 3. SugarCube IndexedDB + localStorage cloud sync export/import (excluding ModLoader zip caches)
    // 4. Console warning/error & ModLoader info log capture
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

      var origLog = console.log;
      console.log = function() {
        try {
          var first = arguments.length > 0 ? String(arguments[0]) : '';
          if (first.indexOf('ModLoader') !== -1 || first.indexOf('[ML]') !== -1) {
            postLog('info', arguments);
          }
        } catch (_) {}
        return origLog && origLog.apply(console, arguments);
      };

      window.addEventListener('error', function(e) {
        postLog('error', [e.message + ' (' + (e.filename || '') + ':' + (e.lineno || 0) + ')']);
      });
      window.addEventListener('unhandledrejection', function(e) {
        postLog('error', ['Unhandled rejection:', e.reason]);
      });

      // --- Responsive viewport & iPad scaling ---
      function ensureViewportMeta() {
        var head = document.head || document.documentElement;
        if (!head) return;
        var meta = document.querySelector('meta[name="viewport"]');
        if (!meta) {
          meta = document.createElement('meta');
          meta.name = 'viewport';
          head.appendChild(meta);
        }
        meta.content = 'width=device-width, initial-scale=1, maximum-scale=3, viewport-fit=cover';
      }

      window.__dolApplyResponsiveLayout = function(scale, iPadReadingLayout) {
        ensureViewportMeta();
        var root = document.documentElement;
        if (!root) return;
        var pct = Math.round((scale || 1.0) * 100);
        root.style.setProperty('--dol-ios-font-pct', pct + '%');
        root.classList.toggle('dol-ios-ipad-reading', !!iPadReadingLayout);

        var styleId = 'dol-ios-responsive-style';
        var style = document.getElementById(styleId);
        if (!style) {
          style = document.createElement('style');
          style.id = styleId;
          (document.head || document.documentElement).appendChild(style);
        }
        style.textContent = [
          ':root { -webkit-text-size-adjust: 100%; }',
          'html { font-size: var(--dol-ios-font-pct, 100%); }',
          'body {',
          '  padding-bottom: env(safe-area-inset-bottom, 0px);',
          '  padding-left: env(safe-area-inset-left, 0px);',
          '  padding-right: env(safe-area-inset-right, 0px);',
          '  overflow-x: hidden;',
          '}',
          '#ui-bar { padding-bottom: env(safe-area-inset-bottom, 0px); }',
          '@media (min-width: 740px) {',
          '  html.dol-ios-ipad-reading #passages {',
          '    max-width: 56rem;',
          '    margin-left: auto;',
          '    margin-right: auto;',
          '    padding-left: 1.25rem;',
          '    padding-right: 1.25rem;',
          '  }',
          '  html.dol-ios-ipad-reading #story {',
          '    padding-right: 1.5rem;',
          '  }',
          '}',
          '@media (max-width: 430px) {',
          '  button, a.link-internal, .macro-button {',
          '    min-height: 32px;',
          '  }',
          '}'
        ].join('\\n');
      };

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function() {
          window.__dolApplyResponsiveLayout(1.0, true);
        });
      } else {
        window.__dolApplyResponsiveLayout(1.0, true);
      }

      // --- Save-to-Disk interception ---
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

      function interceptAnchor(anchor) {
        if (!anchor || typeof anchor.hasAttribute !== 'function') return false;
        var href = anchor.getAttribute('href') || anchor.href || '';
        if (anchor.hasAttribute('download') && (href.indexOf('blob:') === 0 || href.indexOf('data:') === 0)) {
          var filename = anchor.getAttribute('download') || 'dol-save.save';
          fetch(href).then(function(r) { return r.blob(); }).then(function(blob) {
            sendBlobToNative(blob, filename);
          }).catch(function(err) {
            postLog('error', ['Save bridge fetch failed:', err]);
          });
          return true;
        }
        return false;
      }

      var origClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function() {
        try {
          if (interceptAnchor(this)) return;
        } catch (err) {
          postLog('error', ['Save bridge error:', err]);
        }
        return origClick.apply(this, arguments);
      };

      document.addEventListener('click', function(ev) {
        var el = ev.target && ev.target.closest ? ev.target.closest('a[download]') : null;
        if (el && interceptAnchor(el)) {
          ev.preventDefault();
          ev.stopPropagation();
        }
      }, true);

      // --- Cloud Save Sync (localStorage + SugarCube IndexedDB) ---
      function isModLoaderStorageKey(key) {
        var low = String(key || '').toLowerCase();
        return low.indexOf('modloader') !== -1 || low.indexOf('mod_data') !== -1 || low.indexOf('modzip') !== -1;
      }

      function isModLoaderDatabase(name) {
        var low = String(name || '').toLowerCase();
        return low.indexOf('modloader') !== -1 || low.indexOf('idb-keyval') !== -1 || low.indexOf('mod_') !== -1 || low.indexOf('cache') !== -1;
      }

      function dumpDatabase(dbName) {
        return new Promise(function(resolve) {
          var req = indexedDB.open(dbName);
          req.onerror = function() { resolve(null); };
          req.onsuccess = function() {
            var db = req.result;
            var storeNames = Array.prototype.slice.call(db.objectStoreNames || []);
            if (storeNames.length === 0) {
              db.close();
              resolve(null);
              return;
            }
            var out = { version: db.version, stores: {} };
            var pending = storeNames.length;
            storeNames.forEach(function(storeName) {
              try {
                var tx = db.transaction(storeName, 'readonly');
                var store = tx.objectStore(storeName);
                var records = [];
                var cursorReq = store.openCursor();
                cursorReq.onsuccess = function(ev) {
                  var cursor = ev.target.result;
                  if (cursor) {
                    try {
                      // Skip binary blobs/ArrayBuffers (e.g. cached mod zips)
                      var val = cursor.value;
                      if (!(val instanceof Blob) && !(val instanceof ArrayBuffer)) {
                        var encoded = JSON.stringify(val);
                        if (encoded && encoded.length < 4 * 1024 * 1024) {
                          records.push({ key: cursor.key, value: val });
                        }
                      }
                    } catch (_) {}
                    cursor.continue();
                  } else {
                    out.stores[storeName] = {
                      keyPath: store.keyPath,
                      autoIncrement: !!store.autoIncrement,
                      records: records
                    };
                    pending -= 1;
                    if (pending === 0) {
                      db.close();
                      resolve(out);
                    }
                  }
                };
                cursorReq.onerror = function() {
                  pending -= 1;
                  if (pending === 0) {
                    db.close();
                    resolve(out);
                  }
                };
              } catch (_) {
                pending -= 1;
                if (pending === 0) {
                  db.close();
                  resolve(out);
                }
              }
            });
          };
        });
      }

      function restoreDatabase(dbName, dbDump) {
        return new Promise(function(resolve) {
          if (!dbDump || !dbDump.stores) { resolve(true); return; }
          var storeNames = Object.keys(dbDump.stores);
          if (storeNames.length === 0) { resolve(true); return; }
          var delReq = indexedDB.deleteDatabase(dbName);
          delReq.onerror = delReq.onblocked = delReq.onsuccess = function() {
            var openReq = indexedDB.open(dbName, dbDump.version || 1);
            openReq.onupgradeneeded = function(ev) {
              var db = ev.target.result;
              storeNames.forEach(function(sName) {
                var spec = dbDump.stores[sName];
                if (!db.objectStoreNames.contains(sName)) {
                  var opts = {};
                  if (spec.keyPath !== null && spec.keyPath !== undefined) opts.keyPath = spec.keyPath;
                  if (spec.autoIncrement) opts.autoIncrement = true;
                  db.createObjectStore(sName, opts);
                }
              });
            };
            openReq.onerror = function() { resolve(false); };
            openReq.onsuccess = function() {
              var db = openReq.result;
              try {
                var tx = db.transaction(storeNames, 'readwrite');
                storeNames.forEach(function(sName) {
                  var store = tx.objectStore(sName);
                  var spec = dbDump.stores[sName];
                  (spec.records || []).forEach(function(rec) {
                    try {
                      if (spec.keyPath !== null && spec.keyPath !== undefined) {
                        store.put(rec.value);
                      } else {
                        store.put(rec.value, rec.key);
                      }
                    } catch (_) {}
                  });
                });
                tx.oncomplete = function() { db.close(); resolve(true); };
                tx.onerror = function() { db.close(); resolve(false); };
              } catch (_) {
                db.close();
                resolve(false);
              }
            };
          };
        });
      }

      window.__dolExportCloudState = async function() {
        var ls = {};
        for (var i = 0; i < localStorage.length; i++) {
          var k = localStorage.key(i);
          if (!k || isModLoaderStorageKey(k)) continue;
          ls[k] = localStorage.getItem(k);
        }

        var idb = {};
        if (typeof indexedDB !== 'undefined' && typeof indexedDB.databases === 'function') {
          try {
            var dbs = await indexedDB.databases();
            for (var j = 0; j < dbs.length; j++) {
              var name = dbs[j] && dbs[j].name;
              if (!name || isModLoaderDatabase(name)) continue;
              var dumped = await dumpDatabase(name);
              if (dumped) idb[name] = dumped;
            }
          } catch (err) {
            postLog('warn', ['IndexedDB export warning:', err]);
          }
        }
        return JSON.stringify({ localStorage: ls, indexedDB: idb });
      };

      window.__dolImportCloudState = async function(payloadJSON) {
        var parsed = JSON.parse(payloadJSON);
        if (parsed && parsed.localStorage) {
          var toRemove = [];
          for (var i = 0; i < localStorage.length; i++) {
            var k = localStorage.key(i);
            if (k && !isModLoaderStorageKey(k)) toRemove.push(k);
          }
          toRemove.forEach(function(k) { localStorage.removeItem(k); });
          Object.keys(parsed.localStorage).forEach(function(k) {
            if (!isModLoaderStorageKey(k)) {
              localStorage.setItem(k, parsed.localStorage[k]);
            }
          });
        }
        if (parsed && parsed.indexedDB && typeof indexedDB !== 'undefined') {
          var dbNames = Object.keys(parsed.indexedDB);
          for (var j = 0; j < dbNames.length; j++) {
            var dbName = dbNames[j];
            if (!isModLoaderDatabase(dbName)) {
              await restoreDatabase(dbName, parsed.indexedDB[dbName]);
            }
          }
        }
        return true;
      };

      // --- Feature #4: Per-Slot Save Inspector & Backup/Restore ---
      window.__dolInspectSaveSlots = async function() {
        var out = [];
        try {
          var SC = window.SugarCube;
          if (SC && SC.Save && typeof SC.Save.get === 'function') {
            var all = SC.Save.get();
            if (all) {
              var auto = all.autosave;
              out.push({
                kind: 'autosave',
                index: 0,
                title: (auto && auto.title) ? String(auto.title) : 'Empty',
                dateMs: (auto && auto.date) ? Number(auto.date) : 0,
                occupied: !!auto
              });
              var slots = Array.isArray(all.slots) ? all.slots : [];
              var count = Math.max(slots.length, 8);
              for (var i = 0; i < count; i++) {
                var s = slots[i];
                out.push({
                  kind: 'slot',
                  index: i,
                  title: (s && s.title) ? String(s.title) : 'Empty',
                  dateMs: (s && s.date) ? Number(s.date) : 0,
                  occupied: !!s
                });
              }
            }
          }
        } catch (err) {
          postLog('warn', ['Save slot inspection warning:', err]);
        }
        return JSON.stringify(out);
      };

      window.__dolExportSingleSlot = async function(kind, idx) {
        var SC = window.SugarCube;
        if (!SC || !SC.Save || typeof SC.Save.get !== 'function') return '';
        var all = SC.Save.get();
        if (!all) return '';
        var entry = (kind === 'autosave') ? all.autosave : (Array.isArray(all.slots) ? all.slots[idx] : null);
        if (!entry) return '';
        return JSON.stringify({
          schemaVersion: 1,
          kind: kind,
          index: idx,
          exportedAt: Date.now(),
          slot: entry
        });
      };

      window.__dolImportSingleSlot = async function(kind, idx, slotJSON) {
        var SC = window.SugarCube;
        if (!SC || !SC.Save || typeof SC.Save.get !== 'function') return false;
        var wrapped = JSON.parse(slotJSON);
        var entry = wrapped && wrapped.slot ? wrapped.slot : wrapped;
        if (!entry) return false;
        // Write directly through SugarCube storage key so all other slots remain untouched
        var saveObj = SC.Save.get();
        if (!saveObj) return false;
        if (kind === 'autosave') {
          saveObj.autosave = entry;
        } else {
          if (!Array.isArray(saveObj.slots)) saveObj.slots = [];
          saveObj.slots[idx] = entry;
        }
        if (SC.storage && typeof SC.storage.set === 'function') {
          SC.storage.set('saves', saveObj);
          return true;
        }
        return false;
      };

      window.__dolDeleteSingleSlot = async function(kind, idx) {
        try {
          var SC = window.SugarCube;
          if (!SC || !SC.Save) return false;
          if (kind === 'autosave' && SC.Save.autosave && typeof SC.Save.autosave.delete === 'function') {
            SC.Save.autosave.delete();
            return true;
          }
          if (SC.Save.slots && typeof SC.Save.slots.delete === 'function') {
            SC.Save.slots.delete(idx);
            return true;
          }
        } catch (err) {
          postLog('warn', ['Delete slot warning:', err]);
        }
        return false;
      };

      // --- Feature #6: iPad Hardware Keyboard 1-9 Choices + Two-Finger Sidebar Swipe ---
      window.__dolSwipeSidebarEnabled = true;
      window.__dolNumberKeysEnabled = true;

      window.__dolConfigureInput = function(swipeEnabled, numberKeysEnabled) {
        window.__dolSwipeSidebarEnabled = !!swipeEnabled;
        window.__dolNumberKeysEnabled = !!numberKeysEnabled;
      };

      window.__dolToggleSidebar = function() {
        var toggle = document.getElementById('ui-bar-toggle');
        if (toggle) {
          toggle.click();
          return true;
        }
        if (window.SugarCube && window.SugarCube.UIBar && typeof window.SugarCube.UIBar.stow === 'function') {
          var bar = document.getElementById('ui-bar');
          if (bar && bar.classList.contains('stowed')) {
            window.SugarCube.UIBar.unstow();
          } else {
            window.SugarCube.UIBar.stow();
          }
          return true;
        }
        return false;
      };

      document.addEventListener('keydown', function(ev) {
        if (!window.__dolNumberKeysEnabled) return;
        if (ev.metaKey || ev.ctrlKey || ev.altKey) return;
        var tag = (ev.target && ev.target.tagName) ? ev.target.tagName.toLowerCase() : '';
        if (tag === 'input' || tag === 'textarea' || tag === 'select' || (ev.target && ev.target.isContentEditable)) {
          return;
        }
        if (ev.key >= '1' && ev.key <= '9') {
          var num = parseInt(ev.key, 10) - 1;
          var container = document.getElementById('passages') || document.body;
          var links = container.querySelectorAll('a.link-internal, button.macro-button');
          var visible = [];
          for (var i = 0; i < links.length; i++) {
            var el = links[i];
            if (el.offsetParent !== null) visible.push(el);
          }
          if (visible[num]) {
            ev.preventDefault();
            visible[num].click();
          }
        }
      });

      var twoFingerStartX = null;
      var twoFingerStartY = null;
      document.addEventListener('touchstart', function(ev) {
        if (!window.__dolSwipeSidebarEnabled) return;
        if (ev.touches && ev.touches.length === 2) {
          twoFingerStartX = (ev.touches[0].clientX + ev.touches[1].clientX) / 2;
          twoFingerStartY = (ev.touches[0].clientY + ev.touches[1].clientY) / 2;
        } else {
          twoFingerStartX = null;
        }
      }, { passive: true });

      document.addEventListener('touchend', function(ev) {
        if (!window.__dolSwipeSidebarEnabled || twoFingerStartX === null) return;
        if (ev.changedTouches && ev.changedTouches.length > 0) {
          var dx = ev.changedTouches[0].clientX - twoFingerStartX;
          var dy = ev.changedTouches[0].clientY - twoFingerStartY;
          if (Math.abs(dx) > 65 && Math.abs(dx) > Math.abs(dy) * 1.5) {
            window.__dolToggleSidebar();
          }
        }
        twoFingerStartX = null;
      }, { passive: true });
    })();
    """
}
