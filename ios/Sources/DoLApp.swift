import SwiftUI

@main
struct DoLApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var modStore: ModStore
    @StateObject private var logStore: ConsoleLogStore
    @StateObject private var catalog = ModCatalogService()
    @StateObject private var cloudSync = CloudSyncManager()
    @StateObject private var displaySettings = DisplaySettings()
    @StateObject private var hudState = GameHUDState()
    @StateObject private var webBridge = WebViewBridge()
    private let server: LocalGameServer

    init() {
        let store = ModStore()
        let logs = ConsoleLogStore()
        _modStore = StateObject(wrappedValue: store)
        _logStore = StateObject(wrappedValue: logs)
        let routeConfig = ServerRouteConfig(
            activeGameRoot: store.activeGameRootURL(),
            modsDirectory: store.modsDirectoryURL,
            imgOverridesDirectory: store.imgOverridesDirectoryURL,
            enabledMods: store.enabledModFilenames()
        )
        let srv = LocalGameServer(config: routeConfig)
        srv.onMissingAsset = { [weak logs] relPath in
            Task { @MainActor in
                logs?.append("warn", message: "Missing asset (404): \(relPath)")
            }
        }
        srv.start()
        self.server = srv

        store.onConfigChanged = { [weak store] in
            guard let store else { return }
            srv.updateConfig(ServerRouteConfig(
                activeGameRoot: store.activeGameRootURL(),
                modsDirectory: store.modsDirectoryURL,
                imgOverridesDirectory: store.imgOverridesDirectoryURL,
                enabledMods: store.enabledModFilenames()
            ))
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                modStore: modStore,
                logStore: logStore,
                catalog: catalog,
                cloudSync: cloudSync,
                displaySettings: displaySettings,
                hudState: hudState,
                webBridge: webBridge,
                server: server
            )
            #if targetEnvironment(macCatalyst)
            .frame(minWidth: 800, minHeight: 560)
            #endif
            .onOpenURL { url in
                _ = modStore.importMod(from: url)
            }
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    modStore.refresh()
                    server.verifyOrRestart()
                    ContextualHapticsEngine.shared.prepareEngine()
                    AmbientSoundscapeEngine.shared.setForeground(
                        true,
                        enabled: displaySettings.ambientSoundscapeEnabled,
                        volume: displaySettings.ambientSoundscapeVolume,
                        hud: hudState
                    )
                    #if !targetEnvironment(macCatalyst)
                    Task {
                        await catalog.checkAppUpdateIfNeeded()
                    }
                    #endif
                    if cloudSync.isConfigured && cloudSync.autoSyncEnabled {
                        Task {
                            await cloudSync.checkRemoteSnapshot()
                            if cloudSync.syncModsEnabled && cloudSync.targetMode == .folder {
                                await cloudSync.syncMods(with: modStore)
                            }
                        }
                    }
                case .background:
                    webBridge.setPortraitAnimationStreaming(false)
                    AmbientSoundscapeEngine.shared.setForeground(
                        false,
                        enabled: displaySettings.ambientSoundscapeEnabled,
                        volume: displaySettings.ambientSoundscapeVolume,
                        hud: hudState
                    )
                    if cloudSync.isConfigured && cloudSync.autoSyncEnabled {
                        var bgTaskID: UIBackgroundTaskIdentifier = .invalid
                        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "DoLCloudSync") {
                            if bgTaskID != .invalid {
                                UIApplication.shared.endBackgroundTask(bgTaskID)
                                bgTaskID = .invalid
                            }
                        }
                        Task {
                            defer {
                                if bgTaskID != .invalid {
                                    UIApplication.shared.endBackgroundTask(bgTaskID)
                                    bgTaskID = .invalid
                                }
                            }
                            if let payload = try? await webBridge.exportCloudState() {
                                _ = await cloudSync.pushSnapshot(payloadJSON: payload, force: false)
                            }
                            if cloudSync.syncModsEnabled && cloudSync.targetMode == .folder {
                                await cloudSync.syncMods(with: modStore)
                            }
                        }
                    }
                default:
                    break
                }
            }
        }
        #if targetEnvironment(macCatalyst)
        .commands {
            // All views share a single game server and WebView bridge.
            CommandGroup(replacing: .newItem) {}
        }
        #endif
    }
}
