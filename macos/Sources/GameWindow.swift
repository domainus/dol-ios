import SwiftUI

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
    @AppStorage("mac.font") private var font = AppleReadingFont.system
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
                Section("Library") {
                    Button("Mod Manager", systemImage: "puzzlepiece.extension") { openWindow(id: "mods") }
                        .badge(store.mods.filter(\.enabled).count)
                    Button("Saves and Sync", systemImage: cloud.pendingRemoteUpdate == nil ? "icloud" : "icloud.and.arrow.down") { openWindow(id: "saves") }
                        .help(cloud.lastStatusMessage)
                    SettingsLink { Label("Settings", systemImage: "gearshape") }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 400)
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
                WebViewContainer(url: game.server.baseURL, reloadToken: game.reloadID,
                    effectiveScale: scale, iPadReadingLayout: false, twoFingerSidebarGesture: false,
                    numberKeyChoices: numbers, appleThemeEnabled: true, themeAppearance: theme,
                    readingFont: font, nativeUIEnabled: true, tapHapticsEnabled: false,
                    passageTransitionsEnabled: transitions && !reduceMotion, modStore: store, logStore: game.logs,
                    hudState: hud, bridge: game.bridge, onSavedFile: { cloud.mirrorExportedSave(fileURL: $0) },
                    onScrollChromeDimmed: { _ in })
                    .frame(maxWidth: width)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.backdropColor)
                    .overlay { if atmosphere && !reduceMotion && hud.isInGame { AmbientAtmosphereView(hud: hud).allowsHitTesting(false) } }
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
            .navigationTitle(hud.isInGame && !hud.location.isEmpty ? hud.location.capitalized : (store.isLyraBuild ? "Degrees of Lewdity Lyra" : "Degrees of Lewdity"))
            .navigationSubtitle(hud.isInGame ? [hud.dateText, hud.timeText, hud.weatherSummary].filter { !$0.isEmpty }.joined(separator: "  ·  ") : "")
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
                    if hud.hasActiveOverlay {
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
                    Button("Mod Manager", systemImage: "puzzlepiece.extension") { openWindow(id: "mods") }
                        .help("Mod Manager (⇧⌘M)")
                    Button("Saves and Sync", systemImage: cloud.pendingRemoteUpdate == nil ? "icloud" : "icloud.and.arrow.down") { openWindow(id: "saves") }
                        .help("Saves and Sync (⇧⌘S)")
                    if hud.isInGame {
                        Button("Character", systemImage: "person.crop.rectangle") { openWindow(id: "character") }
                            .help("Character Inspector (⌥⌘I)")
                    }
                }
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
                    ProgressView(value: stat.fraction).tint(stat.tintColor).controlSize(.small)
                    Text(stat.value, format: .number.precision(.fractionLength(0)))
                        .foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 26, alignment: .trailing)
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
                    Label(hud.bodyTempText, systemImage: "thermometer.medium").foregroundStyle(hud.bodyTempColor)
                }.monospacedDigit().font(.callout)
                if expanded {
                    GroupBox("Vitals") { VitalSigns(hud: hud).padding(8) }
                    if !hud.wornItems.isEmpty {
                        GroupBox("Outfit") {
                            VStack(spacing: 10) {
                                ForEach(hud.wornItems) { item in
                                    LabeledContent(item.label) {
                                        Text(item.name)
                                        Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(item.integrityColor)
                                    }.help("Condition \(item.integrity.formatted(.percent)) · Wetness \(item.wetness.formatted(.percent))")
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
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
        ZStack {
            if let banner = hud.bannerImage {
                Image(nsImage: banner).resizable().scaledToFill().blur(radius: 15).opacity(0.28)
            }
            if let image = hud.portraitImage {
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit().padding(.vertical, 8)
            } else {
                Image(systemName: "person.crop.circle").font(.largeTitle).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity).frame(height: expanded ? 300 : 154)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 16))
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
