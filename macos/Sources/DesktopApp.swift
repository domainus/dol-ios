import SwiftUI
import WebKit

@MainActor
final class GameSession: ObservableObject {
    let store = ModStore()
    let catalog = ModCatalogService()
    let cloud = CloudSyncManager()
    let logs = ConsoleLogStore()
    let hud = GameHUDState()
    let bridge = WebViewBridge()
    let server: LocalGameServer
    private var transferring = false
    @Published var reloadID = UUID()
    @Published var columns: NavigationSplitViewVisibility = .detailOnly

    init() {
        let store = self.store
        func routes(_ store: ModStore) -> ServerRouteConfig {
            ServerRouteConfig(activeGameRoot: store.activeGameRootURL(),
                              modsDirectory: store.modsDirectoryURL,
                              imgOverridesDirectory: store.imgOverridesDirectoryURL,
                              enabledMods: store.enabledModFilenames())
        }
        server = LocalGameServer(config: routes(store))
        store.onConfigChanged = { [weak store, weak server] in
            if let store { server?.updateConfig(routes(store)) }
        }
        server.start()
    }

    func requestReload() {
        if hud.isInGame {
            let panel = NSAlert()
            panel.messageText = "Reload the game?"
            panel.informativeText = "Save first to keep your progress. Reloading returns you to the start screen."
            panel.addButton(withTitle: "Reload").hasDestructiveAction = true
            panel.addButton(withTitle: "Cancel")
            guard panel.runModal() == .alertFirstButtonReturn else { return }
        }
        reload()
    }

    private func reload() {
        store.statusBanner = nil
        store.pendingReload = false
        reloadID = UUID()
    }

    func quickSave() async {
        do {
            _ = try await bridge.quickSave().get()
            bridge.refreshHUD()
            store.statusBanner = "Quick save created"
        } catch { store.statusBanner = error.localizedDescription }
    }

    func quickLoad() {
        let alert = NSAlert()
        alert.messageText = "Load the quick save?"
        alert.informativeText = "Unsaved progress will be lost."
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            if case .failure(let error) = await bridge.quickLoad() {
                store.statusBanner = error.localizedDescription
            }
        }
    }

    func sync(upload: Bool) async {
        guard cloud.isConfigured, !cloud.isSyncing, !transferring else { return }
        transferring = true
        defer { transferring = false }
        if upload {
            do {
                let data = try await bridge.exportCloudState()
                _ = await cloud.pushSnapshot(payloadJSON: data)
            } catch { store.statusBanner = error.localizedDescription; return }
        } else {
            await cloud.checkRemoteSnapshot()
        }
        if cloud.targetMode == .folder && cloud.syncModsEnabled {
            await cloud.syncMods(with: store)
        }
    }

    func restore() async {
        guard !transferring else { return }
        transferring = true
        defer { transferring = false }
        do {
            let backup = try await bridge.exportCloudState()
            let incoming = try await cloud.pullSnapshotPayload().get()
            guard store.writePreSyncBackup(Data(backup.utf8)) else { throw CocoaError(.fileWriteUnknown) }
            try await bridge.importCloudState(payloadJSON: incoming.payloadJSON)
            cloud.didRestore(incoming)
            reload()
        } catch { store.statusBanner = error.localizedDescription }
    }
}

@main
struct DesktopApp: App {
    @StateObject private var game = GameSession()
    @AppStorage("mac.scale") private var textScale = 1.0
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Degrees of Lewdity", id: "game") {
            GameWindow(game: game, hud: game.hud, store: game.store, cloud: game.cloud)
                .frame(minWidth: 740, minHeight: 520)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1160, height: 800)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Increase Text Size") { textScale = min(1.5, textScale + 0.05) }
                    .keyboardShortcut("+").disabled(textScale >= 1.499)
                Button("Decrease Text Size") { textScale = max(0.8, textScale - 0.05) }
                    .keyboardShortcut("-").disabled(textScale <= 0.801)
                Button("Actual Size") { textScale = 1 }.keyboardShortcut("0")
            }
            CommandMenu("Game") {
                Button("Quick Save") { Task { await game.quickSave() } }.keyboardShortcut("s")
                Button("Quick Load…") { game.quickLoad() }.keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Saves and Sync") { openWindow(id: "saves") }.keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Mod Manager") { openWindow(id: "mods") }.keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Character Inspector") { openWindow(id: "character") }.keyboardShortcut("i", modifiers: [.command, .option])
                Divider()
                Button("Toggle Sidebar") { game.columns = game.columns == .detailOnly ? .all : .detailOnly }.keyboardShortcut("b")
                Button("Reload Game") { game.requestReload() }.keyboardShortcut("r")
            }
        }

        Window("Mod Manager", id: "mods") {
            ModWindow(game: game, store: game.store, catalog: game.catalog)
        }.defaultSize(width: 910, height: 640)

        Window("Character", id: "character") {
            ScrollView { CharacterPanel(hud: game.hud, expanded: true).padding(20) }
                .frame(minWidth: 290, minHeight: 400)
        }.defaultSize(width: 370, height: 760)

        Window("Saves and Sync", id: "saves") {
            SaveWindow(game: game, cloud: game.cloud, store: game.store)
        }.defaultSize(width: 580, height: 620)

        Settings { DesktopSettings(logs: game.logs) }
    }
}
