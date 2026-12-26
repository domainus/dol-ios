import SwiftUI

@main
struct DoLApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var modStore: ModStore
    @StateObject private var logStore = ConsoleLogStore()
    @StateObject private var catalog = ModCatalogService()
    @StateObject private var cloudSync = CloudSyncManager()
    @StateObject private var displaySettings = DisplaySettings()
    @StateObject private var webBridge = WebViewBridge()
    private let server: LocalGameServer

    init() {
        let store = ModStore()
        _modStore = StateObject(wrappedValue: store)
        let routeConfig = ServerRouteConfig(
            activeGameRoot: store.activeGameRootURL(),
            modsDirectory: store.modsDirectoryURL,
            imgOverridesDirectory: store.imgOverridesDirectoryURL,
            enabledMods: store.enabledModFilenames()
        )
        let srv = LocalGameServer(config: routeConfig)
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
                webBridge: webBridge,
                server: server
            )
            .onOpenURL { url in
                _ = modStore.importMod(from: url)
            }
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    modStore.refresh()
                    server.verifyOrRestart()
                    if cloudSync.isConfigured && cloudSync.autoSyncEnabled {
                        Task { await cloudSync.checkRemoteSnapshot() }
                    }
                case .background:
                    if cloudSync.isConfigured && cloudSync.autoSyncEnabled {
                        Task {
                            if let payload = try? await webBridge.exportCloudState() {
                                _ = await cloudSync.pushSnapshot(payloadJSON: payload, force: false)
                            }
                        }
                    }
                default:
                    break
                }
            }
        }
    }
}
