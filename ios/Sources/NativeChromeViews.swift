import SwiftUI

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
    }
}

// MARK: - iPad Native Split Sidebar (Layer 2)

struct NativeIPadSidebarView: View {
    @ObservedObject var hud: GameHUDState
    @ObservedObject var modStore: ModStore
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var catalog: ModCatalogService
    let onClickDOMButton: (MirroredDOMButton) -> Void
    let onCloseOverlay: () -> Void
    let onOpenManager: () -> Void
    let onCollapseSidebar: () -> Void
    let onSwitchToClassic: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(hud.location.isEmpty ? "Degrees of Lewdity" : hud.location)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Button(action: onCollapseSidebar) {
                    Image(systemName: "sidebar.left")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Collapse Sidebar")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(spacing: 12) {
                    // Character Portrait + Weather Skybox + Time / Weather / Money card
                    VStack(spacing: 10) {
                        HStack(alignment: .center, spacing: 0) {
                            if let sky = hud.weatherImage {
                                Image(uiImage: sky)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 52, height: 152)
                                    .clipped()
                            }
                            ZStack {
                                Color.black.opacity(0.28)
                                if let img = hud.portraitImage {
                                    Image(uiImage: img)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .padding(4)
                                } else {
                                    Image(systemName: "person.crop.square")
                                        .font(.title2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 152, maxHeight: 152)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )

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
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if hud.hasActiveOverlay {
                        Button(action: onCloseOverlay) {
                            Label("Close Open Overlay", systemImage: "xmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    // Live Stat Meters
                    if !hud.stats.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(hud.stats) { stat in
                                StatGaugeRow(stat: stat)
                            }
                        }
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // Core Game Overlays Grid
                    if !hud.coreButtons.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("GAME")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 2)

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
                                        .padding(.vertical, 8)
                                        .background(
                                            btn.isActive ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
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
                                .padding(.horizontal, 2)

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
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(12)
            }

            Divider()

            // Footer controls
            HStack(spacing: 8) {
                Button(action: onOpenManager) {
                    HStack(spacing: 6) {
                        Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                        Text("DoL Manager")
                            .font(.caption.weight(.semibold))
                        if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty {
                            Circle()
                                .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Menu {
                    Button("Switch to Classic Web Sidebar", action: onSwitchToClassic)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .padding(4)
                }
            }
            .padding(10)
        }
        .frame(width: 276)
        .background(.ultraThinMaterial)
    }
}

// MARK: - iPhone Native Top Status Bar + Expandable Stats Card

struct NativeIPhoneTopBar: View {
    @ObservedObject var hud: GameHUDState
    @Binding var isExpanded: Bool
    let onCloseOverlay: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hud.weatherSymbol)
                            .font(.caption)
                            .foregroundStyle(.tint)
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
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                // Mini severity dots for Stress / Pain / Fatigue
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

                if hud.hasActiveOverlay {
                    Button(action: onCloseOverlay) {
                        Text("Close")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .layoutPriority(2)
                } else {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up.circle.fill" : "chevron.down.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)

            if isExpanded {
                VStack(spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        HStack(spacing: 0) {
                            if let sky = hud.weatherImage {
                                Image(uiImage: sky)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 36, height: 132)
                                    .clipped()
                            }
                            ZStack {
                                Color.black.opacity(0.28)
                                if let img = hud.portraitImage {
                                    Image(uiImage: img)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .padding(2)
                                } else {
                                    Image(systemName: "person.crop.square")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 108, height: 132)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )

                        VStack(spacing: 7) {
                            ForEach(hud.stats) { stat in
                                StatGaugeRow(stat: stat)
                            }
                        }
                    }
                    HStack {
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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.thinMaterial)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            Divider()
        }
    }
}

// MARK: - iPhone Native Bottom Action Bar

struct NativeIPhoneBottomBar: View {
    @ObservedObject var hud: GameHUDState
    @ObservedObject var modStore: ModStore
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var catalog: ModCatalogService
    let onClickDOMButton: (MirroredDOMButton) -> Void
    let onOpenManager: () -> Void
    let onSwitchToClassic: () -> Void

    private let primaryKeys = ["characteristics", "social", "journal", "saves"]

    private var overflowCoreButtons: [MirroredDOMButton] {
        hud.coreButtons.filter { !primaryKeys.contains($0.normalizedKey) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                quickTabButton(key: "characteristics", fallbackLabel: "Stats", icon: "person.text.rectangle")
                quickTabButton(key: "social", fallbackLabel: "Social", icon: "person.2.fill")
                quickTabButton(key: "journal", fallbackLabel: "Journal", icon: "book.closed.fill")
                quickTabButton(key: "saves", fallbackLabel: "Saves", icon: "square.and.arrow.down.fill")

                // More menu: remaining DoL overlays + ALL auto-discovered Mod buttons + Classic fallback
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
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "ellipsis.circle.fill")
                                .font(.system(size: 18))
                            if !hud.modButtons.isEmpty {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 4, y: -2)
                            }
                        }
                        Text("More")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(.primary)
                }

                // DoL iOS Manager (Mods, Browser, iCloud Sync, Display)
                Button(action: onOpenManager) {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: modStore.pendingReload ? "arrow.clockwise.circle.fill" : "slider.horizontal.3")
                                .font(.system(size: 18))
                            if cloudSync.pendingRemoteUpdate != nil || !catalog.availableUpdates.isEmpty || modStore.pendingReload {
                                Circle()
                                    .fill(cloudSync.pendingRemoteUpdate != nil ? Color.cyan : Color.orange)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 4, y: -2)
                            }
                        }
                        Text("Manager")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(modStore.pendingReload ? Color.accentColor : .primary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 4)
            .background(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private func quickTabButton(key: String, fallbackLabel: String, icon: String) -> some View {
        let matched = hud.button(matchingKey: key)
        Button {
            if let matched {
                onClickDOMButton(matched)
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                Text(fallbackLabel)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(matched?.isActive == true ? Color.accentColor : (matched != nil ? .primary : .secondary.opacity(0.45)))
        }
        .buttonStyle(.plain)
        .disabled(matched == nil)
    }
}
