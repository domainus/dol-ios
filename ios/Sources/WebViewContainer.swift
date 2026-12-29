import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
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
        numberKeyChoices: Bool = true,
        appleThemeEnabled: Bool = true,
        themeAppearance: AppleThemeAppearance = .dark,
        readingFont: AppleReadingFont = .system,
        nativeUIEnabled: Bool = true,
        tapHapticsEnabled: Bool = true,
        passageTransitionsEnabled: Bool = true
    ) {
        guard let webView else { return }
        let clampedScale = min(max(scale, 0.8), 1.5)
        let readingFlag = iPadReadingLayout ? "true" : "false"
        let swipeFlag = twoFingerSidebarGesture ? "true" : "false"
        let numKeyFlag = numberKeyChoices ? "true" : "false"
        let themeFlag = appleThemeEnabled ? "true" : "false"
        let nativeFlag = nativeUIEnabled ? "true" : "false"
        let hapticFlag = tapHapticsEnabled ? "true" : "false"
        let transitionFlag = passageTransitionsEnabled ? "true" : "false"
        let js = """
        window.__dolApplyResponsiveLayout && window.__dolApplyResponsiveLayout(\(clampedScale), \(readingFlag));
        window.__dolConfigureInput && window.__dolConfigureInput(\(swipeFlag), \(numKeyFlag), \(hapticFlag));
        window.__dolApplyAppleTheme && window.__dolApplyAppleTheme(\(themeFlag), "\(themeAppearance.rawValue)", "\(readingFont.rawValue)", \(nativeFlag), \(transitionFlag));
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func clickMirroredButton(_ button: MirroredDOMButton) {
        guard let webView else { return }
        let escId = Self.jsEscape(button.id)
        let escKey = Self.jsEscape(button.normalizedKey)
        let escLabel = Self.jsEscape(button.label)
        webView.evaluateJavaScript(
            "window.__dolClickMirroredButton && window.__dolClickMirroredButton(\"\(escId)\", \"\(escKey)\", \"\(escLabel)\");",
            completionHandler: nil
        )
    }

    private static func jsEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
    }

    func closeActiveOverlay() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolCloseOverlay && window.__dolCloseOverlay();", completionHandler: nil)
    }

    func refreshHUD() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolScheduleHUD && window.__dolScheduleHUD(50);", completionHandler: nil)
    }

    func setPortraitAnimationStreaming(_ active: Bool) {
        guard let webView else { return }
        let flag = active ? "true" : "false"
        webView.evaluateJavaScript("window.__dolSetPortraitStream && window.__dolSetPortraitStream(\(flag));", completionHandler: nil)
    }

    func resetMenuScroll() {
        webView?.evaluateJavaScript("document.getElementById('customOverlayContent')?.scrollTo({top:0,behavior:'instant'})", completionHandler: nil)
    }

    func showGameInformation() {
        webView?.evaluateJavaScript("window.__dolGameInfo?.()", completionHandler: nil)
    }

    func toggleSidebar() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolToggleSidebar && window.__dolToggleSidebar();", completionHandler: nil)
    }

    func historyBack() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolHistoryBack && window.__dolHistoryBack();", completionHandler: nil)
    }

    func historyForward() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolHistoryForward && window.__dolHistoryForward();", completionHandler: nil)
    }

    func toggleErrorReporter() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__dolToggleErrorReporter && window.__dolToggleErrorReporter();", completionHandler: nil)
    }

    func openOverlay(key: String) {
        guard let webView else { return }
        let escaped = key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        webView.evaluateJavaScript("window.__dolOpenOverlayByKey && window.__dolOpenOverlayByKey(\"\(escaped)\");", completionHandler: nil)
    }

    func quickSave() async -> Result<String, Error> {
        guard let webView else {
            return .failure(NSError(domain: "DoLQuickSave", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not ready yet."
            ]))
        }
        do {
            let res = try await webView.callAsyncJavaScript(
                "return window.__dolQuickSave ? window.__dolQuickSave() : '';",
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            if let label = res as? String, !label.isEmpty {
                return .success(label)
            }
            return .failure(NSError(domain: "DoLQuickSave", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Quick Save is unavailable in this passage."
            ]))
        } catch {
            return .failure(error)
        }
    }

    func quickLoad() async -> Result<Void, Error> {
        guard let webView else {
            return .failure(NSError(domain: "DoLQuickSave", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Game view is not ready yet."
            ]))
        }
        do {
            let res = try await webView.callAsyncJavaScript(
                "return window.__dolQuickLoad ? window.__dolQuickLoad() : false;",
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            if let ok = res as? Bool, ok {
                return .success(())
            }
            return .failure(NSError(domain: "DoLQuickSave", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "No Quick Save found or restore failed."
            ]))
        } catch {
            return .failure(error)
        }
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

#if os(macOS)
typealias WebRepresentable = NSViewRepresentable
#else
typealias WebRepresentable = UIViewRepresentable
#endif

struct WebViewContainer: WebRepresentable {
    let url: URL
    let reloadToken: UUID
    let effectiveScale: Double
    let iPadReadingLayout: Bool
    let twoFingerSidebarGesture: Bool
    let numberKeyChoices: Bool
    let appleThemeEnabled: Bool
    let themeAppearance: AppleThemeAppearance
    let readingFont: AppleReadingFont
    let nativeUIEnabled: Bool
    let tapHapticsEnabled: Bool
    let passageTransitionsEnabled: Bool
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    @ObservedObject var hudState: GameHUDState
    @ObservedObject var bridge: WebViewBridge
    let onSavedFile: (URL) -> Void
    let onScrollChromeDimmed: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            modStore: modStore,
            logStore: logStore,
            hudState: hudState,
            bridge: bridge,
            effectiveScale: effectiveScale,
            iPadReadingLayout: iPadReadingLayout,
            twoFingerSidebarGesture: twoFingerSidebarGesture,
            numberKeyChoices: numberKeyChoices,
            appleThemeEnabled: appleThemeEnabled,
            themeAppearance: themeAppearance,
            readingFont: readingFont,
            nativeUIEnabled: nativeUIEnabled,
            tapHapticsEnabled: tapHapticsEnabled,
            passageTransitionsEnabled: passageTransitionsEnabled,
            onSavedFile: onSavedFile,
            onScrollChromeDimmed: onScrollChromeDimmed
        )
    }

    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateNSView(_ view: WKWebView, context: Context) { updateWebView(view, context: context) }
    #else
    func makeUIView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateUIView(_ view: WKWebView, context: Context) { updateWebView(view, context: context) }
    #endif

    private func makeWebView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let weakHandler = WeakScriptMessageHandler(delegate: context.coordinator)
        contentController.add(weakHandler, name: "dolSave")
        contentController.add(weakHandler, name: "dolLog")
        contentController.add(weakHandler, name: "dolHUD")
        contentController.add(weakHandler, name: "dolHaptic")
        contentController.add(weakHandler, name: "dolScroll")
        contentController.add(weakHandler, name: "dolPortraitFrame")

        let bridgeScript = WKUserScript(
            source: Self.bridgeJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(bridgeScript)
        contentController.addUserScript(Self.readingStyles)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .default()
        #if !os(macOS)
        config.allowsInlineMediaPlayback = true
        #endif
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        #if !os(macOS)
        webView.isOpaque = false
        let bg = UIColor(appleThemeEnabled ? themeAppearance.backdropColor : AppleThemeAppearance.dark.backdropColor)
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.alwaysBounceHorizontal = false
        #endif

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

    private func updateWebView(_ webView: WKWebView, context: Context) {
        bridge.webView = webView
        let newConfig = Coordinator.AppliedWebConfig(
            effectiveScale: effectiveScale,
            iPadReadingLayout: iPadReadingLayout,
            twoFingerSidebarGesture: twoFingerSidebarGesture,
            numberKeyChoices: numberKeyChoices,
            appleThemeEnabled: appleThemeEnabled,
            themeAppearance: themeAppearance,
            readingFont: readingFont,
            nativeUIEnabled: nativeUIEnabled,
            tapHapticsEnabled: tapHapticsEnabled,
            passageTransitionsEnabled: passageTransitionsEnabled
        )
        #if !os(macOS)
        let themeChanged = context.coordinator.lastAppliedConfig?.appleThemeEnabled != appleThemeEnabled
            || context.coordinator.lastAppliedConfig?.themeAppearance != themeAppearance
        if themeChanged {
            let bg = UIColor(appleThemeEnabled ? themeAppearance.backdropColor : AppleThemeAppearance.dark.backdropColor)
            webView.backgroundColor = bg
            webView.scrollView.backgroundColor = bg
        }
        #endif
        context.coordinator.effectiveScale = effectiveScale
        context.coordinator.iPadReadingLayout = iPadReadingLayout
        context.coordinator.twoFingerSidebarGesture = twoFingerSidebarGesture
        context.coordinator.numberKeyChoices = numberKeyChoices
        context.coordinator.appleThemeEnabled = appleThemeEnabled
        context.coordinator.themeAppearance = themeAppearance
        context.coordinator.readingFont = readingFont
        context.coordinator.nativeUIEnabled = nativeUIEnabled
        context.coordinator.tapHapticsEnabled = tapHapticsEnabled
        context.coordinator.passageTransitionsEnabled = passageTransitionsEnabled

        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            context.coordinator.lastAppliedConfig = nil
            hudState.reset()
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        } else if context.coordinator.lastAppliedConfig != newConfig {
            context.coordinator.lastAppliedConfig = newConfig
            bridge.applyResponsiveLayout(
                scale: effectiveScale,
                iPadReadingLayout: iPadReadingLayout,
                twoFingerSidebarGesture: twoFingerSidebarGesture,
                numberKeyChoices: numberKeyChoices,
                appleThemeEnabled: appleThemeEnabled,
                themeAppearance: themeAppearance,
                readingFont: readingFont,
                nativeUIEnabled: nativeUIEnabled,
                tapHapticsEnabled: tapHapticsEnabled,
                passageTransitionsEnabled: passageTransitionsEnabled
            )
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        struct AppliedWebConfig: Equatable {
            let effectiveScale: Double
            let iPadReadingLayout: Bool
            let twoFingerSidebarGesture: Bool
            let numberKeyChoices: Bool
            let appleThemeEnabled: Bool
            let themeAppearance: AppleThemeAppearance
            let readingFont: AppleReadingFont
            let nativeUIEnabled: Bool
            let tapHapticsEnabled: Bool
            let passageTransitionsEnabled: Bool
        }

        let modStore: ModStore
        let logStore: ConsoleLogStore
        let hudState: GameHUDState
        let bridge: WebViewBridge
        var effectiveScale: Double
        var iPadReadingLayout: Bool
        var twoFingerSidebarGesture: Bool
        var numberKeyChoices: Bool
        var appleThemeEnabled: Bool
        var themeAppearance: AppleThemeAppearance
        var readingFont: AppleReadingFont
        var nativeUIEnabled: Bool
        var tapHapticsEnabled: Bool
        var passageTransitionsEnabled: Bool
        let onSavedFile: (URL) -> Void
        let onScrollChromeDimmed: (Bool) -> Void
        var lastReloadToken: UUID = UUID()
        var lastAppliedConfig: AppliedWebConfig?
        private var pendingDownloadDestination: URL?
        private var provisionalRetryCount = 0

        init(
            modStore: ModStore,
            logStore: ConsoleLogStore,
            hudState: GameHUDState,
            bridge: WebViewBridge,
            effectiveScale: Double,
            iPadReadingLayout: Bool,
            twoFingerSidebarGesture: Bool,
            numberKeyChoices: Bool,
            appleThemeEnabled: Bool,
            themeAppearance: AppleThemeAppearance,
            readingFont: AppleReadingFont,
            nativeUIEnabled: Bool,
            tapHapticsEnabled: Bool,
            passageTransitionsEnabled: Bool,
            onSavedFile: @escaping (URL) -> Void,
            onScrollChromeDimmed: @escaping (Bool) -> Void
        ) {
            self.modStore = modStore
            self.logStore = logStore
            self.hudState = hudState
            self.bridge = bridge
            self.effectiveScale = effectiveScale
            self.iPadReadingLayout = iPadReadingLayout
            self.twoFingerSidebarGesture = twoFingerSidebarGesture
            self.numberKeyChoices = numberKeyChoices
            self.appleThemeEnabled = appleThemeEnabled
            self.themeAppearance = themeAppearance
            self.readingFont = readingFont
            self.nativeUIEnabled = nativeUIEnabled
            self.tapHapticsEnabled = tapHapticsEnabled
            self.passageTransitionsEnabled = passageTransitionsEnabled
            self.onSavedFile = onSavedFile
            self.onScrollChromeDimmed = onScrollChromeDimmed
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "dolPortraitFrame" {
                if let dataURL = message.body as? String {
                    Task { @MainActor in
                        self.hudState.updateAnimatedPortraitFrame(dataURL)
                    }
                }
                return
            }

            if message.name == "dolScroll" {
                if let dimmed = message.body as? Bool {
                    Task { @MainActor in
                        self.onScrollChromeDimmed(dimmed)
                    }
                }
                return
            }

            if message.name == "dolHaptic" {
                if tapHapticsEnabled {
                    Task { @MainActor in
                        #if !os(macOS)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        #endif
                    }
                }
                return
            }

            if message.name == "dolHUD" {
                if let jsonStr = message.body as? String, let data = jsonStr.data(using: .utf8) {
                    Task { @MainActor in
                        self.hudState.update(from: data)
                    }
                }
                return
            }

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
                        #if os(macOS)
                        NSWorkspace.shared.open(targetURL)
                        #else
                        UIApplication.shared.open(targetURL)
                        #endif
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
            let config = AppliedWebConfig(
                effectiveScale: effectiveScale,
                iPadReadingLayout: iPadReadingLayout,
                twoFingerSidebarGesture: twoFingerSidebarGesture,
                numberKeyChoices: numberKeyChoices,
                appleThemeEnabled: appleThemeEnabled,
                themeAppearance: themeAppearance,
                readingFont: readingFont,
                nativeUIEnabled: nativeUIEnabled,
                tapHapticsEnabled: tapHapticsEnabled,
                passageTransitionsEnabled: passageTransitionsEnabled
            )
            lastAppliedConfig = config
            let scale = config.effectiveScale
            let reading = config.iPadReadingLayout
            let swipe = config.twoFingerSidebarGesture
            let numKeys = config.numberKeyChoices
            let themeOn = config.appleThemeEnabled
            let appearance = config.themeAppearance
            let font = config.readingFont
            let nativeUI = config.nativeUIEnabled
            let haptics = config.tapHapticsEnabled
            let transitions = config.passageTransitionsEnabled
            Task { @MainActor in
                self.bridge.applyResponsiveLayout(
                    scale: scale,
                    iPadReadingLayout: reading,
                    twoFingerSidebarGesture: swipe,
                    numberKeyChoices: numKeys,
                    appleThemeEnabled: themeOn,
                    themeAppearance: appearance,
                    readingFont: font,
                    nativeUIEnabled: nativeUI,
                    tapHapticsEnabled: haptics,
                    passageTransitionsEnabled: transitions
                )
                self.bridge.refreshHUD()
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

        #if !os(macOS)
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
        #endif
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

      var lastResponsiveCSS = '';
      window.__dolApplyResponsiveLayout = function(scale, iPadReadingLayout) {
        ensureViewportMeta();
        var root = document.documentElement;
        if (!root) return;
        var pct = Math.round((scale || 1.0) * 100);
        if (root.style.getPropertyValue('--dol-ios-font-pct') !== pct + '%') {
          root.style.setProperty('--dol-ios-font-pct', pct + '%');
        }
        root.classList.toggle('dol-ios-ipad-reading', !!iPadReadingLayout);

        var styleId = 'dol-ios-responsive-style';
        var style = document.getElementById(styleId);
        if (!style) {
          style = document.createElement('style');
          style.id = styleId;
          (document.head || document.documentElement).appendChild(style);
        }
        var cssText = [
          ':root { -webkit-text-size-adjust: 100%; }',
          'html { font-size: var(--dol-ios-font-pct, 100%); box-sizing: border-box; touch-action: manipulation; }',
          '*, *::before, *::after { box-sizing: inherit; }',
          'body {',
          '  margin: 0;',
          '  max-width: 100vw;',
          '  touch-action: manipulation;',
          '}',
          'a, button, .macro-button, label, summary {',
          '  -webkit-touch-callout: none;',
          '  -webkit-tap-highlight-color: transparent;',
          '  touch-action: manipulation;',
          '}',
          'input, select, textarea { font-size: max(16px, 1em) !important; }',
          /* The collapsed sidebar otherwise covers the left edge of full-width menus. */
          'html.dol-ios-start-bar-active.dol-ios-menu-open #ui-bar.stowed {',
          '  visibility: hidden !important;',
          '}',
          /* Leave the ModLoader launcher below Start menus. */
          'html.dol-ios-start-bar-active .customOverlay:not(.hidden, [hidden]), html.dol-ios-start-bar-active #customOverlay:not(.hidden, [hidden]) {',
          '  top: 10px !important;',
          '  bottom: 50px !important;',
          '  max-height: calc(100% - 60px) !important;',
          '  display: flex;',
          '  flex-direction: column !important;',
          '}',
          '#passages {',
          '  max-width: 100% !important;',
          '  overflow-x: auto;',
          '  overflow-wrap: break-word;',
          '  word-wrap: break-word;',
          '  -webkit-overflow-scrolling: touch;',
          '}',
          '#customOverlayContent {',
          '  max-width: 100% !important;',
          '  flex: 1 1 auto !important;',
          '  min-height: 0 !important;',
          '  overflow-y: auto !important;',
          '  overflow-x: auto;',
          '  overflow-wrap: break-word;',
          '  word-wrap: break-word;',
          '  padding-bottom: 56px !important;',
          '  -webkit-overflow-scrolling: touch;',
          '}',
          '#ui-dialog-body {',
          '  max-height: calc(100vh - 140px) !important;',
          '  overflow-y: auto !important;',
          '  padding-bottom: 24px !important;',
          '  -webkit-overflow-scrolling: touch;',
          '}',
          '#passages img, #customOverlayContent img {',
          '  max-width: 100%;',
          '}',
          /* Fix DoL hardcoded 350px-400px min-widths and wide grids that cut off on iPhone (375-430pt) */
          '@media (max-width: 680px) {',
          '  #faction-reputations, #npc-relations, #secondary-npcs {',
          '    grid-template-columns: 1fr !important;',
          '  }',
          '  #wardrobeItemDetails, #furni, #scenesViewer span, #produceDisplay .produceItem,',
          '  #sti_desc, .childUi, .numberStepperContainer, #divcharms,',
          '  .header-content-search-content input, .addevent-content-search-content input,',
          '  #savesListContainer, .saveBorder, .settingsGrid, .settingsGridSmall, #sti_item-detail-container {',
          '    min-width: 0 !important;',
          '    width: 100% !important;',
          '    max-width: 100% !important;',
          '    margin-left: 0 !important;',
          '    margin-right: 0 !important;',
          '  }',
          '  .img-txt, .startTabContainer, .featButtonContainer, #containerStart { flex-wrap: wrap !important; }',
          '  .settingsGrid { grid-template-columns: 1fr !important; }',
          '  #ui-dialog { max-width: calc(100vw - 24px) !important; left: 12px !important; right: 12px !important; width: auto !important; }',
          '  table { max-width: 100% !important; }',
          '  html:not(.dol-ios-native-hud-active) #ui-bar:not(.stowed) {',
          '    width: min(272px, 84vw) !important;',
          '    max-width: 84vw !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) #ui-bar-body {',
          '    overflow-y: auto !important;',
          '    -webkit-overflow-scrolling: touch;',
          '    padding-bottom: 96px !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) #stats {',
          '    height: auto !important;',
          '    min-height: 28px !important;',
          '    overflow: visible !important;',
          '    padding: 4px 6px !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) #stats .centered-elements {',
          '    flex-wrap: wrap !important;',
          '    gap: 4px 8px !important;',
          '    justify-content: center !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) #ui-bar.stowed ~ #story {',
          '    margin: 0 !important;',
          '    padding: 12px 12px 72px 44px !important;',
          '    max-width: 100% !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) .customOverlayContainer {',
          '    left: 0 !important;',
          '    right: 0 !important;',
          '    width: 100% !important;',
          '  }',
          '  html:not(.dol-ios-native-hud-active) .customOverlay:not(.hidden, [hidden]) {',
          '    left: 8px !important;',
          '    right: 8px !important;',
          '    top: 8px !important;',
          '    bottom: 8px !important;',
          '    width: auto !important;',
          '    max-width: calc(100vw - 16px) !important;',
          '    display: flex;',
          '    flex-direction: column !important;',
          '    overflow-y: auto !important;',
          '    overflow-x: auto !important;',
          '  }',
          '}',
          '@media (min-width: 740px) {',
          '  html.dol-ios-ipad-reading #passages {',
          '    max-width: 56rem !important;',
          '    margin-left: auto;',
          '    margin-right: auto;',
          '    padding-left: 1.25rem;',
          '    padding-right: 1.25rem;',
          '  }',
          '}'
        ].join('\\n');
        if (lastResponsiveCSS !== cssText || style.textContent !== cssText) {
          lastResponsiveCSS = cssText;
          style.textContent = cssText;
        }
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
          // The running game holds open connections. Replace records in place to preserve indexes.
          var req = indexedDB.open(dbName, dbDump.version || 1);
          var blocked = false;
          req.onblocked = function() { blocked = true; resolve(false); };
          req.onerror = function() { resolve(false); };
          req.onupgradeneeded = function() {
            if (blocked) { req.transaction.abort(); return; }
            storeNames.forEach(function(name) {
              if (req.result.objectStoreNames.contains(name)) return;
              var spec = dbDump.stores[name];
              req.result.createObjectStore(name, {
                keyPath: spec.keyPath == null ? null : spec.keyPath,
                autoIncrement: !!spec.autoIncrement
              });
            });
          };
          req.onsuccess = function() {
            var db = req.result;
            if (blocked) { db.close(); return; }
            var tx;
            try {
              tx = db.transaction(storeNames, 'readwrite');
              tx.oncomplete = function() { resolve(true); };
              tx.onabort = function() { resolve(false); };
              storeNames.forEach(function(name) {
                var store = tx.objectStore(name);
                var records = dbDump.stores[name].records;
                if (!Array.isArray(records)) throw new Error('Missing records');
                store.clear();
                records.forEach(function(rec) {
                  if (store.keyPath == null) store.put(rec.value, rec.key);
                  else store.put(rec.value);
                });
              });
            } catch (_) {
              if (tx) tx.abort();
              resolve(false);
            } finally {
              db.close();
            }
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
        if (parsed && parsed.indexedDB && typeof indexedDB !== 'undefined') {
          var dbNames = Object.keys(parsed.indexedDB);
          for (var j = 0; j < dbNames.length; j++) {
            var dbName = dbNames[j];
            if (!isModLoaderDatabase(dbName)) {
              if (!await restoreDatabase(dbName, parsed.indexedDB[dbName])) {
                throw new Error('Could not restore ' + dbName + '. Check the game version and reload.');
              }
            }
          }
        }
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
        return true;
      };

      // --- Feature #4: Per-Slot Save Inspector & Backup/Restore (supports IndexedDB + legacy localStorage) ---
      window.__dolInspectSaveSlots = async function() {
        var out = [];
        try {
          if (window.idb && window.idb.active && typeof window.idb.getSaveDetails === 'function') {
            var details = await window.idb.getSaveDetails();
            if (Array.isArray(details)) {
              var bySlot = {};
              var maxSlot = 8;
              for (var d = 0; d < details.length; d++) {
                var item = details[d];
                if (!item) continue;
                var slotNum = typeof item.slot === 'number' ? item.slot : -1;
                if (slotNum >= 0) {
                  bySlot[slotNum] = item;
                  if (slotNum > maxSlot) maxSlot = slotNum;
                }
              }
              var autoItem = bySlot[0] || null;
              out.push({
                kind: 'autosave',
                index: 0,
                title: (autoItem && autoItem.title) ? String(autoItem.title) : 'Empty',
                dateMs: (autoItem && autoItem.date) ? Number(autoItem.date) : 0,
                occupied: !!(autoItem && (autoItem.title || autoItem.date))
              });
              for (var sIdx = 1; sIdx <= maxSlot; sIdx++) {
                var sItem = bySlot[sIdx] || null;
                out.push({
                  kind: 'slot',
                  index: sIdx - 1,
                  title: (sItem && sItem.title) ? String(sItem.title) : 'Empty',
                  dateMs: (sItem && sItem.date) ? Number(sItem.date) : 0,
                  occupied: !!(sItem && (sItem.title || sItem.date))
                });
              }
              return JSON.stringify(out);
            }
          }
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

      // --- Feature #6: iPad Hardware Keyboard 1-9 Choices + Two-Finger Sidebar Swipe + Tap Haptics ---
      window.__dolSwipeSidebarEnabled = true;
      window.__dolNumberKeysEnabled = true;
      window.__dolTapHapticsEnabled = true;
      window.__dolNativeUIRequested = true;

      window.__dolConfigureInput = function(swipeEnabled, numberKeysEnabled, tapHapticsEnabled) {
        window.__dolSwipeSidebarEnabled = !!swipeEnabled;
        window.__dolNumberKeysEnabled = !!numberKeysEnabled;
        if (typeof tapHapticsEnabled === 'boolean') {
          window.__dolTapHapticsEnabled = tapHapticsEnabled;
        }
      };

      // --- Layer 1: Apple HIG Native Theme CSS + Smooth Passage Transitions ---
      var lastAppleThemeCSS = '';
      window.__dolApplyAppleTheme = function(enabled, appearance, font, nativeUI, passageTransitions) {
        var root = document.documentElement;
        if (!root) return;
        var prevNative = !!window.__dolNativeUIRequested;
        window.__dolNativeUIRequested = !!nativeUI;
        root.classList.toggle('dol-ios-apple-theme', !!enabled);
        root.classList.toggle('dol-ios-passage-transitions', passageTransitions !== false);
        ['dark', 'oled', 'sepia', 'light'].forEach(function(a) {
          root.classList.toggle('dol-ios-theme-' + a, a === appearance);
        });
        ['system', 'serif', 'rounded'].forEach(function(f) {
          root.classList.toggle('dol-ios-font-' + f, f === font);
        });

        var styleId = 'dol-ios-apple-theme-style';
        var style = document.getElementById(styleId);
        if (!style) {
          style = document.createElement('style');
          style.id = styleId;
          (document.head || document.documentElement).appendChild(style);
        }
        var cssText = [
          'html.dol-ios-apple-theme {',
          '  --dol-bg: #16171d;',
          '  --dol-surface: #22242e;',
          '  --dol-surface-2: #2c2f3c;',
          '  --dol-border: rgba(255,255,255,0.11);',
          '  --dol-text: #f2f3f7;',
          '  --dol-muted: #9da3b4;',
          '  --dol-accent: #8d7df1;',
          '  --dol-accent-soft: rgba(141,125,241,0.18);',
          '  --dol-font: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;',
          '}',
          'html.dol-ios-apple-theme.dol-ios-theme-oled {',
          '  --dol-bg: #000000;',
          '  --dol-surface: #141416;',
          '  --dol-surface-2: #1f1f23;',
          '  --dol-border: rgba(255,255,255,0.12);',
          '}',
          'html.dol-ios-apple-theme.dol-ios-theme-sepia {',
          '  --dol-bg: #201c18;',
          '  --dol-surface: #2b2520;',
          '  --dol-surface-2: #383029;',
          '  --dol-border: rgba(255,235,210,0.12);',
          '  --dol-text: #f1e8dc;',
          '  --dol-muted: #b5a694;',
          '  --dol-accent: #d49b63;',
          '  --dol-accent-soft: rgba(212,155,99,0.2);',
          '}',
          'html.dol-ios-apple-theme.dol-ios-theme-light {',
          '  --dol-bg: #f2f2f7;',
          '  --dol-surface: #ffffff;',
          '  --dol-surface-2: #e5e5ea;',
          '  --dol-border: rgba(0,0,0,0.10);',
          '  --dol-text: #1c1c1e;',
          '  --dol-muted: #636366;',
          '  --dol-accent: #5e5ce6;',
          '  --dol-accent-soft: rgba(94,92,230,0.13);',
          '}',
          'html.dol-ios-apple-theme.dol-ios-font-serif { --dol-font: "New York", ui-serif, Georgia, serif; }',
          'html.dol-ios-apple-theme.dol-ios-font-rounded { --dol-font: ui-rounded, -apple-system, BlinkMacSystemFont, sans-serif; }',
          'html.dol-ios-apple-theme, html.dol-ios-apple-theme body {',
          '  background-color: var(--dol-bg) !important;',
          '  color: var(--dol-text) !important;',
          '  font-family: var(--dol-font) !important;',
          '  -webkit-font-smoothing: antialiased;',
          '  font-variant-numeric: tabular-nums;',
          '}',
          'html.dol-ios-apple-theme #ui-bar { line-height: normal !important; }',
          'html.dol-ios-apple-theme #story { padding-top: 0.75rem; line-height: 1.62; }',
          'html.dol-ios-apple-theme #passages { line-height: 1.66; }',
          'html.dol-ios-apple-theme a.link-internal {',
          '  color: var(--dol-accent) !important;',
          '  text-decoration: none !important;',
          '  border-radius: 8px;',
          '  padding: 2px 6px;',
          '  margin: 0 -2px;',
          '  transition: background-color 0.14s ease, transform 0.1s ease;',
          '}',
          'html.dol-ios-apple-theme a.link-internal:active {',
          '  background-color: var(--dol-accent-soft) !important;',
          '  transform: scale(0.985);',
          '}',
          'html.dol-ios-apple-theme button, html.dol-ios-apple-theme .macro-button, html.dol-ios-apple-theme input[type="button"], html.dol-ios-apple-theme input[type="submit"] {',
          '  background-color: var(--dol-surface) !important;',
          '  color: var(--dol-text) !important;',
          '  border: 1px solid var(--dol-border) !important;',
          '  border-radius: 10px !important;',
          '  font-family: -apple-system, BlinkMacSystemFont, sans-serif !important;',
          '  font-weight: 500;',
          '  max-width: 100%;',
          '  transition: background-color 0.14s ease, transform 0.1s ease;',
          '}',
          'html.dol-ios-apple-theme button:active, html.dol-ios-apple-theme .macro-button:active {',
          '  background-color: var(--dol-surface-2) !important;',
          '  transform: scale(0.975);',
          '}',
          'html.dol-ios-apple-theme input[type="text"], html.dol-ios-apple-theme input[type="number"], html.dol-ios-apple-theme select, html.dol-ios-apple-theme textarea {',
          '  background-color: var(--dol-surface) !important;',
          '  color: var(--dol-text) !important;',
          '  border: 1px solid var(--dol-border) !important;',
          '  border-radius: 10px !important;',
          '  padding: 6px 10px !important;',
          '}',
          'html.dol-ios-apple-theme #customOverlay, html.dol-ios-apple-theme .customOverlay {',
          '  background-color: var(--dol-bg) !important;',
          '  border: 1px solid var(--dol-border) !important;',
          '  border-radius: 16px !important;',
          '  box-shadow: 0 20px 50px rgba(0,0,0,0.45) !important;',
          '}',
          'html.dol-ios-apple-theme #customOverlayTitle {',
          '  background-color: var(--dol-surface) !important;',
          '  border-bottom: 1px solid var(--dol-border) !important;',
          '}',
          'html.dol-ios-apple-theme #ui-bar {',
          '  background-color: var(--dol-surface) !important;',
          '  border-right: 1px solid var(--dol-border) !important;',
          '}',
          /* Keep #ui-bar mounted off-screen (NOT display:none!) when Native HUD is active so canvasmodel & mods keep working */
          'html.dol-ios-native-hud-active #ui-bar {',
          '  position: fixed !important;',
          '  left: -2000px !important;',
          '  top: 0 !important;',
          '  width: 260px !important;',
          '  opacity: 0 !important;',
          '  pointer-events: none !important;',
          '}',
          'html.dol-ios-native-hud-active #ui-bar-toggle, html.dol-ios-native-hud-active #mobileStats {',
          '  display: none !important;',
          '}',
          'html.dol-ios-native-hud-active #story {',
          '  margin: 0 !important;',
          '  padding: 16px 14px 96px 14px !important;',
          '  width: 100% !important;',
          '  max-width: 100% !important;',
          '}',
          /* Base full-viewport overlay container (must come BEFORE iPhone @media inset overrides!) */
          'html.dol-ios-native-hud-active .customOverlayContainer, html.dol-ios-native-hud-active #customOverlayContainer {',
          '  position: fixed !important;',
          '  left: 0 !important;',
          '  right: 0 !important;',
          '  top: 0 !important;',
          '  bottom: 0 !important;',
          '  width: 100% !important;',
          '  height: 100% !important;',
          '  max-width: 100% !important;',
          '}',
          'html.dol-ios-native-hud-active .customOverlay:not(.hidden, [hidden]), html.dol-ios-native-hud-active #customOverlay:not(.hidden, [hidden]) {',
          '  position: absolute !important;',
          '  top: 8px !important;',
          '  right: 8px !important;',
          '  bottom: 8px !important;',
          '  left: 8px !important;',
          '  width: auto !important;',
          '  height: auto !important;',
          '  max-width: calc(100% - 16px) !important;',
          '  max-height: calc(100% - 16px) !important;',
          '  display: flex;',
          '  flex-direction: column !important;',
          '  overflow-y: auto !important;',
          '  overflow-x: auto !important;',
          '  -webkit-overflow-scrolling: touch;',
          '}',
          '@media (max-width: 739px) {',
          '  html.dol-ios-native-hud-active #story {',
          '    padding: 64px 14px 20px !important;',
          '  }',
          '  html.dol-ios-native-hud-active .customOverlay:not(.hidden, [hidden]), html.dol-ios-native-hud-active #customOverlay:not(.hidden, [hidden]) {',
          '    top: 58px !important;',
          '    max-height: calc(100% - 66px) !important;',
          '  }',
          '}',
          '@media (max-height: 500px) {',
          '  html.dol-ios-native-hud-active #story {',
          '    padding: 48px 14px 16px !important;',
          '  }',
          '  html.dol-ios-native-hud-active .customOverlay:not(.hidden, [hidden]), html.dol-ios-native-hud-active #customOverlay:not(.hidden, [hidden]) {',
          '    top: 46px !important;',
          '    max-height: calc(100% - 54px) !important;',
          '  }',
          '}',
          'html.dol-ios-native-hud-active #cbtToggleMenu {',
          '  margin-left: 0 !important;',
          '  max-width: 100% !important;',
          '}',
          '@keyframes dolPassageFadeIn {',
          '  from { opacity: 0.12; transform: translateY(4px); }',
          '  to { opacity: 1; transform: none; }',
          '}',
          'html.dol-ios-passage-transitions #passages .passage {',
          '  animation: dolPassageFadeIn 160ms cubic-bezier(0.22, 1, 0.36, 1);',
          '}'
        ].join('\\n');

        // A skin such as Sakura supplies its own foreground and background pair.
        cssText = cssText.replaceAll('html.dol-ios-apple-theme', 'html.dol-ios-apple-theme:not([data-dol-tone])');

        if (lastAppleThemeCSS !== cssText || style.textContent !== cssText) {
          lastAppleThemeCSS = cssText;
          style.textContent = cssText;
        }
        if (prevNative !== !!nativeUI) {
          window.__dolScheduleHUD && window.__dolScheduleHUD(40, false);
        }
      };

      // --- Layer 2: Live SugarCube State + Mod-Button Auto-Discovery Mirror ---
      var coreButtonKeys = {
        'characteristics': 'characteristics',
        'social': 'social',
        'traits': 'traits',
        'journal': 'journal',
        'stats': 'stats',
        'statistics': 'stats',
        'feats': 'feats',
        'cheats': 'cheats',
        'options': 'options',
        'saves': 'saves'
      };

      function normalizeBtnKey(label) {
        var clean = String(label || '').trim().toLowerCase().replace(/[^a-z0-9]+/g, '');
        if (coreButtonKeys[clean]) return coreButtonKeys[clean];
        // Handle Chinese DoL-Lyra labels cleanly too
        if (label.indexOf('属性') !== -1 || label.indexOf('特征') !== -1) return 'characteristics';
        if (label.indexOf('社交') !== -1) return 'social';
        if (label.indexOf('特质') !== -1) return 'traits';
        if (label.indexOf('日志') !== -1) return 'journal';
        if (label.indexOf('统计') !== -1) return 'stats';
        if (label.indexOf('成就') !== -1) return 'feats';
        if (label.indexOf('作弊') !== -1) return 'cheats';
        if (label.indexOf('设置') !== -1 || label.indexOf('选项') !== -1) return 'options';
        if (label.indexOf('存档') !== -1) return 'saves';
        return clean || 'mod';
      }

      var hudBtnRegistry = {};

      function collectMirroredButtons() {
        var out = [];
        var seenLabels = {};
        hudBtnRegistry = {};
        var seq = 0;

        var selectors = [
          '#overlayButtons button',
          '#story-caption button',
          '#ui-bar-body button',
          '#mod-loader-gui button',
          'button.mod-button'
        ];
        var nodes = document.querySelectorAll(selectors.join(','));
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (!el || el.disabled) continue;
          if (el.id === 'ui-bar-toggle' || el.id === 'history-backward' || el.id === 'history-forward') continue;
          var label = (el.textContent || '').replace(/\\s+/g, ' ').trim();
          if (!label || label.length > 36) continue;
          if (seenLabels[label]) continue;
          seenLabels[label] = true;

          seq += 1;
          var btnId = 'btn-' + seq;
          hudBtnRegistry[btnId] = el;

          var norm = normalizeBtnKey(label);
          var isCore = !!coreButtonKeys[norm] && !!el.closest('#overlayButtons');
          var isActive = el.classList.contains('macro-button-selected') || el.classList.contains('selected');
          out.push({
            id: btnId,
            label: label,
            normalizedKey: norm,
            isMod: !isCore,
            isActive: isActive
          });
        }
        return out;
      }

      window.__dolClickMirroredButton = function(id, key, label) {
        var el = hudBtnRegistry[id];
        if (el && el.isConnected && !el.disabled && typeof el.click === 'function') {
          el.click();
          window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
          return true;
        }
        // Re-resolve live DOM button if SugarCube re-rendered #story-caption / #overlayButtons since last snapshot
        var selectors = [
          '#overlayButtons button',
          '#story-caption button',
          '#ui-bar-body button',
          '#mod-loader-gui button',
          'button.mod-button'
        ];
        var nodes = document.querySelectorAll(selectors.join(','));
        var targetLabel = String(label || '').replace(/\\s+/g, ' ').trim();
        var targetKey = String(key || '').toLowerCase();
        var fallbackByKey = null;
        for (var i = 0; i < nodes.length; i++) {
          var cand = nodes[i];
          if (!cand || cand.disabled) continue;
          if (cand.id === 'ui-bar-toggle' || cand.id === 'history-backward' || cand.id === 'history-forward') continue;
          var txt = (cand.textContent || '').replace(/\\s+/g, ' ').trim();
          if (targetLabel && txt === targetLabel) {
            cand.click();
            window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
            return true;
          }
          if (!fallbackByKey && targetKey && normalizeBtnKey(txt) === targetKey) {
            fallbackByKey = cand;
          }
        }
        if (fallbackByKey) {
          fallbackByKey.click();
          window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
          return true;
        }
        if (targetKey && coreButtonKeys[targetKey] && typeof window.__dolOpenOverlayByKey === 'function') {
          return window.__dolOpenOverlayByKey(targetKey);
        }
        return false;
      };

      window.__dolOpenOverlayByKey = function(key) {
        try {
          var targetKey = String(key || '').toLowerCase();
          var btns = document.querySelectorAll('#startCaption button, #overlayButtons button, #ui-bar-body button');
          for (var i = 0; i < btns.length; i++) {
            var el = btns[i];
            if (!el || el.disabled) continue;
            var label = (el.textContent || '').replace(/\\s+/g, ' ').trim();
            if (normalizeBtnKey(label) === targetKey) {
              el.click();
              window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
              return true;
            }
          }
          if (typeof window.overlayReplace === 'function') {
            window.overlayReplace(targetKey);
            window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
            return true;
          }
          if (targetKey === 'saves' && window.SugarCube && window.SugarCube.UI && typeof window.SugarCube.UI.saves === 'function') {
            window.SugarCube.UI.saves();
            window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
            return true;
          }
        } catch (err) {
          postLog('warn', ['Open overlay failed:', err]);
        }
        return false;
      };

      function isDialogOpen() {
        try {
          if (window.SugarCube && window.SugarCube.Dialog && typeof window.SugarCube.Dialog.isOpen === 'function') {
            if (window.SugarCube.Dialog.isOpen()) return true;
          }
          var dlg = document.getElementById('ui-dialog');
          if (dlg && dlg.classList.contains('open')) return true;
        } catch (_) {}
        return false;
      }

      function isCustomOverlayOpen() {
        var ovContainer = document.querySelector('.customOverlayContainer');
        var ov = document.getElementById('customOverlay') || document.querySelector('.customOverlay');
        var containerVisible = !ovContainer || (!ovContainer.classList.contains('hidden') && ovContainer.style.display !== 'none');
        return !!(containerVisible && ov && !ov.classList.contains('hidden') && ov.style.display !== 'none' && ov.innerHTML.trim().length > 0);
      }

      window.__dolCloseOverlay = function() {
        if (document.querySelector('#story.gateBlur, #ui-bar.gateBlur')) return;
        try {
          if (isDialogOpen()) {
            if (window.SugarCube && window.SugarCube.Dialog && typeof window.SugarCube.Dialog.close === 'function') {
              window.SugarCube.Dialog.close();
            } else {
              var dlgClose = document.getElementById('ui-dialog-close');
              if (dlgClose) dlgClose.click();
            }
            window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
            return;
          }
          // Never match #customOverlayTitle button (which hits tab buttons like Saves / Export/Import)
          var closeBtn = document.querySelector(
            '#customOverlayTitle .close, #customOverlay .close, .customOverlay .close, ' +
            '#customOverlayTitle .customOverlayClose, #customOverlay [onclick*="closeOverlay"], .customOverlay [onclick*="closeOverlay"]'
          );
          if (closeBtn && typeof closeBtn.click === 'function') {
            closeBtn.click();
          } else if (typeof window.closeOverlay === 'function') {
            window.closeOverlay();
          } else {
            var ov = document.getElementById('customOverlay');
            var ovc = document.querySelector('.customOverlayContainer');
            if (ov) ov.classList.add('hidden');
            if (ovc) ovc.classList.add('hidden');
          }
        } catch (err) {
          postLog('warn', ['Close overlay warning:', err]);
        }
        window.__dolScheduleHUD && window.__dolScheduleHUD(120, false);
      };

      function pad2(n) { return n < 10 ? ('0' + n) : String(n); }

      var lastPortraitAt = 0;
      var lastPortraitData = null;
      var lastWeatherAt = 0;
      var lastWeatherData = null;
      var lastBannerAt = 0;
      var lastBannerData = null;
      var blankPortraitRetries = 0;
      var portraitStreamTimer = null;
      var lastStreamFrameHash = '';
      var portraitCompCanvas = null;
      var lastUserScrollAt = 0;

      function canvasHasVisiblePixels(canvas) {
        try {
          var w = canvas.width, h = canvas.height;
          if (!w || !h) return false;
          var ctx = canvas.getContext('2d');
          if (!ctx) return true;
          var data = ctx.getImageData(0, 0, w, h).data;
          // Stride sample across the canvas to verify sprites finished drawing
          var step = Math.max(4, Math.floor(data.length / 1600) * 4);
          for (var i = 3; i < data.length; i += step) {
            if (data[i] > 10) return true;
          }
          return false;
        } catch (_) {
          return true;
        }
      }

      function capturePortraitDataURL(force, skipBlankCheck) {
        var now = Date.now();
        if (!force && lastPortraitData && (now - lastPortraitAt) < 1000) {
          return lastPortraitData;
        }
        try {
          var imgContainer = document.getElementById('img') || document.getElementById('sidebar-img-container');
          if (!imgContainer) return lastPortraitData;
          // Prefer main character canvases inside #img (NOT the narrow weather skybox!)
          var canvases = Array.prototype.slice.call(imgContainer.querySelectorAll('canvas.mainCanvas'));
          if (canvases.length === 0) {
            canvases = Array.prototype.slice.call(imgContainer.querySelectorAll('canvas')).filter(function(c) {
              return c.width >= 100 && c.height >= 100;
            });
          }
          if (canvases.length === 0) {
            // Fallback for classic (non-canvas) image mode: composite <img> layers inside #img
            var imgs = Array.prototype.slice.call(imgContainer.querySelectorAll('img')).filter(function(im) {
              return im.complete && im.naturalWidth >= 100 && im.naturalHeight >= 100;
            });
            if (imgs.length > 0) {
              if (!portraitCompCanvas) portraitCompCanvas = document.createElement('canvas');
              var outImgC = portraitCompCanvas;
              if (outImgC.width !== imgs[0].naturalWidth) outImgC.width = imgs[0].naturalWidth;
              if (outImgC.height !== imgs[0].naturalHeight) outImgC.height = imgs[0].naturalHeight;
              var ictx = outImgC.getContext('2d');
              ictx.clearRect(0, 0, outImgC.width, outImgC.height);
              for (var k = 0; k < imgs.length; k++) {
                try { ictx.drawImage(imgs[k], 0, 0); } catch (_) {}
              }
              lastPortraitData = outImgC.toDataURL('image/png');
              lastPortraitAt = now;
              blankPortraitRetries = 0;
              return lastPortraitData;
            }
            return lastPortraitData;
          }

          // Composite all visible canvases inside #img (e.g. lighting + main character layers)
          var maxW = 0, maxH = 0;
          for (var i = 0; i < canvases.length; i++) {
            if (canvases[i].width > maxW) maxW = canvases[i].width;
            if (canvases[i].height > maxH) maxH = canvases[i].height;
          }
          if (maxW > 0 && maxH > 0) {
            if (!portraitCompCanvas) portraitCompCanvas = document.createElement('canvas');
            var comp = portraitCompCanvas;
            if (comp.width !== maxW) comp.width = maxW;
            if (comp.height !== maxH) comp.height = maxH;
            var ctx = comp.getContext('2d');
            ctx.clearRect(0, 0, maxW, maxH);
            for (var j = 0; j < canvases.length; j++) {
              if (canvases[j].width > 0 && canvases[j].height > 0) {
                try { ctx.drawImage(canvases[j], 0, 0, maxW, maxH); } catch (_) {}
              }
            }
            if (skipBlankCheck || canvasHasVisiblePixels(comp)) {
              lastPortraitData = comp.toDataURL('image/png');
              lastPortraitAt = now;
              blankPortraitRetries = 0;
              return lastPortraitData;
            } else if (blankPortraitRetries < 4) {
              // Sprites are still loading asynchronously; retry shortly
              blankPortraitRetries += 1;
              window.__dolScheduleHUD && window.__dolScheduleHUD(400 * blankPortraitRetries, true);
            }
          }
        } catch (_) {}
        return lastPortraitData;
      }

      function captureWeatherDataURL(force) {
        var now = Date.now();
        if (!force && lastWeatherData && (now - lastWeatherAt) < 2000) {
          return lastWeatherData;
        }
        try {
          var skyCanvas = null;
          var cap = document.getElementById('story-caption');
          if (cap) {
            var allCanvases = cap.querySelectorAll('canvas');
            for (var i = 0; i < allCanvases.length; i++) {
              var c = allCanvases[i];
              if (!c.closest('#sidebar-img-container') && !c.closest('#img') && c.width > 0 && c.height > 0) {
                skyCanvas = c;
                break;
              }
            }
          }
          if (skyCanvas && typeof skyCanvas.toDataURL === 'function' && canvasHasVisiblePixels(skyCanvas)) {
            lastWeatherData = skyCanvas.toDataURL('image/png');
            lastWeatherAt = now;
            return lastWeatherData;
          }
        } catch (_) {}
        return lastWeatherData;
      }

      function captureBannerDataURL(force) {
        var now = Date.now();
        if (!force && lastBannerData && (now - lastBannerAt) < 3500) {
          return lastBannerData;
        }
        try {
          var bannerCanvas = null;
          if (window.Weather && window.Weather.banner && window.Weather.banner.skybox) {
            var sb = window.Weather.banner.skybox;
            var el = (sb.jquery || typeof sb.get === 'function') ? sb[0] : sb;
            if (el && el.tagName === 'CANVAS') {
              bannerCanvas = el;
            } else if (el && el.querySelector) {
              bannerCanvas = el.querySelector('canvas');
            }
          }
          if (!bannerCanvas) {
            bannerCanvas = document.querySelector('#banner canvas, .skybox-banner canvas');
          }
          if (bannerCanvas && bannerCanvas.width > 0 && bannerCanvas.height > 0 && typeof bannerCanvas.toDataURL === 'function' && canvasHasVisiblePixels(bannerCanvas)) {
            lastBannerData = bannerCanvas.toDataURL('image/png');
            lastBannerAt = now;
            return lastBannerData;
          }
        } catch (_) {}
        return lastBannerData;
      }

      function readWornClothing(V) {
        var out = [];
        try {
          if (!V || !V.worn) return out;
          var slotSpecs = [
            { key: 'head', label: 'Head', wetKey: null },
            { key: 'face', label: 'Face', wetKey: null },
            { key: 'neck', label: 'Neck', wetKey: null },
            { key: 'over_upper', label: 'Outerwear', wetKey: 'upperwet' },
            { key: 'upper', label: 'Upper', wetKey: 'upperwet' },
            { key: 'over_lower', label: 'Over-Lower', wetKey: 'lowerwet' },
            { key: 'lower', label: 'Lower', wetKey: 'lowerwet' },
            { key: 'under_upper', label: 'Under Top', wetKey: 'underupperwet' },
            { key: 'under_lower', label: 'Underwear', wetKey: 'underlowerwet' },
            { key: 'hands', label: 'Hands', wetKey: null },
            { key: 'handheld', label: 'Handheld', wetKey: null },
            { key: 'legs', label: 'Legs', wetKey: null },
            { key: 'feet', label: 'Shoes', wetKey: null }
          ];
          var seenSlots = {};
          for (var s = 0; s < slotSpecs.length; s++) { seenSlots[slotSpecs[s].key] = true; }
          // Include any extra clothing/accessory slots added by mods
          var allWornKeys = Object.keys(V.worn);
          for (var m = 0; m < allWornKeys.length; m++) {
            var k = allWornKeys[m];
            if (!seenSlots[k] && k !== 'genitals') {
              var pretty = k.replace(/_/g, ' ');
              pretty = pretty.charAt(0).toUpperCase() + pretty.slice(1);
              slotSpecs.push({ key: k, label: pretty, wetKey: null });
            }
          }
          for (var i = 0; i < slotSpecs.length; i++) {
            var sp = slotSpecs[i];
            var item = V.worn[sp.key];
            if (!item || typeof item !== 'object' || !item.name || item.name === 'naked') continue;
            var maxInt = (typeof item.integrity_max === 'number' && item.integrity_max > 0) ? item.integrity_max : 100;
            var curInt = (typeof item.integrity === 'number' && isFinite(item.integrity)) ? item.integrity : maxInt;
            var integrityFrac = Math.min(1, Math.max(0, curInt / maxInt));
            var wetVal = (sp.wetKey && typeof V[sp.wetKey] === 'number' && isFinite(V[sp.wetKey])) ? V[sp.wetKey] : 0;
            var wetFrac = Math.min(1, Math.max(0, wetVal / 200));
            var colour = (typeof item.colour === 'string' && item.colour && item.colour !== 'custom' && item.colour !== 'none') ? item.colour : '';
            var rawName = String(item.name);
            var fullName = (colour && rawName.toLowerCase().indexOf(colour.toLowerCase()) === -1) ? (colour + ' ' + rawName) : rawName;
            var stateLabel = 'Intact';
            if (item.exposed && item.exposed >= 2) stateLabel = 'Exposed';
            else if (integrityFrac < 0.35) stateLabel = 'Tattered';
            else if (integrityFrac < 0.7) stateLabel = 'Frayed';
            else if (wetFrac >= 0.75) stateLabel = 'Soaked';
            else if (wetFrac >= 0.35) stateLabel = 'Damp';
            out.push({
              slot: sp.key,
              label: sp.label,
              name: fullName,
              integrity: integrityFrac,
              wetness: wetFrac,
              stateLabel: stateLabel
            });
          }
        } catch (_) {}
        return out;
      }

      function readCharacterTraits(V) {
        var traits = [];
        try {
          if (!V) return traits;
          if (typeof V.angel === 'number' && V.angel >= 6) traits.push('Angel');
          if (typeof V.fallenangel === 'number' && V.fallenangel >= 2) traits.push('Fallen Angel');
          if (typeof V.demon === 'number' && V.demon >= 6) traits.push('Demon');
          if (typeof V.wolfgirl === 'number' && V.wolfgirl >= 6) traits.push('Wolf');
          if (typeof V.cat === 'number' && V.cat >= 6) traits.push('Cat');
          if (typeof V.cow === 'number' && V.cow >= 6) traits.push('Cow');
          if (typeof V.bird === 'number' && V.bird >= 6) traits.push('Harpy');
          if (typeof V.fox === 'number' && V.fox >= 6) traits.push('Fox');
          if (typeof V.blush === 'number' && V.blush >= 3) traits.push('Blushing');
          if (typeof V.tears === 'number' && V.tears >= 2) traits.push('Tearing Up');
          var maxWet = Math.max(V.upperwet || 0, V.lowerwet || 0, V.underlowerwet || 0);
          if (maxWet >= 150) traits.push('Soaked');
          else if (maxWet >= 80) traits.push('Damp');
        } catch (_) {}
        return traits;
      }

      function quickHashString(str) {
        var h = 2166136261;
        var step = Math.max(1, Math.floor(str.length / 256));
        for (var i = 0; i < str.length; i += step) {
          h ^= str.charCodeAt(i);
          h = (h * 16777619) >>> 0;
        }
        return str.length + ':' + h;
      }

      // The game closes the eyes for only 100 ms. Read the frame index without
      // copying pixels, retaining the normal capture cadence for other renderers.
      function portraitKeyframe() {
        try {
          if (!window.Renderer || typeof Renderer.getAnimatingCanvas !== 'function') return '';
          var canvas = document.querySelector('#img canvas.mainCanvas') || document.querySelector('#img canvas');
          if (!canvas) return '';
          var state = Renderer.getAnimatingCanvas(canvas.getContext('2d'));
          if (!state || !state.playing || state.busy) return '';
          return state.animations.map(function(a) { return a.keyframeIndex; }).join(',');
        } catch (_) { return ''; }
      }

      window.__dolSetPortraitStream = function(active) {
        if (!active) {
          if (portraitStreamTimer) {
            clearInterval(portraitStreamTimer);
            portraitStreamTimer = null;
          }
          return;
        }
        if (portraitStreamTimer) return;
        var lastCapture = 0;
        var lastKeyframe = '';
        portraitStreamTimer = setInterval(function() {
          try {
            if (document.hidden) return;
            // Pause live frames during active scrolling or overlays so touch & scroll stay 60fps
            if ((Date.now() - lastUserScrollAt) < 650) return;
            if (isCustomOverlayOpen() || isDialogOpen()) return;
            var now = Date.now();
            var keyframe = portraitKeyframe();
            if (now - lastCapture < 300 && (!keyframe || keyframe === lastKeyframe)) return;
            lastCapture = now;
            if (keyframe) lastKeyframe = keyframe;
            var frame = capturePortraitDataURL(true, !!lastPortraitData);
            if (!frame) return;
            var h = quickHashString(frame);
            if (h !== lastStreamFrameHash) {
              lastStreamFrameHash = h;
              window.webkit.messageHandlers.dolPortraitFrame.postMessage(frame);
            }
          } catch (_) {}
        }, 50);
      };

      function readLiveWeather(V) {
        var weatherLabel = '';
        var tempText = '';
        var dayState = '';
        try {
          if (window.Time && window.Time.dayState) {
            dayState = String(window.Time.dayState);
          }
        } catch (_) {}
        try {
          if (window.Weather) {
            var rawName = window.Weather.name ? String(window.Weather.name) : '';
            var precip = window.Weather.precipitation ? String(window.Weather.precipitation) : '';
            var isSnow = !!window.Weather.isSnow;
            var map = {
              'clear': 'Clear',
              'lightClouds': 'Partly Cloudy',
              'heavyClouds': 'Cloudy',
              'overcast': 'Overcast',
              'lightPrecipitation': isSnow ? 'Light Snow' : 'Light Rain',
              'heavyPrecipitation': isSnow ? 'Heavy Snow' : 'Heavy Rain',
              'thunderStorm': 'Thunderstorm',
              'blizzard': 'Blizzard'
            };
            if (map[rawName]) {
              weatherLabel = map[rawName];
            } else if (rawName) {
              weatherLabel = rawName.replace(/([a-z])([A-Z])/g, '$1 $2');
              weatherLabel = weatherLabel.charAt(0).toUpperCase() + weatherLabel.slice(1);
            } else if (precip && precip !== 'none') {
              weatherLabel = precip.charAt(0).toUpperCase() + precip.slice(1);
            }
            if (typeof window.Weather.temperature === 'number' && isFinite(window.Weather.temperature)) {
              var tC = window.Weather.temperature;
              var useF = !!(V && V.options && V.options.fahrenheit);
              if (useF) {
                tempText = Math.round(tC * 9 / 5 + 32) + '°F';
              } else {
                tempText = Math.round(tC) + '°C';
              }
            }
          }
        } catch (_) {}
        if (!weatherLabel && V && V.weather) {
          var vw = String(V.weather);
          weatherLabel = vw.charAt(0).toUpperCase() + vw.slice(1);
        }
        return { label: weatherLabel, temp: tempText, dayState: dayState };
      }

      function readBodyTemperature(V) {
        var text = '';
        var level = 'normal';
        try {
          var bt = null;
          if (window.Weather && typeof window.Weather.bodyTemperature === 'number' && isFinite(window.Weather.bodyTemperature)) {
            bt = window.Weather.bodyTemperature;
          } else if (V && typeof V.bodyTemperature === 'number' && isFinite(V.bodyTemperature)) {
            bt = V.bodyTemperature;
          }
          if (bt !== null) {
            var useF = !!(V && V.options && V.options.fahrenheit);
            var formatted = useF ? (Math.round(bt * 9 / 5 + 32) + '°F') : (bt.toFixed(1) + '°C');
            if (bt <= 35.0) { level = 'cold'; text = 'Freezing ' + formatted; }
            else if (bt <= 36.2) { level = 'cool'; text = 'Chilly ' + formatted; }
            else if (bt >= 39.0) { level = 'hot'; text = 'Overheating ' + formatted; }
            else if (bt >= 37.8) { level = 'warm'; text = 'Warm ' + formatted; }
            else { level = 'normal'; text = 'Comfortable ' + formatted; }
          }
        } catch (_) {}
        return { text: text, level: level };
      }

      function readCaptionTextBlocks() {
        var lines = [];
        var tip = '';
        try {
          var content = document.getElementById('storyCaptionContent');
          if (!content) return { lines: lines, tip: tip };
          var clone = content.cloneNode(true);
          // Remove interactive/control blocks so only narrative reminder/clothing/tip copy remains
          var removeSel = '#overlayButtons, .mob-btn-group, style, script, button, input, select, .statbar, #statbars, .meter, table';
          var toRemove = clone.querySelectorAll(removeSel);
          for (var i = 0; i < toRemove.length; i++) {
            if (toRemove[i].parentNode) toRemove[i].parentNode.removeChild(toRemove[i]);
          }
          // Extract explicit tip block if present
          var tipEl = clone.querySelector('#tip, .tip, #tips');
          if (tipEl) {
            tip = (tipEl.textContent || '').replace(/\\s+/g, ' ').trim();
            if (tipEl.parentNode) tipEl.parentNode.removeChild(tipEl);
          }
          // Walk child text blocks and filter out stat lines ("Pain: ...", "Stress: ...")
          var rawText = (clone.innerText || clone.textContent || '');
          var statPrefix = /^(pain|arousal|fatigue|tiredness|stress|trauma|control|allure|purity|corruption|awareness|alcohol|drugged|hallucinogen|innocence)\\s*:/i;
          var parts = rawText.split(/\\n+/);
          for (var j = 0; j < parts.length; j++) {
            var line = parts[j].replace(/\\s+/g, ' ').trim();
            if (!line || line.length < 4) continue;
            if (statPrefix.test(line)) continue;
            if (/^tip\\s*:/i.test(line) || /^提示\\s*[:：]/.test(line)) {
              if (!tip) tip = line;
              continue;
            }
            if (lines.indexOf(line) === -1) {
              lines.push(line);
            }
            if (lines.length >= 3) break;
          }
        } catch (_) {}
        return { lines: lines, tip: tip };
      }

      function readCombatEffects(V) {
        var out = [];
        try {
          var el = document.getElementById('combateffects') || document.querySelector('#story-caption .combateffects');
          if (el) {
            var raw = (el.innerText || el.textContent || '').trim();
            if (raw) {
              var parts = raw.split(/\\n+/);
              for (var i = 0; i < parts.length; i++) {
                var s = parts[i].replace(/\\s+/g, ' ').trim();
                if (s && out.indexOf(s) === -1) out.push(s);
                if (out.length >= 4) break;
              }
            }
          }
          if (out.length === 0 && V && V.combat === 1) {
            out.push('In Combat');
          }
        } catch (_) {}
        return out;
      }

      window.__dolHistoryBack = function() {
        var btn = document.getElementById('history-backward');
        if (btn && !btn.disabled) {
          btn.click();
          window.__dolScheduleHUD && window.__dolScheduleHUD(200, true);
          return true;
        }
        if (window.SugarCube && window.SugarCube.Engine && typeof window.SugarCube.Engine.backward === 'function') {
          window.SugarCube.Engine.backward();
          window.__dolScheduleHUD && window.__dolScheduleHUD(200, true);
          return true;
        }
        return false;
      };

      window.__dolHistoryForward = function() {
        var btn = document.getElementById('history-forward');
        if (btn && !btn.disabled) {
          btn.click();
          window.__dolScheduleHUD && window.__dolScheduleHUD(200, true);
          return true;
        }
        if (window.SugarCube && window.SugarCube.Engine && typeof window.SugarCube.Engine.forward === 'function') {
          window.SugarCube.Engine.forward();
          window.__dolScheduleHUD && window.__dolScheduleHUD(200, true);
          return true;
        }
        return false;
      };

      window.__dolToggleErrorReporter = function() {
        try {
          if (window.Errors && window.Errors.Reporter && typeof window.Errors.Reporter.toggle === 'function') {
            window.Errors.Reporter.toggle();
            return true;
          }
          var btn = document.querySelector('.error-reporter-btn');
          if (btn) { btn.click(); return true; }
        } catch (_) {}
        return false;
      };

      var QUICK_SAVE_KEY = 'dol.ios.quicksave.v1';
      var QUICK_SAVE_META_KEY = 'dol.ios.quicksave.meta.v1';

      window.__dolQuickSave = function() {
        try {
          var SC = window.SugarCube;
          if (!SC || !SC.Save || typeof SC.Save.serialize !== 'function') return '';
          var raw = SC.Save.serialize();
          if (!raw || typeof raw !== 'string') return '';
          var passage = (SC.State && SC.State.passage) ? String(SC.State.passage) : 'Game';
          var timeLabel = '';
          if (window.Time && typeof window.Time.hour === 'number') {
            var dayShort = window.Time.weekDayName ? String(window.Time.weekDayName).slice(0, 3) : '';
            timeLabel = (dayShort ? dayShort + ' ' : '') + pad2(window.Time.hour) + ':' + pad2(window.Time.minute || 0);
          }
          var label = timeLabel ? (timeLabel + ' • ' + passage) : passage;
          localStorage.setItem(QUICK_SAVE_KEY, raw);
          localStorage.setItem(QUICK_SAVE_META_KEY, JSON.stringify({
            label: label,
            savedAt: Date.now()
          }));
          window.__dolScheduleHUD && window.__dolScheduleHUD(80, false);
          return label;
        } catch (err) {
          postLog('warn', ['Quick Save failed:', err]);
          return '';
        }
      };

      window.__dolQuickLoad = function() {
        try {
          var SC = window.SugarCube;
          if (!SC || !SC.Save || typeof SC.Save.deserialize !== 'function') return false;
          var raw = localStorage.getItem(QUICK_SAVE_KEY);
          if (!raw) return false;
          SC.Save.deserialize(raw);
          if (SC.Engine && typeof SC.Engine.show === 'function') {
            SC.Engine.show();
          }
          window.__dolScheduleHUD && window.__dolScheduleHUD(200, true);
          return true;
        } catch (err) {
          postLog('warn', ['Quick Load failed:', err]);
          return false;
        }
      };

      function readQuickSaveMeta() {
        try {
          var hasData = !!localStorage.getItem(QUICK_SAVE_KEY);
          if (!hasData) return { exists: false, label: '' };
          var rawMeta = localStorage.getItem(QUICK_SAVE_META_KEY);
          if (rawMeta) {
            var parsed = JSON.parse(rawMeta);
            if (parsed && parsed.label) return { exists: true, label: String(parsed.label) };
          }
          return { exists: true, label: 'Saved' };
        } catch (_) {
          return { exists: false, label: '' };
        }
      }

      function emitHUDNow(forcePortrait) {
        try {
          var SC = window.SugarCube;
          var V = (SC && SC.State && SC.State.variables) ? SC.State.variables : null;
          var passage = (SC && SC.State && SC.State.passage) ? String(SC.State.passage) : '';
          var overlayButtonsEl = document.getElementById('overlayButtons');
          var isInGame = !!(V && passage && passage !== 'Start' && V.intro !== 1 && overlayButtonsEl);
          var isStartScreen = !isInGame && !document.querySelector('#story.gateBlur, #ui-bar.gateBlur') && (passage === 'Start' || !!document.getElementById('startCaption'));

          document.documentElement.classList.toggle('dol-ios-native-hud-active', !!(window.__dolNativeUIRequested && isInGame));
          document.documentElement.classList.toggle('dol-ios-start-bar-active', !!(window.__dolNativeUIRequested && isStartScreen));

          var timeText = '';
          var dateText = '';
          try {
            if (window.Time && typeof window.Time.hour === 'number') {
              var dayShort = window.Time.weekDayName ? String(window.Time.weekDayName).slice(0, 3) : '';
              timeText = (dayShort ? dayShort + ' ' : '') + pad2(window.Time.hour) + ':' + pad2(window.Time.minute || 0);
              var mName = window.Time.monthName ? String(window.Time.monthName) : '';
              var mDay = window.Time.monthDay ? String(window.Time.monthDay) : '';
              var season = window.Time.season ? String(window.Time.season) : '';
              dateText = [mName + (mDay ? ' ' + mDay : ''), season ? (season.charAt(0).toUpperCase() + season.slice(1)) : ''].filter(Boolean).join(' • ');
            }
          } catch (_) {}

          var stats = [];
          if (V && isInGame) {
            var specs = [
              { key: 'stress', label: 'Stress', val: V.stress, max: V.stressmax || 10000, inv: false },
              { key: 'pain', label: 'Pain', val: V.pain, max: 200, inv: false },
              { key: 'arousal', label: 'Arousal', val: V.arousal, max: V.arousalmax || 10000, inv: false },
              { key: 'tiredness', label: 'Fatigue', val: V.tiredness, max: 2000, inv: false },
              { key: 'trauma', label: 'Trauma', val: V.trauma, max: V.traumamax || 5000, inv: false },
              { key: 'control', label: 'Control', val: V.control, max: V.controlmax || 1000, inv: true },
              { key: 'allure', label: 'Allure', val: V.allure, max: 8000, inv: false }
            ];
            if (typeof V.drunk === 'number' && V.drunk > 0) {
              specs.push({ key: 'drunk', label: 'Alcohol', val: V.drunk, max: 1000, inv: false });
            }
            if (typeof V.drugged === 'number' && V.drugged > 0) {
              specs.push({ key: 'drugged', label: 'Drugged', val: V.drugged, max: 1000, inv: false });
            }
            if (typeof V.hallucinogen === 'number' && V.hallucinogen > 0) {
              specs.push({ key: 'hallucinogen', label: 'Hallucinogens', val: V.hallucinogen, max: 1000, inv: false });
            }
            for (var i = 0; i < specs.length; i++) {
              var sp = specs[i];
              if (typeof sp.val === 'number' && isFinite(sp.val)) {
                stats.push({
                  key: sp.key,
                  label: sp.label,
                  value: sp.val,
                  maxValue: (typeof sp.max === 'number' && sp.max > 0) ? sp.max : 100,
                  invertSeverity: sp.inv
                });
              }
            }
          }

          var hasOverlay = isCustomOverlayOpen() || isDialogOpen();
          document.documentElement.classList.toggle('dol-ios-menu-open', hasOverlay);

          var wInfo = readLiveWeather(V);
          var bodyTemp = readBodyTemperature(V);
          var captionBlocks = isInGame ? readCaptionTextBlocks() : { lines: [], tip: '' };
          var combatFx = isInGame ? readCombatEffects(V) : [];
          var backBtn = document.getElementById('history-backward');
          var fwdBtn = document.getElementById('history-forward');
          var qsMeta = readQuickSaveMeta();
          var errCount = (window.Errors && Array.isArray(window.Errors.log)) ? window.Errors.log.length : 0;

          var payload = {
            isInGame: isInGame,
            isStartScreen: isStartScreen,
            passageTitle: passage,
            location: (V && V.location) ? String(V.location).replace(/_/g, ' ') : passage,
            timeText: timeText,
            dateText: dateText,
            weather: wInfo.label,
            temperatureText: wInfo.temp,
            dayState: wInfo.dayState,
            moonState: (V && V.moonstate) ? String(V.moonstate) : '',
            isOutside: !!(V && V.outside),
            inCombat: !!(V && V.combat === 1),
            bodyTempText: bodyTemp.text,
            bodyTempLevel: bodyTemp.level,
            combatEffects: combatFx,
            statusLines: captionBlocks.lines,
            tipText: captionBlocks.tip,
            sprayCount: (V && typeof V.spray === 'number' && isFinite(V.spray)) ? Math.max(0, Math.round(V.spray)) : 0,
            sprayMax: (V && typeof V.spraymax === 'number' && isFinite(V.spraymax)) ? Math.max(0, Math.round(V.spraymax)) : 0,
            condomCount: (V && typeof V.condoms === 'number' && isFinite(V.condoms)) ? Math.max(0, Math.round(V.condoms)) : 0,
            canGoBack: !!(backBtn && !backBtn.disabled),
            canGoForward: !!(fwdBtn && !fwdBtn.disabled),
            hasQuickSave: qsMeta.exists,
            quickSaveLabel: qsMeta.label,
            errorCount: errCount,
            moneyPence: (V && typeof V.money === 'number' && isFinite(V.money)) ? Math.round(V.money) : 0,
            hasActiveOverlay: hasOverlay,
            stats: stats,
            buttons: isInGame ? collectMirroredButtons() : [],
            portraitDataURL: isInGame ? capturePortraitDataURL(!!forcePortrait) : null,
            weatherDataURL: isInGame ? captureWeatherDataURL(!!forcePortrait) : null,
            bannerDataURL: isInGame ? captureBannerDataURL(!!forcePortrait) : null,
            wornItems: isInGame ? readWornClothing(V) : [],
            characterTraits: isInGame ? readCharacterTraits(V) : []
          };

          window.webkit.messageHandlers.dolHUD.postMessage(JSON.stringify(payload));
        } catch (err) {
          postLog('warn', ['HUD mirror error:', err]);
        }
      }

      var hudTimer = null;
      window.__dolScheduleHUD = function(delayMs, forcePortrait) {
        if (hudTimer) clearTimeout(hudTimer);
        hudTimer = setTimeout(function() { emitHUDNow(!!forcePortrait); }, delayMs || 180);
      };

      function attachHUDObservers() {
        if (window.__dolHUDObserversAttached) return;
        window.__dolHUDObserversAttached = true;

        // Immersive Reading Mode: dim floating glass chrome while scrolling down, restore on scroll up / edges / new passage
        var lastScrollY = window.scrollY || 0;
        var chromeDimmed = false;
        function setChromeDimmed(dim) {
          if (chromeDimmed === dim) return;
          chromeDimmed = dim;
          try { window.webkit.messageHandlers.dolScroll.postMessage(!!dim); } catch (_) {}
        }
        window.addEventListener('scroll', function() {
          lastUserScrollAt = Date.now();
          var y = window.scrollY || document.documentElement.scrollTop || 0;
          var docH = document.documentElement.scrollHeight || 0;
          var winH = window.innerHeight || 0;
          var remaining = docH - (y + winH);
          var dy = y - lastScrollY;
          if (y < 24 || remaining < 44) {
            setChromeDimmed(false);
          } else if (dy > 26 && y > 72) {
            setChromeDimmed(true);
          } else if (dy < -16) {
            setChromeDimmed(false);
          }
          lastScrollY = y;
        }, { passive: true });

        document.addEventListener('click', function(ev) {
          var hit = ev.target && ev.target.closest ? ev.target.closest('a.link-internal, button, .macro-button') : null;
          if (hit) {
            setChromeDimmed(false);
            if (window.__dolTapHapticsEnabled) {
              try { window.webkit.messageHandlers.dolHaptic.postMessage('light'); } catch (_) {}
            }
            window.__dolScheduleHUD(220, false);
          } else if (chromeDimmed) {
            setChromeDimmed(false);
          }
        }, true);

        var observedNodes = [];
        var mo = (typeof MutationObserver !== 'undefined') ? new MutationObserver(function() {
          window.__dolScheduleHUD(260, false);
        }) : null;
        function ensureMutationObservers() {
          if (!mo) return;
          var targets = [
            { el: document.getElementById('story-caption'), opts: { childList: true, subtree: true } },
            { el: document.getElementById('customOverlay'), opts: { childList: true, attributes: true, attributeFilter: ['class', 'style'] } },
            { el: document.querySelector('.customOverlayContainer'), opts: { attributes: true, attributeFilter: ['class', 'style'] } },
            { el: document.getElementById('ui-dialog'), opts: { attributes: true, attributeFilter: ['class', 'style'] } }
          ];
          for (var i = 0; i < targets.length; i++) {
            var t = targets[i];
            if (t.el && observedNodes.indexOf(t.el) === -1) {
              observedNodes.push(t.el);
              mo.observe(t.el, t.opts);
            }
          }
        }
        ensureMutationObservers();
        setTimeout(ensureMutationObservers, 1200);

        // Auto-retry transient local 127.0.0.1 img/ load errors (e.g. app resume socket hiccup)
        document.addEventListener('error', function(ev) {
          var target = ev.target;
          if (!target || target.tagName !== 'IMG') return;
          var src = target.getAttribute('src') || '';
          if (!src || src.indexOf('data:') === 0 || src.indexOf('blob:') === 0) return;
          var tries = parseInt(target.dataset.dolImgRetry || '0', 10);
          if (tries >= 2) return;
          target.dataset.dolImgRetry = String(tries + 1);
          var clean = src.split('?')[0];
          setTimeout(function() {
            target.setAttribute('src', clean + '?dolr=' + (tries + 1));
          }, 150 * (tries + 1));
        }, true);

        // Listen to SugarCube passage events via jQuery when available and wrap canvas image loader retry
        var hookInterval = setInterval(function() {
          if (window.Renderer && window.Renderer.ImageLoader && !window.Renderer.ImageLoader.__dolRetryWrapped) {
            var loader = window.Renderer.ImageLoader;
            var origLoader = loader.loadImage;
            if (typeof origLoader === 'function') {
              loader.__dolRetryWrapped = true;
              loader.loadImage = function(src, layer, successCallback, errorCallback) {
                var attempts = 0;
                function run(currentSrc) {
                  origLoader.call(loader, currentSrc, layer, successCallback, function(failedSrc, failedLayer, event) {
                    if (typeof src === 'string' && src.indexOf('data:') !== 0 && src.indexOf('blob:') !== 0 && attempts < 2) {
                      attempts += 1;
                      var base = src.split('?')[0];
                      setTimeout(function() { run(base + '?dolr=' + attempts); }, 150 * attempts);
                    } else if (typeof errorCallback === 'function') {
                      postLog('warn', ['Canvas sprite failed:', String(src)]);
                      errorCallback(failedSrc, failedLayer, event);
                    }
                  });
                }
                run(src);
              };
            }
          }
          if (window.jQuery && window.jQuery(document)) {
            window.jQuery(document).on(':passageend :passagedisplay', function() {
              blankPortraitRetries = 0;
              ensureMutationObservers();
              if (!isCustomOverlayOpen() && !isDialogOpen()) {
                try { window.scrollTo(0, 0); } catch (_) {}
              }
              setChromeDimmed(false);
              window.__dolScheduleHUD(220, true);
              setTimeout(function() { window.__dolScheduleHUD(50, true); }, 750);
              setTimeout(function() {
                if (window.Errors && Array.isArray(window.Errors.log) && window.Errors.log.length > 0 && !window.__dolReportedErrCount) {
                  window.__dolReportedErrCount = window.Errors.log.length;
                  var last = window.Errors.log[window.Errors.log.length - 1];
                  postLog('error', ['DoL Errors.log:', typeof last === 'string' ? last : (last && last.message ? last.message : String(last))]);
                }
              }, 800);
            });
            clearInterval(hookInterval);
            window.__dolScheduleHUD(150, true);
          }
        }, 400);
        setTimeout(function() { clearInterval(hookInterval); }, 15000);
      }

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', attachHUDObservers);
      } else {
        attachHUDObservers();
      }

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
