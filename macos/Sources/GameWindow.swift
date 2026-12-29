import SwiftUI
import WebKit

struct GameWindow: View {
    @ObservedObject var game: GameSession
    @ObservedObject var hud: GameHUDState
    @ObservedObject var store: ModStore
    @ObservedObject var cloud: CloudSyncManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reading = false
    @SceneStorage("mac.showStats") private var showStats = true
    @AppStorage("mac.width") private var width = 820.0
    @AppStorage("mac.scale") private var scale = 1.0
    @AppStorage("mac.theme") private var theme = AppleThemeAppearance.dark
    @AppStorage("mac.font") private var font = AppleReadingFont.serif
    @AppStorage("mac.animation") private var animation = true
    @AppStorage("mac.transitions") private var transitions = true
    @AppStorage("mac.atmosphere") private var atmosphere = true
    @AppStorage("mac.sound") private var sound = false
    @AppStorage("mac.volume") private var volume = 0.35
    @AppStorage("mac.numbers") private var numbers = true

    var body: some View {
        NavigationSplitView(columnVisibility: $game.columns) {
            List {
                if hud.isInGame {
                    CharacterPanel(hud: hud, expanded: false)
                        .contextMenu {
                            Button("Open Character Inspector") { openWindow(id: "character") }
                        }
                    Section("Vitals", isExpanded: $showStats) {
                        VitalSigns(hud: hud)
                    }
                    Section("Game") {
                        ForEach(hud.coreButtons + hud.modButtons) { item in
                            Button { game.bridge.clickMirroredButton(item) } label: {
                                Label(item.label == item.label.uppercased() ? item.label.capitalized : item.label, systemImage: symbol(item.normalizedKey))
                                    .foregroundStyle(item.isActive ? Color.accentColor : .primary)
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(SidebarAction(active: item.isActive))
                            .accessibilityAddTraits(item.isActive ? .isSelected : [])
                        }
                    }
                } else if hud.isStartScreen {
                    Section("Game") {
                        ForEach(["Saves", "Options", "Feats"], id: \.self) { title in
                            Button { game.bridge.openOverlay(key: title.lowercased()) } label: {
                                Label(title, systemImage: symbol(title.lowercased()))
                            }
                        }
                    }
                }
                if !hud.isInGame {
                    Section("Library") {
                        Button("Mod Manager", systemImage: "puzzlepiece.extension") { openWindow(id: "mods") }
                            .badge(store.mods.filter(\.enabled).count)
                        Button("Saves and Sync", systemImage: "icloud") { openWindow(id: "saves") }
                            .help(cloud.lastStatusMessage)
                    }
                }
            }
            .listStyle(.sidebar)
            .buttonStyle(.plain)
            .navigationSplitViewColumnWidth(min: 224, ideal: 252, max: 330)
        } detail: {
            VStack(spacing: 0) {
                if store.pendingReload {
                    HStack {
                        Text("Mods changed").foregroundStyle(.secondary)
                        Button("Reload Game") { game.requestReload() }
                    }.padding(8)
                }
                if let update = cloud.pendingRemoteUpdate {
                    Button("Review newer save from " + update.deviceName) { openWindow(id: "saves") }.padding(8)
                }
                if hud.isInGame && !hud.hasActiveOverlay {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hud.location.capitalized)
                                .font(.system(size: 29, weight: .semibold, design: .serif))
                                .lineLimit(1).minimumScaleFactor(0.72)
                            Text([hud.dateText, hud.timeText].filter { !$0.isEmpty }.joined(separator: "   ·   "))
                                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                        }
                        Spacer()
                        if !hud.weatherSummary.isEmpty {
                            ViewThatFits(in: .horizontal) {
                                Label(hud.weatherSummary, systemImage: hud.weatherSymbol).fixedSize()
                                Image(systemName: hud.weatherSymbol).accessibilityLabel(hud.weatherSummary)
                            }
                            .symbolRenderingMode(.multicolor).foregroundStyle(.secondary)
                            .help(hud.weatherSummary)
                        }
                    }
                    .padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 4)
                    .frame(maxWidth: width)
                }
                WebViewContainer(url: game.server.baseURL, reloadToken: game.reloadID,
                    effectiveScale: scale, iPadReadingLayout: false, twoFingerSidebarGesture: false,
                    numberKeyChoices: numbers, appleThemeEnabled: true, themeAppearance: theme,
                    readingFont: font, nativeUIEnabled: true, tapHapticsEnabled: false,
                    passageTransitionsEnabled: transitions && !reduceMotion, modStore: store, logStore: game.logs,
                    hudState: hud, bridge: game.bridge, onSavedFile: { cloud.mirrorExportedSave(fileURL: $0) },
                    onScrollChromeDimmed: { _ in })
                    .frame(maxWidth: hud.isInGame && !hud.hasActiveOverlay ? width : .infinity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.backdropColor)
                if let status = store.statusBanner {
                    HStack {
                        Image(systemName: "info.circle").foregroundStyle(.secondary)
                        Text(status).lineLimit(2).textSelection(.enabled).help(status)
                        Spacer()
                        Button("Dismiss", systemImage: "xmark") { store.statusBanner = nil }.labelStyle(.iconOnly)
                    }.font(.callout).padding(.horizontal, 14).padding(.vertical, 7)
                        .background(.bar)
                        .task(id: status) {
                            guard status == "Quick save created" else { return }
                            try? await Task.sleep(for: .seconds(3))
                            if !Task.isCancelled && store.statusBanner == status { store.statusBanner = nil }
                        }
                }
            }
            .background(theme.backdropColor)
            .overlay {
                if atmosphere && !reduceMotion && hud.isInGame && !hud.hasActiveOverlay {
                    AmbientAtmosphereView(hud: hud).opacity(0.45).allowsHitTesting(false)
                }
            }
            .navigationTitle(store.isLyraBuild ? "Degrees of Lewdity Lyra" : "Degrees of Lewdity")
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    if hud.isInGame {
                        Button("Back", systemImage: "chevron.left") { game.bridge.historyBack() }
                            .disabled(!hud.canGoBack).help("Previous Passage")
                        Button("Forward", systemImage: "chevron.right") { game.bridge.historyForward() }
                            .disabled(!hud.canGoForward).help("Next Passage")
                    }
                }
                ToolbarItemGroup {
                    if hud.hasActiveOverlay && (hud.isInGame || hud.isStartScreen) {
                        Button("Close Menu", systemImage: "xmark.circle") { game.bridge.closeActiveOverlay() }
                            .keyboardShortcut(.escape, modifiers: []).help("Close Menu (Esc)")
                    }
                    if hud.isInGame {
                        Button("Quick Save", systemImage: "tray.and.arrow.down") { Task { await game.quickSave() } }
                            .help("Quick Save (⌘S)")
                        Button("Quick Load", systemImage: "arrow.counterclockwise") { game.quickLoad() }
                            .disabled(!hud.hasQuickSave).help("Quick Load (⇧⌘L)")
                    }
                }
                ToolbarItemGroup {
                    Button("Reading", systemImage: "textformat.size") { reading.toggle() }
                        .help("Reading Appearance")
                        .popover(isPresented: $reading) { ReadingControls().frame(width: 280).padding(18) }
                    if hud.isInGame {
                        Button("Character", systemImage: "person.crop.rectangle") { openWindow(id: "character") }
                            .help("Character Inspector (⌥⌘I)")
                    }
                    if hud.isStartScreen && !hud.hasActiveOverlay {
                        Button("Game Information", systemImage: "info.circle") {
                            game.bridge.webView?.evaluateJavaScript("window.__macGameInfo?.()", completionHandler: nil)
                        }.help("Game Information and Links")
                    }
                    Menu {
                        Button("Saves and Sync", systemImage: "icloud") { openWindow(id: "saves") }
                        Button("Mod Manager", systemImage: "puzzlepiece.extension") { openWindow(id: "mods") }
                        Divider()
                        Button("Reload Game", systemImage: "arrow.clockwise") { game.requestReload() }
                        SettingsLink { Label("Settings", systemImage: "gearshape") }
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                    .menuIndicator(.hidden).help("More Actions")
                }
            }
        }
        .preferredColorScheme(theme.preferredColorScheme)
        .onChange(of: hud.isInGame) { _, playing in
            game.columns = playing ? .all : .detailOnly
        }
        .onChange(of: hud.hasActiveOverlay) { _, open in
            // SugarCube reuses the previous menu's scroll position across destinations.
            if open {
                game.bridge.webView?.evaluateJavaScript(
                    "document.getElementById('customOverlayContent')?.scrollTo({top:0,behavior:'instant'})",
                    completionHandler: nil)
            }
        }
        .onChange(of: animation && !reduceMotion && hud.isInGame && phase != .background, initial: true) { _, active in
            game.bridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: phase, initial: true) { _, current in
            updateSound()
            if current == .active { game.server.verifyOrRestart() }
        }
        .task { if cloud.autoSyncEnabled { await game.sync(upload: false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if cloud.autoSyncEnabled { Task { await game.sync(upload: false) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if cloud.autoSyncEnabled { Task { await game.sync(upload: true) } }
        }
        .onChange(of: sound) { updateSound() }
        .onChange(of: volume) { updateSound() }
        .onChange(of: hud.weatherSummary) { updateSound() }
        .onChange(of: hud.inCombat) { updateSound() }
    }

    private func updateSound() {
        AmbientSoundscapeEngine.shared.setForeground(phase == .active, enabled: sound, volume: volume, hud: hud)
    }

    private func symbol(_ key: String) -> String {
        ["characteristics": "person.text.rectangle", "traits": "sparkles", "journal": "book", "social": "person.2", "saves": "tray", "options": "gearshape",
         "feats": "trophy", "stats": "chart.bar", "wardrobe": "tshirt"][key] ?? "square.grid.2x2"
    }
}

private struct SidebarAction: ButtonStyle {
    let active: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 4).padding(.horizontal, 6)
            .background(active ? Color.accentColor.opacity(0.16) : Color.primary.opacity(configuration.isPressed ? 0.14 : hovered ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: 7))
            .onHover { hovered = $0 }
    }
}

struct VitalSigns: View {
    @ObservedObject var hud: GameHUDState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 9) {
            ForEach(hud.stats) { stat in
                HStack(spacing: 10) {
                    Text(stat.label).lineLimit(1).frame(minWidth: 64, alignment: .leading)
                    GeometryReader { proxy in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(stat.tintColor).frame(width: proxy.size.width * stat.fraction)
                            }
                    }.frame(height: 5)
                    Text(stat.value, format: .number.precision(.fractionLength(0)))
                        .foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 38, alignment: .trailing)
                        .contentTransition(.numericText())
                }
                .font(.callout)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: stat.value)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stat.label)
                .accessibilityValue("\(Int(stat.value)) of \(Int(stat.maxValue))")
                .help("\(stat.label) · \(Int(stat.value)) of \(Int(stat.maxValue))")
            }
        }.padding(.vertical, 4)
    }
}

struct CharacterPanel: View {
    @ObservedObject var hud: GameHUDState
    let expanded: Bool
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 18 : 10) {
            if hud.isInGame {
                if expanded {
                    portrait
                } else {
                    Button { openWindow(id: "character") } label: {
                        portrait.overlay(alignment: .topTrailing) {
                            if hovering {
                                Image(systemName: "arrow.up.right.square").padding(8)
                                    .background(.regularMaterial, in: Circle()).padding(8)
                            }
                        }
                    }.buttonStyle(.plain).onHover { hovering = $0 }
                        .accessibilityLabel("Open Character Inspector").help("Open Character Inspector (⌥⌘I)")
                }
                HStack {
                    Label(hud.formattedMoney, systemImage: "wallet.bifold").fontWeight(.semibold)
                    Spacer()
                    Label(hud.bodyTempText, systemImage: "thermometer.medium").foregroundStyle(.secondary).help(hud.bodyTempText)
                }.monospacedDigit().font(.callout).lineLimit(1).minimumScaleFactor(0.8)
                if expanded {
                    Text("Vitals").font(.title3.bold())
                    VitalSigns(hud: hud)
                    Divider()
                    if !hud.wornItems.isEmpty {
                        Text("Outfit").font(.title3.bold())
                        Group {
                            VStack(spacing: 10) {
                                ForEach(hud.wornItems) { item in
                                    HStack {
                                        Text(item.label).foregroundStyle(.secondary)
                                        Spacer()
                                        Text(item.name)
                                        Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(item.integrityColor)
                                    }.help("Condition \(item.integrity.formatted(.percent)) · Wetness \(item.wetness.formatted(.percent))")
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !hud.characterTraits.isEmpty {
                        Text("Traits").font(.headline)
                        Text(hud.characterTraits.joined(separator: " · ")).foregroundStyle(.secondary)
                    }
                    if !hud.statusLines.isEmpty {
                        Text(hud.statusLines.joined(separator: "\n")).textSelection(.enabled)
                    }
                }
            } else {
                ContentUnavailableView("Character", systemImage: "person", description: Text("Start or load a game to see your character."))
            }
        }
    }

    private var portrait: some View {
        let night = hud.dayState.lowercased() == "night"
        return ZStack {
            LinearGradient(colors: night ? [.indigo.opacity(0.55), .purple.opacity(0.12)] :
                            [.cyan.opacity(0.25), .orange.opacity(0.13)], startPoint: .top, endPoint: .bottom)
            if let banner = hud.bannerImage {
                Color.clear.overlay { Image(nsImage: banner).resizable().scaledToFill().opacity(0.65) }
            }
            Ellipse().fill(.black.opacity(0.18)).blur(radius: 4)
                .frame(width: expanded ? 110 : 65, height: 8)
                .offset(y: expanded ? 100 : 56)
            if let image = hud.portraitImage {
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                    .scaleEffect(1.26).offset(y: expanded ? 14 : 8)
            } else {
                Image(systemName: "person.crop.circle").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity).frame(height: expanded ? 260 : 150)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .bottom) {
            if let change = hud.activeChangeBadges.first {
                let badge = Text(change).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                if #available(macOS 26, *) {
                    badge.glassEffect().padding(6)
                } else {
                    badge.background(.regularMaterial, in: Capsule()).padding(6)
                }
            }
        }.accessibilityLabel("Character portrait")
    }
}
