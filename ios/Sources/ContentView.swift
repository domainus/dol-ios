import SwiftUI
import UIKit

struct ShareSheetItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ContentView: View {
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    let server: LocalGameServer

    @State private var reloadToken = UUID()
    @State private var showingControlSheet = false
    @State private var shareItem: ShareSheetItem?
    @State private var buttonOffset: CGSize = .zero
    @GestureState private var dragDelta: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(red: 0.067, green: 0.075, blue: 0.102)
                .ignoresSafeArea()

            WebViewContainer(
                url: server.baseURL,
                reloadToken: reloadToken,
                modStore: modStore,
                logStore: logStore,
                onSavedFile: { url in
                    shareItem = ShareSheetItem(url: url)
                }
            )
            .ignoresSafeArea(.container, edges: .bottom)

            // Subtle draggable floating pill to open Mod & Save Manager
            Button {
                showingControlSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                    if !modStore.mods.isEmpty {
                        Text("\(modStore.mods.filter(\.enabled).count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                }
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial.opacity(0.85), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            modStore.pendingReload ? Color.accentColor : Color.white.opacity(0.2),
                            lineWidth: 1
                        )
                )
            }
            .padding(.top, 8)
            .padding(.trailing, 10)
            .offset(
                x: buttonOffset.width + dragDelta.width,
                y: buttonOffset.height + dragDelta.height
            )
            .gesture(
                DragGesture()
                    .updating($dragDelta) { value, state, _ in
                        state = value.translation
                    }
                    .onEnded { value in
                        buttonOffset.width += value.translation.width
                        buttonOffset.height += value.translation.height
                    }
            )
            .accessibilityLabel("Open DoL Mod and Save Manager")

            if let banner = modStore.statusBanner {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if modStore.pendingReload {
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
                    .background(Color.black.opacity(0.82), in: Capsule())
                    .padding(.bottom, 20)
                    .onTapGesture {
                        modStore.statusBanner = nil
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingControlSheet) {
            ControlSheetView(
                modStore: modStore,
                logStore: logStore,
                onReload: reloadGame,
                onShareFile: { url in
                    showingControlSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        shareItem = ShareSheetItem(url: url)
                    }
                }
            )
        }
        .sheet(item: $shareItem) { item in
            ActivityView(url: item.url)
                .presentationDetents([.medium, .large])
        }
        .onChange(of: modStore.statusBanner) { newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                if modStore.statusBanner == newValue {
                    withAnimation {
                        modStore.statusBanner = nil
                    }
                }
            }
        }
    }

    private func reloadGame() {
        modStore.refresh()
        syncServerConfig()
        server.ensureRunning()
        modStore.pendingReload = false
        modStore.statusBanner = nil
        reloadToken = UUID()
    }

    func syncServerConfig() {
        server.updateConfig(ServerRouteConfig(
            activeGameRoot: modStore.activeGameRootURL(),
            modsDirectory: modStore.modsDirectoryURL,
            imgOverridesDirectory: modStore.imgOverridesDirectoryURL,
            enabledMods: modStore.enabledModFilenames()
        ))
    }
}
