import SwiftUI
import UIKit

// MARK: - iOS 26/27 Liquid Glass Helpers (with iOS 16–18 Material Fallback)

extension View {
    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: Capsule())
                } else {
                    self.glassEffect(.regular.tint(tint), in: Capsule())
                }
            } else {
                if interactive {
                    self.glassEffect(.regular.interactive(), in: Capsule())
                } else {
                    self.glassEffect(.regular, in: Capsule())
                }
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder((tint ?? Color.primary).opacity(0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
    }

    @ViewBuilder
    func liquidGlassCircle(interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: Circle())
                } else {
                    self.glassEffect(.regular.tint(tint), in: Circle())
                }
            } else {
                if interactive {
                    self.glassEffect(.regular.interactive(), in: Circle())
                } else {
                    self.glassEffect(.regular, in: Circle())
                }
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder((tint ?? Color.primary).opacity(0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
    }

    @ViewBuilder
    func liquidGlassCard(cornerRadius: CGFloat = 22, interactive: Bool = false, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            if let tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            } else {
                if interactive {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular, in: shape)
                }
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder((tint ?? Color.primary).opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
        }
    }
}

struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - Shared Helpers

private func sfSymbol(forButtonKey key: String) -> String {
    switch key {
    case "characteristics": return "person.text.rectangle"
    case "social": return "person.2.fill"
    case "traits": return "sparkles"
    case "journal": return "book.closed.fill"
    case "stats", "statistics": return "chart.bar.fill"
    case "feats": return "trophy.fill"
    case "cheats": return "wand.and.stars"
    case "options": return "gearshape.fill"
    case "saves": return "square.and.arrow.down.fill"
    default: return "puzzlepiece.extension.fill"
    }
}

private struct StatGaugeRow: View {
    let stat: HUDStatItem

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(stat.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(round(stat.fraction * 100)))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(stat.tintColor.gradient)
                        .frame(width: max(4, geo.size.width * stat.fraction))
                        .animation(.easeOut(duration: 0.25), value: stat.fraction)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stat.label)
        .accessibilityValue("\(Int(round(stat.fraction * 100))) percent")
    }
}

private struct EnvironmentAndInventoryPills: View {
    @ObservedObject var hud: GameHUDState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Label(hud.isOutside ? "Outside" : "Inside", systemImage: hud.isOutside ? "sun.horizon.fill" : "house.fill")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.09), in: Capsule())

                if !hud.bodyTempText.isEmpty {
                    Label(hud.bodyTempText, systemImage: "thermometer.medium")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(hud.bodyTempColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(hud.bodyTempColor.opacity(0.15), in: Capsule())
                }

                if hud.sprayMax > 0 {
                    Label("Spray \(hud.sprayCount)/\(hud.sprayMax)", systemImage: "bolt.shield.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                }

                if hud.condomCount > 0 {
                    Label("Condoms \(hud.condomCount)", systemImage: "shield.lefthalf.filled")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.pink.opacity(0.15), in: Capsule())
                }
            }
        }
    }
}

// MARK: - iPad Native Liquid Glass Split Sidebar (Layer 2)

struct NativeIPadSidebarView: View {
    @ObservedObject var hud: GameHUDState
    @ObservedObject var modStore: ModStore
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var catalog: ModCatalogService
    @Environment(\.colorScheme) private var colorScheme
    let scenicBackdropEnabled: Bool
    let showChangeAlerts: Bool
    let onClickDOMButton: (MirroredDOMButton) -> Void
    let onCloseOverlay: () -> Void
    let onOpenManager: () -> Void
    let onCollapseSidebar: () -> Void
    let onSwitchToClassic: () -> Void
    let onHistoryBack: () -> Void
    let onHistoryForward: () -> Void
    let onToggleErrorReporter: () -> Void
    let onInspectPortrait: () -> Void
    let onQuickSave: () -> Void
    let onQuickLoad: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header with Undo/Redo, Error badge, and Collapse
            HStack(spacing: 8) {
                Text(hud.location.isEmpty ? "Degrees of Lewdity" : hud.location)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)

                if hud.errorCount > 0 {
                    Button(action: onToggleErrorReporter) {
                        Label("\(hud.errorCount)", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show Game Errors")
                }

                Button(action: onHistoryBack) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.caption.weight(.semibold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .liquidGlassCircle(interactive: true)
                .opacity(hud.canGoBack ? 1.0 : 0.35)
                .disabled(!hud.canGoBack)
                .accessibilityLabel("Undo")

                if hud.canGoForward {
                    Button(action: onHistoryForward) {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCircle(interactive: true)
                    .accessibilityLabel("Forward")
                }

                Button(action: onCollapseSidebar) {
                    Image(systemName: "sidebar.left")
                        .font(.caption.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .liquidGlassCircle(interactive: true)
                .accessibilityLabel("Collapse Sidebar")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 12) {
                    // Character Portrait + Weather Skybox + Time / Weather / Money card
                    VStack(spacing: 10) {
                        Button(action: onInspectPortrait) {
                            HStack(alignment: .center, spacing: 0) {
                                if let sky = hud.weatherImage {
                                    Image(uiImage: sky)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 52, height: 152)
                                        .clipped()
                                }
                                ZStack(alignment: .bottomTrailing) {
                                    if scenicBackdropEnabled, let bgImg = hud.bannerImage ?? hud.weatherImage {
                                        Image(uiImage: bgImg)
                                            .resizable()
                                            .scaledToFill()
                                            .blur(radius: 10)
                                            .opacity(0.45)
                                            .overlay(Color.black.opacity(0.32))
                                            .clipped()
                                    } else {
                                        Color.black.opacity(0.28)
                                    }
                                    if let img = hud.portraitImage {
                                        Image(uiImage: img)
                                            .interpolation(.none)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .padding(4)
                                            .animation(.easeInOut(duration: 0.2), value: hud.portraitRevision)
                                    } else {
                                        Image(systemName: "person.crop.square")
                                            .font(.title2)
                                            .foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    }
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.8))
                                        .padding(5)
                                        .background(Color.black.opacity(0.45), in: Circle())
                                        .padding(6)
                                }
                                .frame(maxWidth: .infinity, minHeight: 152, maxHeight: 152)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Character portrait and weather skybox")
                        .accessibilityHint("Double-tap to inspect full size")

                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Image(systemName: hud.weatherSymbol)
                                        .foregroundStyle(.tint)
                                    Text(hud.timeText.isEmpty ? "—" : hud.timeText)
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                }
                                if !hud.dateText.isEmpty {
                                    Text(hud.dateText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if !hud.weatherSummary.isEmpty {
                                    Text(hud.weatherSummary)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Text(hud.formattedMoney)
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }

                        EnvironmentAndInventoryPills(hud: hud)

                        if showChangeAlerts && !hud.activeChangeBadges.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(hud.activeChangeBadges, id: \.self) { badge in
                                        Label(badge, systemImage: "sparkle")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                                    }
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        HStack(spacing: 8) {
                            Button(action: onQuickSave) {
                                Label("Quick Save", systemImage: "bolt.circle.fill")
                                    .font(.caption2.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                            .liquidGlassCapsule(interactive: true)
                            .accessibilityHint("Saves a dedicated quick snapshot without overwriting manual slots")

                            Button(action: onQuickLoad) {
                                Label("Quick Load", systemImage: "arrow.counterclockwise.circle.fill")
                                    .font(.caption2.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                            .liquidGlassCapsule(interactive: true)
                            .opacity(hud.hasQuickSave ? 1.0 : 0.35)
                            .disabled(!hud.hasQuickSave)
                            .accessibilityValue(hud.hasQuickSave ? hud.quickSaveLabel : "None")
                        }
                    }
                    .padding(12)
                    .liquidGlassCard(cornerRadius: 18)

                    if !hud.combatEffects.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(hud.combatEffects, id: \.self) { fx in
                                Label(fx, systemImage: "flame.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.red)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .liquidGlassCard(cornerRadius: 14, tint: .red)
                    }

                    if hud.hasActiveOverlay {
                        Button(action: onCloseOverlay) {
                            Label("Close Open Overlay", systemImage: "xmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCapsule(interactive: true, tint: .accentColor)
                    }

                    // Schedule reminder & outfit summary
                    if !hud.statusLines.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(hud.statusLines, id: \.self) { line in
                                Text(line)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .liquidGlassCard(cornerRadius: 16)
                    }

                    // Live Stat Meters (includes Allure & temporary status bars)
                    if !hud.stats.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(hud.stats) { stat in
                                StatGaugeRow(stat: stat)
                            }
                        }
                        .padding(12)
                        .liquidGlassCard(cornerRadius: 18)
                    }

                    if !hud.tipText.isEmpty {
                        Text(hud.tipText)
                            .font(.caption2)
                            .foregroundStyle(colorScheme == .light ? Color(red: 0.58, green: 0.36, blue: 0.0) : Color.yellow.opacity(0.95))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .liquidGlassCard(cornerRadius: 14, tint: colorScheme == .light ? .orange : .yellow)
                    }

                    // Core Game Overlays Grid
                    if !hud.coreButtons.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("GAME")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(hud.coreButtons) { btn in
                                    Button {
                                        onClickDOMButton(btn)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: sfSymbol(forButtonKey: btn.normalizedKey))
                                                .font(.caption)
                                            Text(btn.label)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 9)
                                        .liquidGlassCard(
                                            cornerRadius: 13,
                                            interactive: true,
                                            tint: btn.isActive ? .accentColor : nil
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Auto-Discovered Mod Buttons (100% Mod Compatible!)
                    if !hud.modButtons.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("MODS (\(hud.modButtons.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            ForEach(hud.modButtons) { btn in
                                Button {
                                    onClickDOMButton(btn)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "puzzlepiece.extension.fill")
                                            .font(.caption)
                                            .foregroundStyle(.tint)
                                        Text(btn.label)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .liquidGlassCard(cornerRadius: 13, interactive: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(12)
            }

            // Footer controls in Liquid Glass
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: onOpenManager) {
                        HStack(spacing: 6) {
                            Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                            Text("DoL Manager")
                                .font(.caption.weight(.semibold))
                            if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty || catalog.availableAppUpdate != nil {
                                Circle()
                                    .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                    .frame(width: 7, height: 7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true, tint: .accentColor)

                    Menu {
                        Button("Switch to Classic Web Sidebar", action: onSwitchToClassic)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(interactive: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .frame(width: 284)
        .background(.ultraThinMaterial)
    }
}

// MARK: - iPhone Floating Liquid Glass Top Status Pill + Expandable Glass Drawer

struct NativeIPhoneTopBar: View {
    @ObservedObject var hud: GameHUDState
    @Binding var isExpanded: Bool
    let maxDrawerHeight: CGFloat
    let isCompactHeight: Bool
    let showMiniPortrait: Bool
    let showChangeAlerts: Bool
    let scenicBackdropEnabled: Bool
    let isChromeDimmed: Bool
    let onRestoreChrome: () -> Void
    let onCloseOverlay: () -> Void
    let onHistoryBack: () -> Void
    let onHistoryForward: () -> Void
    let onToggleErrorReporter: () -> Void
    let onInspectPortrait: () -> Void
    let onQuickSave: () -> Void
    let onQuickLoad: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var portraitPulse = false

    var body: some View {
        LiquidGlassGroup(spacing: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Main Floating Liquid Glass Status Pill (entire pill is a single hit target)
                    Button {
                        onRestoreChrome()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                if showMiniPortrait, let portrait = hud.portraitImage {
                                    ZStack {
                                        Color.black.opacity(0.35)
                                        Image(uiImage: portrait)
                                            .interpolation(.none)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 26, height: 26, alignment: .top)
                                    }
                                    .frame(width: 24, height: 24)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                portraitPulse ? Color.accentColor : Color.primary.opacity(0.2),
                                                lineWidth: portraitPulse ? 1.8 : 0.8
                                            )
                                    )
                                    .scaleEffect(portraitPulse ? 1.12 : 1.0)
                                    .animation(.spring(response: 0.3, dampingFraction: 0.65), value: portraitPulse)
                                } else {
                                    Image(systemName: hud.weatherSymbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tint)
                                }
                                Text(hud.timeText.isEmpty ? hud.location : hud.timeText)
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .lineLimit(1)
                                if !hud.temperatureText.isEmpty {
                                    Text(hud.temperatureText)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if !hud.location.isEmpty && !hud.timeText.isEmpty {
                                    Text("•")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(hud.location)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 4)

                            // Mini severity dots for Stress / Pain / Fatigue / Control
                            HStack(spacing: 4) {
                                ForEach(hud.stats.prefix(4)) { stat in
                                    Circle()
                                        .fill(stat.tintColor)
                                        .frame(width: 6, height: 6)
                                        .opacity(stat.fraction > 0.15 || stat.invertSeverity ? 1.0 : 0.3)
                                }
                            }

                            Text(hud.formattedMoney)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.green)
                                .lineLimit(1)
                                .layoutPriority(1)

                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, isCompactHeight ? 6 : 9)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityLabel("\(hud.timeText), \(hud.location), \(hud.formattedMoney)\(hud.weatherSummary.isEmpty ? "" : ", \(hud.weatherSummary)")")
                    .accessibilityHint(isExpanded ? "Double-tap to collapse status drawer" : "Double-tap to expand character and stats")

                    if hud.errorCount > 0 {
                        Button(action: onToggleErrorReporter) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCircle(interactive: true, tint: .red)
                        .accessibilityLabel("Show Game Errors")
                    }

                    if hud.hasActiveOverlay {
                        Button(action: onCloseOverlay) {
                            Text("Close")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCapsule(interactive: true, tint: .accentColor)
                        .layoutPriority(2)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .opacity((isChromeDimmed && !isExpanded && !hud.hasActiveOverlay) ? 0.42 : 1.0)
                .scaleEffect((isChromeDimmed && !isExpanded && !hud.hasActiveOverlay) ? 0.97 : 1.0, anchor: .top)
                .animation(.easeInOut(duration: 0.24), value: isChromeDimmed)
                .onChange(of: hud.portraitRevision) { _ in
                    portraitPulse = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                        portraitPulse = false
                    }
                }

                // Live Character Change Pills (floats briefly below the top pill on outfit/state shifts)
                if showChangeAlerts && !isExpanded && !hud.hasActiveOverlay && !hud.activeChangeBadges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(hud.activeChangeBadges, id: \.self) { badge in
                            Label(badge, systemImage: "sparkle")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .liquidGlassCapsule(tint: .accentColor)
                        }
                    }
                    .padding(.horizontal, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hud.activeChangeBadges)
                }

                // Floating Liquid Glass Expanded Character + Weather + Stats Card
                if isExpanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if !hud.combatEffects.isEmpty {
                                HStack(spacing: 6) {
                                    Image(systemName: "flame.fill")
                                        .foregroundStyle(.red)
                                    Text(hud.combatEffects.joined(separator: " • "))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.red)
                                        .lineLimit(2)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            HStack(alignment: .top, spacing: 12) {
                                Button(action: onInspectPortrait) {
                                    HStack(spacing: 0) {
                                        if let sky = hud.weatherImage {
                                            Image(uiImage: sky)
                                                .interpolation(.none)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 36, height: 142)
                                                .clipped()
                                        }
                                        ZStack(alignment: .bottomTrailing) {
                                            if scenicBackdropEnabled, let bgImg = hud.bannerImage ?? hud.weatherImage {
                                                Image(uiImage: bgImg)
                                                    .resizable()
                                                    .scaledToFill()
                                                    .blur(radius: 9)
                                                    .opacity(0.45)
                                                    .overlay(Color.black.opacity(0.32))
                                                    .clipped()
                                            } else {
                                                Color.black.opacity(0.32)
                                            }
                                            if let img = hud.portraitImage {
                                                Image(uiImage: img)
                                                    .interpolation(.none)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                                    .padding(2)
                                                    .animation(.easeInOut(duration: 0.2), value: hud.portraitRevision)
                                            } else {
                                                Image(systemName: "person.crop.square")
                                                    .font(.title3)
                                                    .foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            }
                                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(.white.opacity(0.8))
                                                .padding(4)
                                                .background(Color.black.opacity(0.45), in: Circle())
                                                .padding(4)
                                        }
                                        .frame(width: 108, height: 142)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Character portrait and weather skybox")
                                .accessibilityHint("Double-tap to inspect full size")

                                VStack(spacing: 6) {
                                    ForEach(hud.stats) { stat in
                                        StatGaugeRow(stat: stat)
                                    }
                                }
                            }

                            EnvironmentAndInventoryPills(hud: hud)

                        if showChangeAlerts && !hud.activeChangeBadges.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(hud.activeChangeBadges, id: \.self) { badge in
                                        Label(badge, systemImage: "sparkle")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                                    }
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                            if !hud.statusLines.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(hud.statusLines, id: \.self) { line in
                                        Text(line)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }

                            if !hud.tipText.isEmpty {
                                Text(hud.tipText)
                                    .font(.caption2)
                                    .foregroundStyle(colorScheme == .light ? Color(red: 0.58, green: 0.36, blue: 0.0) : Color.yellow.opacity(0.95))
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            HStack(spacing: 8) {
                                Button(action: onQuickSave) {
                                    Label("Quick Save", systemImage: "bolt.circle.fill")
                                        .font(.caption2.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .liquidGlassCapsule(interactive: true)

                                Button(action: onQuickLoad) {
                                    Label("Quick Load", systemImage: "arrow.counterclockwise.circle.fill")
                                        .font(.caption2.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .liquidGlassCapsule(interactive: true)
                                .opacity(hud.hasQuickSave ? 1.0 : 0.35)
                                .disabled(!hud.hasQuickSave)

                                Button(action: onHistoryBack) {
                                    Label("Undo", systemImage: "arrow.uturn.backward")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .liquidGlassCapsule(interactive: true)
                                .opacity(hud.canGoBack ? 1.0 : 0.35)
                                .disabled(!hud.canGoBack)

                                if hud.canGoForward {
                                    Button(action: onHistoryForward) {
                                        Image(systemName: "arrow.uturn.forward")
                                            .font(.caption2.weight(.semibold))
                                            .padding(6)
                                    }
                                    .buttonStyle(.plain)
                                    .liquidGlassCircle(interactive: true)
                                    .accessibilityLabel("Step Forward")
                                }
                            }

                            HStack(spacing: 8) {
                                if !hud.dateText.isEmpty {
                                    Text(hud.dateText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !hud.weatherSummary.isEmpty {
                                    Label(hud.weatherSummary, systemImage: hud.weatherSymbol)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(14)
                    }
                    .frame(maxHeight: maxDrawerHeight)
                    .liquidGlassCard(cornerRadius: 24)
                    .padding(.horizontal, 12)
                    .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
                }
            }
        }
    }
}

// MARK: - iPhone Floating Liquid Glass Tab Bar + Detached Manager Glass Orb

struct NativeIPhoneBottomBar: View {
    @ObservedObject var hud: GameHUDState
    @ObservedObject var modStore: ModStore
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var catalog: ModCatalogService
    let isCompactHeight: Bool
    let isChromeDimmed: Bool
    let onRestoreChrome: () -> Void
    let onClickDOMButton: (MirroredDOMButton) -> Void
    let onOpenOverlay: (String) -> Void
    let onOpenManager: () -> Void
    let onSwitchToClassic: () -> Void
    let onHistoryBack: () -> Void
    let onHistoryForward: () -> Void
    let onToggleErrorReporter: () -> Void
    let onQuickSave: () -> Void
    let onQuickLoad: () -> Void

    private let primaryKeys = ["characteristics", "social", "journal", "saves"]

    private var overflowCoreButtons: [MirroredDOMButton] {
        hud.coreButtons.filter { !primaryKeys.contains($0.normalizedKey) }
    }

    var body: some View {
        LiquidGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                // Primary Floating Liquid Glass Tab Pill (iOS 26/27 style)
                HStack(spacing: 2) {
                    quickTabButton(key: "characteristics", fallbackLabel: "Stats", icon: "person.text.rectangle")
                    quickTabButton(key: "social", fallbackLabel: "Social", icon: "person.2.fill")
                    quickTabButton(key: "journal", fallbackLabel: "Journal", icon: "book.closed.fill")
                    quickTabButton(key: "saves", fallbackLabel: "Saves", icon: "square.and.arrow.down.fill")

                    // More menu: remaining DoL overlays + History Undo/Forward + ALL auto-discovered Mod buttons + Classic fallback
                    Menu {
                        if !overflowCoreButtons.isEmpty {
                            Section("Game") {
                                ForEach(overflowCoreButtons) { btn in
                                    Button {
                                        onClickDOMButton(btn)
                                    } label: {
                                        Label(btn.label, systemImage: sfSymbol(forButtonKey: btn.normalizedKey))
                                    }
                                }
                            }
                        }

                        Section("Quick Save & History") {
                            Button(action: onQuickSave) {
                                Label("Quick Save", systemImage: "bolt.circle.fill")
                            }

                            if hud.hasQuickSave {
                                Button(action: onQuickLoad) {
                                    Label("Quick Load (\(hud.quickSaveLabel))", systemImage: "arrow.counterclockwise.circle.fill")
                                }
                            }

                            Button(action: onHistoryBack) {
                                Label("Undo Last Step", systemImage: "arrow.uturn.backward")
                            }
                            .disabled(!hud.canGoBack)

                            if hud.canGoForward {
                                Button(action: onHistoryForward) {
                                    Label("Step Forward", systemImage: "arrow.uturn.forward")
                                }
                            }

                            if hud.errorCount > 0 {
                                Button(action: onToggleErrorReporter) {
                                    Label("View Game Errors (\(hud.errorCount))", systemImage: "exclamationmark.triangle.fill")
                                }
                            }
                        }

                        if !hud.modButtons.isEmpty {
                            Section("Mods") {
                                ForEach(hud.modButtons) { btn in
                                    Button {
                                        onClickDOMButton(btn)
                                    } label: {
                                        Label(btn.label, systemImage: "puzzlepiece.extension.fill")
                                    }
                                }
                            }
                        }

                        Section("Interface") {
                            Button {
                                onSwitchToClassic()
                            } label: {
                                Label("Classic Web Sidebar", systemImage: "sidebar.left")
                            }
                        }
                    } label: {
                        VStack(spacing: 2) {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "ellipsis.circle.fill")
                                    .font(.system(size: 17, weight: .medium))
                                if !hud.modButtons.isEmpty || hud.errorCount > 0 {
                                    Circle()
                                        .fill(hud.errorCount > 0 ? Color.red : Color.accentColor)
                                        .frame(width: 6, height: 6)
                                        .offset(x: 4, y: -2)
                                }
                            }
                            Text("More")
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(.primary)
                        .contentShape(Capsule())
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .liquidGlassCapsule(interactive: true)

                // Detached Trailing Liquid Glass Manager Orb (iOS 26/27 floating action orb)
                Button {
                    onRestoreChrome()
                    onOpenManager()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: modStore.pendingReload ? "arrow.clockwise" : "slider.horizontal.3")
                            .font(.system(size: isCompactHeight ? 16 : 18, weight: .semibold))
                            .frame(width: isCompactHeight ? 42 : 50, height: isCompactHeight ? 42 : 50)
                        if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty || catalog.availableAppUpdate != nil || modStore.pendingReload {
                            Circle()
                                .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                .frame(width: 8, height: 8)
                                .offset(x: isCompactHeight ? -7 : -9, y: isCompactHeight ? 7 : 9)
                        }
                    }
                    .foregroundStyle(modStore.pendingReload ? Color.accentColor : .primary)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .liquidGlassCircle(interactive: true, tint: modStore.pendingReload ? .accentColor : nil)
                .accessibilityLabel("Open DoL Manager")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, isCompactHeight ? 2 : 6)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .opacity((isChromeDimmed && !hud.hasActiveOverlay) ? 0.30 : 1.0)
            .scaleEffect((isChromeDimmed && !hud.hasActiveOverlay) ? 0.96 : 1.0, anchor: .bottom)
            .animation(.easeInOut(duration: 0.24), value: isChromeDimmed)
        }
    }

    @ViewBuilder
    private func quickTabButton(key: String, fallbackLabel: String, icon: String) -> some View {
        let matched = hud.button(matchingKey: key)
        let active = matched?.isActive == true
        Button {
            onRestoreChrome()
            if let matched {
                onClickDOMButton(matched)
            } else {
                onOpenOverlay(key)
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: active ? .semibold : .medium))
                Text(fallbackLabel)
                    .font(.system(size: 10, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(active ? Color.accentColor.opacity(0.22) : Color.clear, in: Capsule())
            .foregroundStyle(active ? Color.accentColor : .primary)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(matched?.label ?? fallbackLabel)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: - Main Menu (Start Screen) Floating Liquid Glass Action Bar

struct NativeStartScreenBar: View {
    @ObservedObject var hud: GameHUDState
    @ObservedObject var modStore: ModStore
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var catalog: ModCatalogService
    let onOpenOverlay: (String) -> Void
    let onCloseOverlay: () -> Void
    let onQuickLoad: () -> Void
    let onOpenManager: () -> Void

    var body: some View {
        LiquidGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    if hud.hasActiveOverlay {
                        Button(action: onCloseOverlay) {
                            Label("Close Menu", systemImage: "xmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    } else {
                        startBarButton(label: "Saves", icon: "square.and.arrow.down.fill") {
                            onOpenOverlay("saves")
                        }
                        if hud.hasQuickSave {
                            startBarButton(label: "Quick Load", icon: "arrow.counterclockwise.circle.fill", accent: true) {
                                onQuickLoad()
                            }
                        }
                        startBarButton(label: "Options", icon: "gearshape.fill") {
                            onOpenOverlay("options")
                        }
                        startBarButton(label: "Feats", icon: "trophy.fill") {
                            onOpenOverlay("feats")
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .liquidGlassCapsule(interactive: true)

                Button(action: onOpenManager) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: modStore.pendingReload ? "arrow.clockwise" : "slider.horizontal.3")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 50, height: 50)
                        if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty || catalog.availableAppUpdate != nil || modStore.pendingReload {
                            Circle()
                                .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                .frame(width: 8, height: 8)
                                .offset(x: -9, y: 9)
                        }
                    }
                    .foregroundStyle(modStore.pendingReload ? Color.accentColor : .primary)
                }
                .buttonStyle(.plain)
                .liquidGlassCircle(interactive: true, tint: modStore.pendingReload ? .accentColor : nil)
                .accessibilityLabel("Open DoL Manager")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private func startBarButton(label: String, icon: String, accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(accent ? Color.accentColor : .primary)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Floating Picture-in-Picture (PiP) Character Card (iPhone)

struct FloatingCharacterPiPView: View {
    @ObservedObject var hud: GameHUDState
    let containerSize: CGSize
    let scenicBackdropEnabled: Bool
    let showChangeAlerts: Bool
    let onInspectPortrait: () -> Void

    // 0: topLeft, 1: topRight, 2: bottomLeft, 3: bottomRight
    @AppStorage("dol.pip.corner") private var cornerIndex: Int = 3
    @State private var isTucked: Bool = false
    @State private var dragOffset: CGSize = .zero

    private let cardWidth: CGFloat = 104
    private let cardHeight: CGFloat = 132

    private var restingTopLeft: CGPoint {
        let marginX: CGFloat = 12
        let topY: CGFloat = 68
        let bottomY: CGFloat = max(topY, containerSize.height - 88 - cardHeight)
        let leftX: CGFloat = marginX
        let rightX: CGFloat = max(leftX, containerSize.width - marginX - cardWidth)

        switch cornerIndex {
        case 0: return CGPoint(x: leftX, y: topY)
        case 1: return CGPoint(x: rightX, y: topY)
        case 2: return CGPoint(x: leftX, y: bottomY)
        default: return CGPoint(x: rightX, y: bottomY)
        }
    }

    private var isLeftSide: Bool {
        cornerIndex == 0 || cornerIndex == 2
    }

    var body: some View {
        let base = restingTopLeft
        if isTucked {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    isTucked = false
                }
            } label: {
                Image(systemName: isLeftSide ? "chevron.right" : "chevron.left")
                    .font(.caption.bold())
                    .frame(width: 26, height: 48)
                    .liquidGlassCard(cornerRadius: 12, interactive: true)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .offset(
                x: isLeftSide ? 4 : max(4, containerSize.width - 30),
                y: base.y + (cardHeight - 48) / 2
            )
            .accessibilityLabel("Show floating character preview")
        } else {
            let maxX = max(0, containerSize.width - cardWidth)
            let maxY = max(64, containerSize.height - 84 - cardHeight)
            let clampedX = min(max(0, base.x + dragOffset.width), maxX)
            let clampedY = min(max(64, base.y + dragOffset.height), maxY)
            VStack(spacing: 4) {
                Button(action: onInspectPortrait) {
                    HStack(spacing: 0) {
                        if let sky = hud.weatherImage {
                            Image(uiImage: sky)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 22, height: cardHeight)
                                .clipped()
                        }
                        ZStack(alignment: .topTrailing) {
                            if scenicBackdropEnabled, let bgImg = hud.bannerImage ?? hud.weatherImage {
                                Image(uiImage: bgImg)
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 8)
                                    .opacity(0.45)
                                    .overlay(Color.black.opacity(0.32))
                                    .clipped()
                            } else {
                                Color.black.opacity(0.36)
                            }
                            if let img = hud.portraitImage {
                                Image(uiImage: img)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .padding(2)
                                    .animation(.easeInOut(duration: 0.2), value: hud.portraitRevision)
                            } else {
                                Image(systemName: "person.crop.square")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            if hud.inCombat {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 8, height: 8)
                                    .padding(6)
                            }
                        }
                        .frame(width: hud.weatherImage != nil ? cardWidth - 22 : cardWidth, height: cardHeight)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .liquidGlassCard(cornerRadius: 16, interactive: true, tint: hud.inCombat ? .red : nil)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Live floating character portrait")
                .accessibilityHint("Tap to inspect full lookbook, or drag to another corner or off-screen to tuck away")

                if showChangeAlerts, let first = hud.activeChangeBadges.first {
                    Text(first)
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .liquidGlassCapsule(tint: .accentColor)
                        .transition(.opacity)
                }
            }
            .frame(width: cardWidth)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        dragOffset = value.translation
                    }
                    .onEnded { value in
                        let endCenterX = base.x + cardWidth / 2 + value.translation.width
                        let endCenterY = base.y + cardHeight / 2 + value.translation.height
                        let flickOutLeft = value.predictedEndTranslation.width < -120 && isLeftSide
                        let flickOutRight = value.predictedEndTranslation.width > 120 && !isLeftSide
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            dragOffset = .zero
                            if flickOutLeft || flickOutRight {
                                isTucked = true
                            } else {
                                let isTop = endCenterY < containerSize.height * 0.5
                                let isLeft = endCenterX < containerSize.width * 0.5
                                if isTop && isLeft { cornerIndex = 0 }
                                else if isTop && !isLeft { cornerIndex = 1 }
                                else if !isTop && isLeft { cornerIndex = 2 }
                                else { cornerIndex = 3 }
                            }
                        }
                    }
            )
            .offset(x: clampedX, y: clampedY)
        }
    }
}

// MARK: - Full-Screen Interactive Character Lookbook & Snapshot Sheet

struct CharacterPortraitSheet: View {
    @ObservedObject var hud: GameHUDState
    let scenicBackdropEnabled: Bool
    let onShareSnapshot: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 0) {
                        if let sky = hud.weatherImage {
                            Image(uiImage: sky)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 82, height: 320)
                                .clipped()
                        }
                        ZStack {
                            if scenicBackdropEnabled, let bgImg = hud.bannerImage ?? hud.weatherImage {
                                Image(uiImage: bgImg)
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 14)
                                    .opacity(0.55)
                                    .overlay(Color.black.opacity(0.36))
                                    .clipped()
                            } else {
                                Color.black.opacity(0.45)
                            }
                            if let img = hud.portraitImage {
                                Image(uiImage: img)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .scaleEffect(scale)
                                    .gesture(
                                        MagnificationGesture()
                                            .onChanged { val in
                                                scale = min(max(1.0, lastScale * val), 3.0)
                                            }
                                            .onEnded { _ in
                                                lastScale = scale
                                            }
                                    )
                                    .onTapGesture(count: 2) {
                                        withAnimation(.spring(response: 0.25)) {
                                            scale = scale > 1.2 ? 1.0 : 2.0
                                            lastScale = scale
                                        }
                                    }
                                    .padding(8)
                            } else {
                                Image(systemName: "person.crop.square")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 320, maxHeight: 320)
                        .clipped()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    )

                    Text("Pinch or double-tap the portrait to zoom")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)

                    EnvironmentAndInventoryPills(hud: hud)

                    if !hud.characterTraits.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(hud.characterTraits, id: \.self) { trait in
                                    Label(trait, systemImage: "sparkles")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                            }
                        }
                    }

                    if !hud.weatherSummary.isEmpty || !hud.dateText.isEmpty {
                        HStack {
                            if !hud.dateText.isEmpty {
                                Text(hud.dateText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !hud.weatherSummary.isEmpty {
                                Label(hud.weatherSummary, systemImage: hud.weatherSymbol)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !hud.wornItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Clothing & Condition")
                                .font(.headline)

                            VStack(spacing: 10) {
                                ForEach(hud.wornItems) { item in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(item.label)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 68, alignment: .leading)
                                            Text(item.name.capitalized)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                            Spacer()
                                            if item.wetness >= 0.35 {
                                                Label("\(Int(round(item.wetness * 100)))%", systemImage: "drop.fill")
                                                    .font(.caption2)
                                                    .foregroundStyle(.cyan)
                                            }
                                            Text(item.stateLabel)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(item.integrityColor)
                                        }
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.primary.opacity(0.10))
                                                Capsule()
                                                    .fill(item.integrityColor.gradient)
                                                    .frame(width: max(4, geo.size.width * item.integrity))
                                            }
                                        }
                                        .frame(height: 5)
                                    }
                                }
                            }
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }

                    if !hud.statusLines.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(hud.statusLines, id: \.self) { line in
                                Text(line)
                                    .font(.subheadline)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if !hud.tipText.isEmpty {
                        Text(hud.tipText)
                            .font(.caption)
                            .foregroundStyle(colorScheme == .light ? Color(red: 0.58, green: 0.36, blue: 0.0) : Color.yellow)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background((colorScheme == .light ? Color.orange : Color.yellow).opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(hud.location.isEmpty ? "Character Lookbook" : hud.location)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hud.portraitImage != nil {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            if let url = exportCrispPortraitSnapshot() {
                                onShareSnapshot(url)
                            }
                        } label: {
                            Label("Save Snapshot", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// Exports a crisp 3x integer-upscaled nearest-neighbor PNG of the character portrait (plus skybox if present).
    private func exportCrispPortraitSnapshot() -> URL? {
        guard let portrait = hud.portraitImage else { return nil }
        let scaleFactor: CGFloat = 3.0
        let skyWidth: CGFloat = hud.weatherImage != nil ? 64 * scaleFactor : 0
        let charSize = CGSize(width: portrait.size.width * scaleFactor, height: portrait.size.height * scaleFactor)
        let totalSize = CGSize(width: skyWidth + charSize.width, height: charSize.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: totalSize, format: format)
        let rendered = renderer.image { ctx in
            ctx.cgContext.interpolationQuality = .none
            UIColor(red: 0.086, green: 0.090, blue: 0.114, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))
            if let sky = hud.weatherImage {
                sky.draw(in: CGRect(x: 0, y: 0, width: skyWidth, height: totalSize.height))
            }
            portrait.draw(in: CGRect(x: skyWidth, y: 0, width: charSize.width, height: charSize.height))
        }

        guard let pngData = rendered.pngData() else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "DoL-Character-\(formatter.string(from: Date())).png"
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try pngData.write(to: outURL, options: .atomic)
            return outURL
        } catch {
            return nil
        }
    }
}
