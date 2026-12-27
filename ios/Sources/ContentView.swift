import SwiftUI
import UIKit

struct ShareSheetItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = vc.popoverPresentationController {
            popover.permittedArrowDirections = []
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ContentView: View {
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var displaySettings: DisplaySettings
    @ObservedObject var hudState: GameHUDState
    @ObservedObject var webBridge: WebViewBridge
    let server: LocalGameServer

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("dol.hud.relX") private var hudRelX: Double = 0.92
    @AppStorage("dol.hud.relY") private var hudRelY: Double = 0.08

    @State private var reloadToken = UUID()
    @State private var showingControlSheet = false
    @State private var shareItem: ShareSheetItem?
    @State private var isDraggingHUD = false
    @State private var dragOffset: CGSize = .zero
    @State private var iPhoneStatsExpanded = false
    @State private var iPadSidebarVisible = true
    @State private var showingPortraitSheet = false
    @State private var confirmQuickLoad = false
    @State private var managerDetent: PresentationDetent = .large
    @State private var isReadingChromeDimmed = false

    private var useNativeInGameChrome: Bool {
        displaySettings.nativeUIEnabled && hudState.isInGame
    }

    private var useNativeStartChrome: Bool {
        displaySettings.nativeUIEnabled && !hudState.isInGame && hudState.isStartScreen
    }

    private var isIPadLayout: Bool {
        hSizeClass == .regular
    }

    private var shouldStreamLivePortrait: Bool {
        guard scenePhase == .active, displaySettings.liveAnimatedPortraitEnabled && useNativeInGameChrome else { return false }
        if isIPadLayout {
            return iPadSidebarVisible || showingPortraitSheet
        }
        return iPhoneStatsExpanded || showingPortraitSheet || displaySettings.floatingCharacterPiPEnabled
    }

    var body: some View {
        GeometryReader { geo in
            let safeSize = geo.size
            let effectiveWidth = (useNativeInGameChrome && isIPadLayout && iPadSidebarVisible)
                ? max(320, safeSize.width - 284)
                : safeSize.width
            let effectiveScale = displaySettings.effectiveScale(for: effectiveWidth)
            let pillPos = clampedHUDPoint(in: safeSize)

            ZStack {
                displaySettings.themeAppearance.backdropColor
                    .ignoresSafeArea()

                HStack(spacing: 0) {
                    // Layer 2 (iPad): Collapsible Apple-native Split Sidebar
                    if useNativeInGameChrome && isIPadLayout && iPadSidebarVisible {
                        NativeIPadSidebarView(
                            hud: hudState,
                            modStore: modStore,
                            cloudSync: cloudSync,
                            catalog: catalog,
                            scenicBackdropEnabled: displaySettings.scenicBackdropEnabled,
                            showChangeAlerts: displaySettings.characterChangeAlertsEnabled,
                            onClickDOMButton: { btn in
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                webBridge.clickMirroredButton(id: btn.id)
                            },
                            onCloseOverlay: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                webBridge.closeActiveOverlay()
                            },
                            onOpenManager: {
                                showingControlSheet = true
                            },
                            onCollapseSidebar: {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    iPadSidebarVisible = false
                                }
                            },
                            onSwitchToClassic: {
                                displaySettings.nativeUIEnabled = false
                            },
                            onHistoryBack: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                webBridge.historyBack()
                            },
                            onHistoryForward: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                webBridge.historyForward()
                            },
                            onToggleErrorReporter: {
                                webBridge.toggleErrorReporter()
                            },
                            onInspectPortrait: {
                                showingPortraitSheet = true
                            },
                            onQuickSave: {
                                Task { await performQuickSave() }
                            },
                            onQuickLoad: {
                                confirmQuickLoad = true
                            }
                        )
                        Divider()
                    }

                    ZStack {
                        WebViewContainer(
                            url: server.baseURL,
                            reloadToken: reloadToken,
                            effectiveScale: effectiveScale,
                            iPadReadingLayout: displaySettings.iPadReadingLayout,
                            twoFingerSidebarGesture: displaySettings.twoFingerSidebarGesture,
                            numberKeyChoices: displaySettings.numberKeyChoices,
                            appleThemeEnabled: displaySettings.appleThemeEnabled,
                            themeAppearance: displaySettings.themeAppearance,
                            readingFont: displaySettings.readingFont,
                            nativeUIEnabled: displaySettings.nativeUIEnabled,
                            tapHapticsEnabled: displaySettings.tapHapticsEnabled,
                            passageTransitionsEnabled: displaySettings.passageTransitionsEnabled,
                            modStore: modStore,
                            logStore: logStore,
                            hudState: hudState,
                            bridge: webBridge,
                            onSavedFile: { url in
                                cloudSync.mirrorExportedSave(fileURL: url)
                                if displaySettings.autoShareExports {
                                    shareItem = ShareSheetItem(url: url)
                                }
                            },
                            onScrollChromeDimmed: { dimmed in
                                if displaySettings.immersiveReadingMode {
                                    isReadingChromeDimmed = dimmed
                                } else if isReadingChromeDimmed {
                                    isReadingChromeDimmed = false
                                }
                            }
                        )

                        // Reactive Ambient Atmosphere (Time-of-day glow, weather particles, combat vignette)
                        if displaySettings.ambientAtmosphereEnabled && hudState.isInGame {
                            AmbientAtmosphereView(hud: hudState)
                        }

                        // Layer 2 (iPhone): Floating Liquid Glass Top Status Pill + Bottom Tab Dock
                        if useNativeInGameChrome && !isIPadLayout {
                            let compactHeight = safeSize.height < 500
                            let maxDrawerH = min(336, max(160, safeSize.height * 0.58))

                            if iPhoneStatsExpanded {
                                Color.black.opacity(0.001)
                                    .ignoresSafeArea()
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                            iPhoneStatsExpanded = false
                                        }
                                    }
                            }

                            VStack(spacing: 0) {
                                NativeIPhoneTopBar(
                                    hud: hudState,
                                    isExpanded: $iPhoneStatsExpanded,
                                    maxDrawerHeight: maxDrawerH,
                                    isCompactHeight: compactHeight,
                                    showMiniPortrait: displaySettings.miniPortraitInTopBar,
                                    showChangeAlerts: displaySettings.characterChangeAlertsEnabled,
                                    scenicBackdropEnabled: displaySettings.scenicBackdropEnabled,
                                    isChromeDimmed: displaySettings.immersiveReadingMode && isReadingChromeDimmed,
                                    onRestoreChrome: { isReadingChromeDimmed = false },
                                    onCloseOverlay: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.closeActiveOverlay()
                                    },
                                    onHistoryBack: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.historyBack()
                                    },
                                    onHistoryForward: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.historyForward()
                                    },
                                    onToggleErrorReporter: {
                                        webBridge.toggleErrorReporter()
                                    },
                                    onInspectPortrait: {
                                        showingPortraitSheet = true
                                    },
                                    onQuickSave: {
                                        Task { await performQuickSave() }
                                    },
                                    onQuickLoad: {
                                        confirmQuickLoad = true
                                    }
                                )
                                Spacer(minLength: 0)
                                NativeIPhoneBottomBar(
                                    hud: hudState,
                                    modStore: modStore,
                                    cloudSync: cloudSync,
                                    catalog: catalog,
                                    isCompactHeight: compactHeight,
                                    isChromeDimmed: displaySettings.immersiveReadingMode && isReadingChromeDimmed,
                                    onRestoreChrome: { isReadingChromeDimmed = false },
                                    onClickDOMButton: { btn in
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        iPhoneStatsExpanded = false
                                        webBridge.clickMirroredButton(id: btn.id)
                                    },
                                    onOpenManager: {
                                        showingControlSheet = true
                                    },
                                    onSwitchToClassic: {
                                        displaySettings.nativeUIEnabled = false
                                    },
                                    onHistoryBack: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.historyBack()
                                    },
                                    onHistoryForward: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.historyForward()
                                    },
                                    onToggleErrorReporter: {
                                        webBridge.toggleErrorReporter()
                                    },
                                    onQuickSave: {
                                        Task { await performQuickSave() }
                                    },
                                    onQuickLoad: {
                                        confirmQuickLoad = true
                                    }
                                )
                            }

                            // Optional Floating Draggable PiP Character Card (iPhone)
                            if displaySettings.floatingCharacterPiPEnabled && !iPhoneStatsExpanded && !hudState.hasActiveOverlay {
                                FloatingCharacterPiPView(
                                    hud: hudState,
                                    containerSize: safeSize,
                                    scenicBackdropEnabled: displaySettings.scenicBackdropEnabled,
                                    showChangeAlerts: displaySettings.characterChangeAlertsEnabled,
                                    onInspectPortrait: {
                                        showingPortraitSheet = true
                                    }
                                )
                            }
                        }

                        // Main Menu (Start Screen): Floating Liquid Glass Saves / Quick Load / Options / Manager Bar
                        if useNativeStartChrome {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                NativeStartScreenBar(
                                    hud: hudState,
                                    modStore: modStore,
                                    cloudSync: cloudSync,
                                    catalog: catalog,
                                    onOpenOverlay: { key in
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.openOverlay(key: key)
                                    },
                                    onCloseOverlay: {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        webBridge.closeActiveOverlay()
                                    },
                                    onQuickLoad: {
                                        confirmQuickLoad = true
                                    },
                                    onOpenManager: {
                                        showingControlSheet = true
                                    }
                                )
                            }
                        }

                        // Collapsed iPad sidebar restore Liquid Glass controls
                        if useNativeInGameChrome && isIPadLayout && !iPadSidebarVisible {
                            VStack {
                                HStack(spacing: 8) {
                                    LiquidGlassGroup(spacing: 8) {
                                        HStack(spacing: 8) {
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.22)) {
                                                    iPadSidebarVisible = true
                                                }
                                            } label: {
                                                Image(systemName: "sidebar.left")
                                                    .font(.subheadline.weight(.semibold))
                                                    .frame(width: 38, height: 38)
                                            }
                                            .buttonStyle(.plain)
                                            .liquidGlassCircle(interactive: true)

                                            if hudState.hasActiveOverlay {
                                                Button("Close Overlay") {
                                                    webBridge.closeActiveOverlay()
                                                }
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 9)
                                                .buttonStyle(.plain)
                                                .liquidGlassCapsule(interactive: true, tint: .accentColor)
                                            }
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                Spacer()
                            }
                        }
                    }
                }

                // Feature #6: iPad hardware keyboard shortcuts (zero visual footprint)
                VStack {
                    Button("Reload Game") { reloadGame() }
                        .keyboardShortcut("r", modifiers: .command)
                    Button("Toggle DoL Manager") { showingControlSheet.toggle() }
                        .keyboardShortcut("m", modifiers: .command)
                    Button("Toggle Sidebar") {
                        if useNativeInGameChrome && isIPadLayout {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                iPadSidebarVisible.toggle()
                            }
                        } else {
                            webBridge.toggleSidebar()
                        }
                    }
                    .keyboardShortcut("b", modifiers: .command)
                    Button("Sync to iCloud") {
                        Task { await pushToCloud(force: true) }
                    }
                    .keyboardShortcut("s", modifiers: .command)
                }
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // Classic UI (when Native HUD is off or before Start screen loads): show draggable Manager pill
                if !useNativeInGameChrome && !useNativeStartChrome {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showingControlSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                                .font(.system(size: isIPadLayout ? 15 : 13, weight: .semibold))
                            if !modStore.mods.isEmpty {
                                Text("\(modStore.mods.filter(\.enabled).count)")
                                    .font(.system(size: isIPadLayout ? 12 : 11, weight: .bold, design: .rounded))
                            }
                            if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty || catalog.availableAppUpdate != nil {
                                Circle()
                                    .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                    .frame(width: 7, height: 7)
                            }
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, isIPadLayout ? 13 : 11)
                        .padding(.vertical, isIPadLayout ? 9 : 8)
                        .liquidGlassCapsule(interactive: true, tint: modStore.pendingReload ? .accentColor : nil)
                    }
                    .opacity((isDraggingHUD || modStore.pendingReload || cloudSync.pendingRemoteUpdate != nil) ? 1.0 : 0.72)
                    .position(
                        x: min(max(36, pillPos.x + dragOffset.width), max(36, safeSize.width - 36)),
                        y: min(max(24, pillPos.y + dragOffset.height), max(24, safeSize.height - 32))
                    )
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                isDraggingHUD = true
                                dragOffset = value.translation
                            }
                            .onEnded { value in
                                let finalX = min(max(36, pillPos.x + value.translation.width), max(36, safeSize.width - 36))
                                let finalY = min(max(24, pillPos.y + value.translation.height), max(24, safeSize.height - 32))
                                let snappedX: CGFloat = finalX < safeSize.width * 0.5 ? 40 : max(40, safeSize.width - 40)
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    hudRelX = safeSize.width > 0 ? Double(snappedX / safeSize.width) : 0.92
                                    hudRelY = safeSize.height > 0 ? Double(finalY / safeSize.height) : 0.08
                                    dragOffset = .zero
                                    isDraggingHUD = false
                                }
                            }
                    )
                    .accessibilityLabel("Open DoL Mod and Save Manager")
                }

                // Bottom toast banner (save export / mod installed / newer iCloud save)
                VStack {
                    Spacer()
                    if let remote = cloudSync.pendingRemoteUpdate {
                        HStack(spacing: 10) {
                            Image(systemName: "icloud.and.arrow.down.fill")
                                .foregroundStyle(.cyan)
                            Text("Newer iCloud save from \(remote.deviceName)")
                                .font(.caption)
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Button("Restore") {
                                Task { await pullFromCloud() }
                            }
                            .font(.caption.bold())
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            Button {
                                cloudSync.pendingRemoteUpdate = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.86), in: Capsule())
                        .padding(.bottom, ((useNativeInGameChrome && !isIPadLayout) || useNativeStartChrome) ? 76 : 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let banner = modStore.statusBanner {
                        HStack(spacing: 10) {
                            Text(banner)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            if let saveURL = modStore.latestExportedSaveURL, banner.hasPrefix("Saved to Files") {
                                Button("Share") {
                                    shareItem = ShareSheetItem(url: saveURL)
                                }
                                .font(.caption.bold())
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            } else if modStore.pendingReload {
                                Button("Reload") {
                                    reloadGame()
                                }
                                .font(.caption.bold())
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.86), in: Capsule())
                        .padding(.bottom, ((useNativeInGameChrome && !isIPadLayout) || useNativeStartChrome) ? 76 : 18)
                        .onTapGesture {
                            modStore.statusBanner = nil
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: modStore.statusBanner)
                .animation(.easeInOut(duration: 0.2), value: cloudSync.pendingRemoteUpdate)
            }
            .sheet(isPresented: $showingControlSheet) {
                ControlSheetView(
                    modStore: modStore,
                    logStore: logStore,
                    catalog: catalog,
                    cloudSync: cloudSync,
                    displaySettings: displaySettings,
                    webBridge: webBridge,
                    viewportWidth: effectiveWidth,
                    onReload: reloadGame,
                    onShareFile: { url in
                        showingControlSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            shareItem = ShareSheetItem(url: url)
                        }
                    },
                    onPushCloudSync: { force in
                        await pushToCloud(force: force)
                    },
                    onPullCloudSync: {
                        await pullFromCloud()
                    }
                )
                .presentationDetents(isIPadLayout ? [.large] : [.large, .medium], selection: $managerDetent)
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $shareItem) { item in
                ActivityView(url: item.url)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingPortraitSheet) {
                CharacterPortraitSheet(
                    hud: hudState,
                    scenicBackdropEnabled: displaySettings.scenicBackdropEnabled,
                    onShareSnapshot: { url in
                        showingPortraitSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            shareItem = ShareSheetItem(url: url)
                        }
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .confirmationDialog("Load Quick Save?", isPresented: $confirmQuickLoad) {
                Button("Load Quick Save", role: .destructive) {
                    Task { await performQuickLoad() }
                }
            } message: {
                Text(hudState.quickSaveLabel.isEmpty
                    ? "Restore your dedicated Quick Save snapshot?"
                    : "Restore Quick Save from \(hudState.quickSaveLabel)? Unsaved progress since then will be replaced.")
            }
        }
        .preferredColorScheme(displaySettings.appleThemeEnabled ? displaySettings.themeAppearance.preferredColorScheme : .dark)
        .onAppear {
            hudState.onImmersionEvent = { event in
                ContextualHapticsEngine.shared.handle(event, enabled: displaySettings.contextualHapticsEnabled)
            }
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: displaySettings.immersiveReadingMode) { enabled in
            if !enabled { isReadingChromeDimmed = false }
        }
        .onChange(of: displaySettings.ambientSoundscapeEnabled) { enabled in
            AmbientSoundscapeEngine.shared.configure(
                enabled: enabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
        }
        .onChange(of: displaySettings.ambientSoundscapeVolume) { vol in
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: vol,
                hud: hudState
            )
        }
        .onChange(of: hudState.passageTitle) { _ in
            isReadingChromeDimmed = false
            if iPhoneStatsExpanded {
                withAnimation(.easeOut(duration: 0.2)) {
                    iPhoneStatsExpanded = false
                }
            }
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: hudState.weather) { _ in
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: hudState.inCombat) { _ in
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: hudState.isInGame) { _ in
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: hudState.isOutside) { _ in
            AmbientSoundscapeEngine.shared.configure(
                enabled: displaySettings.ambientSoundscapeEnabled,
                volume: displaySettings.ambientSoundscapeVolume,
                hud: hudState
            )
            webBridge.setPortraitAnimationStreaming(shouldStreamLivePortrait)
        }
        .onChange(of: shouldStreamLivePortrait) { active in
            webBridge.setPortraitAnimationStreaming(active)
        }
        .onChange(of: hudState.hasActiveOverlay) { isOpen in
            if isOpen && iPhoneStatsExpanded {
                withAnimation(.easeOut(duration: 0.2)) {
                    iPhoneStatsExpanded = false
                }
            }
        }
        .onChange(of: modStore.statusBanner) { newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
                if modStore.statusBanner == newValue {
                    withAnimation {
                        modStore.statusBanner = nil
                    }
                }
            }
        }
    }

    private func clampedHUDPoint(in size: CGSize) -> CGPoint {
        let x = min(max(36, CGFloat(hudRelX) * size.width), max(36, size.width - 36))
        let y = min(max(24, CGFloat(hudRelY) * size.height), max(24, size.height - 32))
        return CGPoint(x: x, y: y)
    }

    private func reloadGame() {
        modStore.refresh()
        server.ensureRunning()
        modStore.pendingReload = false
        modStore.statusBanner = nil
        iPhoneStatsExpanded = false
        reloadToken = UUID()
    }

    private func performQuickSave() async {
        let res = await webBridge.quickSave()
        switch res {
        case .success(let label):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            modStore.statusBanner = "Quick Saved (\(label))"
        case .failure(let err):
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            modStore.statusBanner = err.localizedDescription
        }
    }

    private func performQuickLoad() async {
        let res = await webBridge.quickLoad()
        switch res {
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            iPhoneStatsExpanded = false
            modStore.statusBanner = "Quick Save loaded"
        case .failure(let err):
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            modStore.statusBanner = err.localizedDescription
        }
    }

    private func pushToCloud(force: Bool) async {
        do {
            let payload = try await webBridge.exportCloudState()
            let ok = await cloudSync.pushSnapshot(payloadJSON: payload, force: force)
            if ok {
                modStore.statusBanner = "Saves synced to iCloud Drive"
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } catch {
            modStore.statusBanner = "iCloud push failed: \(error.localizedDescription)"
        }
    }

    private func pullFromCloud() async {
        if let currentPayload = try? await webBridge.exportCloudState(),
           let data = currentPayload.data(using: .utf8) {
            modStore.writePreSyncBackup(data)
        }

        let result = await cloudSync.pullSnapshotPayload()
        switch result {
        case .success(let envelope):
            do {
                try await webBridge.importCloudState(payloadJSON: envelope.payloadJSON)
                modStore.statusBanner = "Restored saves from \(envelope.deviceName)"
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                reloadGame()
            } catch {
                modStore.statusBanner = "Restore import failed: \(error.localizedDescription)"
            }
        case .failure(let err):
            modStore.statusBanner = err.localizedDescription
        }
    }
}
