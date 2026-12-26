import SwiftUI

@main
struct DoLApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var modStore: ModStore
    @StateObject private var logStore = ConsoleLogStore()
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
    }

    var body: some Scene {
        WindowGroup {
            ContentView(modStore: modStore, logStore: logStore, server: server)
                .onOpenURL { url in
                    _ = modStore.importMod(from: url)
                    syncServer()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        modStore.refresh()
                        syncServer()
                        server.ensureRunning()
                    }
                }
        }
    }

    private func syncServer() {
        server.updateConfig(ServerRouteConfig(
            activeGameRoot: modStore.activeGameRootURL(),
            modsDirectory: modStore.modsDirectoryURL,
            imgOverridesDirectory: modStore.imgOverridesDirectoryURL,
            enabledMods: modStore.enabledModFilenames()
        ))
    }
}
