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
    @ObservedObject var webBridge: WebViewBridge
    let server: LocalGameServer

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @AppStorage("dol.hud.relX") private var hudRelX: Double = 0.92
    @AppStorage("dol.hud.relY") private var hudRelY: Double = 0.08

    @State private var reloadToken = UUID()
    @State private var showingControlSheet = false
    @State private var shareItem: ShareSheetItem?
    @State private var isDraggingHUD = false
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let safeSize = geo.size
            let effectiveScale = displaySettings.effectiveScale(for: safeSize.width)
            let pillPos = clampedHUDPoint(in: safeSize)

            ZStack {
                Color(red: 0.067, green: 0.075, blue: 0.102)
                    .ignoresSafeArea()

                WebViewContainer(
                    url: server.baseURL,
                    reloadToken: reloadToken,
                    effectiveScale: effectiveScale,
                    iPadReadingLayout: displaySettings.iPadReadingLayout,
                    twoFingerSidebarGesture: displaySettings.twoFingerSidebarGesture,
                    numberKeyChoices: displaySettings.numberKeyChoices,
                    modStore: modStore,
                    logStore: logStore,
                    bridge: webBridge,
                    onSavedFile: { url in
                        cloudSync.mirrorExportedSave(fileURL: url)
                        if displaySettings.autoShareExports {
                            shareItem = ShareSheetItem(url: url)
                        }
                    }
                )
                .ignoresSafeArea(.container, edges: .bottom)

                // Feature #6: iPad hardware keyboard shortcuts (zero visual footprint)
                VStack {
                    Button("Reload Game") { reloadGame() }
                        .keyboardShortcut("r", modifiers: .command)
                    Button("Toggle DoL Manager") { showingControlSheet.toggle() }
                        .keyboardShortcut("m", modifiers: .command)
                    Button("Toggle Sidebar") { webBridge.toggleSidebar() }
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

                // Draggable, edge-snapping, viewport-clamped floating manager pill
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showingControlSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                            .font(.system(size: hSizeClass == .regular ? 15 : 13, weight: .semibold))
                        if !modStore.mods.isEmpty {
                            Text("\(modStore.mods.filter(\.enabled).count)")
                                .font(.system(size: hSizeClass == .regular ? 12 : 11, weight: .bold, design: .rounded))
                        }
                        if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty {
                            Circle()
                                .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.95))
                    .padding(.horizontal, hSizeClass == .regular ? 13 : 10)
                    .padding(.vertical, hSizeClass == .regular ? 9 : 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                modStore.pendingReload ? Color.accentColor : Color.white.opacity(0.22),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                }
                .opacity((isDraggingHUD || modStore.pendingReload || cloudSync.pendingRemoteUpdate != nil) ? 1.0 : 0.62)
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
                        .padding(.bottom, 18)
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
                        .padding(.bottom, 18)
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
                    viewportWidth: safeSize.width,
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
                .presentationDetents(hSizeClass == .regular ? [.large] : [.medium, .large])
            }
            .sheet(item: $shareItem) { item in
                ActivityView(url: item.url)
                    .presentationDetents([.medium, .large])
            }
        }
        .preferredColorScheme(.dark)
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
        reloadToken = UUID()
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
