import SwiftUI

private struct LightboxItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ModDetailView: View {
    let item: CatalogModItem
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var modStore: ModStore
    let onReload: () -> Void

    @State private var details: ModRichDetails?
    @State private var isLoading = true
    @State private var showFullReadme = false
    @State private var zoomedScreenshot: LightboxItem?
    @State private var installingAssetName: String?
    @State private var alertMessage: String?

    private var installed: ModEntry? {
        modStore.installedMod(forCatalogId: item.id, githubRepo: item.githubRepo)
    }

    private var isInstalling: Bool {
        catalog.installingIds.contains(item.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                if modStore.pendingReload {
                    Button {
                        onReload()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise.circle.fill")
                            Text("Reload Game to Activate Mod Changes")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let installed {
                    installedInfoCard(installed)
                }

                if isLoading && details == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading GitHub details, README & screenshots...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
                }

                if let details, !details.screenshotURLs.isEmpty {
                    screenshotsSection(details.screenshotURLs)
                }

                aboutSection

                if let release = details?.release {
                    releaseSection(release, matchedAssetName: details?.matchedAssetName)
                }

                linksSection
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await loadDetails(force: true)
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await loadDetails(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
        }
        .task {
            await loadDetails(force: false)
        }
        .sheet(item: $zoomedScreenshot) { item in
            ScreenshotLightboxView(url: item.url)
        }
        .alert("Mod Details", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: - Header Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.opacity(0.18))
                    Image(systemName: iconForCategory(item.category))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.tint)
                }
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("by \(item.author)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        Text(item.category)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())

                        ForEach(item.languages, id: \.self) { lang in
                            Text(lang.uppercased())
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            // Live GitHub metadata ribbon
            if let details {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        if let stars = details.repoInfo?.stargazers_count {
                            Label("\(stars)", systemImage: "star.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.yellow)
                        }
                        if let tag = details.release?.tag_name {
                            Label(tag, systemImage: "tag.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let matched = details.release?.assets.first(where: { $0.name == details.matchedAssetName }) {
                            Label(ByteCountFormatter.string(fromByteCount: matched.size, countStyle: .file), systemImage: "archivebox")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let license = details.repoInfo?.license?.spdx_id, license != "NOASSERTION" {
                            Text(license)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // Primary Install / Installed Action Bar
            HStack(spacing: 10) {
                if isInstalling {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Downloading & validating boot.json...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                } else if let installed {
                    Button {
                        Task {
                            let res = await catalog.installCatalogMod(item, into: modStore)
                            if case .failure(let err) = res { alertMessage = err.localizedDescription }
                        }
                    } label: {
                        Label("Update / Reinstall", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        modStore.toggleMod(installed.filename, enabled: !installed.enabled)
                    } label: {
                        Text(installed.enabled ? "Disable" : "Enable")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        modStore.deleteMod(filename: installed.filename)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task {
                            let res = await catalog.installCatalogMod(item, into: modStore)
                            if case .failure(let err) = res { alertMessage = err.localizedDescription }
                        }
                    } label: {
                        Label("Install Mod", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Installed Local Metadata Card

    private func installedInfoCard(_ mod: ModEntry) -> some View {
        let issues = modStore.warnings(for: mod)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(mod.enabled ? "Installed & Enabled" : "Installed (Disabled)", systemImage: mod.enabled ? "checkmark.seal.fill" : "pause.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(mod.enabled ? .green : .secondary)
                Spacer()
                if let ver = mod.bootMetadata?.version, !ver.isEmpty {
                    Text("boot.json v\(ver)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            Text(mod.filename)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            if let meta = mod.bootMetadata {
                if meta.imageCount > 0 {
                    Text("Contains \(meta.imageCount) image asset(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !meta.dependencies.isEmpty {
                    Text("Dependencies: " + meta.dependencies.map { $0.modName }.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if meta.imageCount >= 20 && !modStore.isLyraBuild {
                    Button {
                        Task {
                            let res = await modStore.extractModToDiskOverlay(mod, disableModAfter: true)
                            if case .failure(let err) = res { alertMessage = err.localizedDescription }
                        }
                    } label: {
                        Label("Extract \(meta.imageCount) Images to Disk Overlay (Low RAM)", systemImage: "externaldrive.badge.plus")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(modStore.isExtractingOverlay)
                }
            }

            ForEach(issues, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            let missingDeps = modStore.missingDependencies(for: mod)
            ForEach(missingDeps, id: \.modName) { dep in
                if let depItem = catalog.findCatalogMatch(forDependencyName: dep.modName) {
                    Button {
                        Task {
                            let res = await catalog.installCatalogMod(depItem, into: modStore)
                            switch res {
                            case .success(let installedDep):
                                modStore.promoteModToTop(installedDep.filename)
                            case .failure(let err):
                                alertMessage = err.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if catalog.installingIds.contains(depItem.id) {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                            }
                            Text("Install Missing Dependency: \(depItem.name)")
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(catalog.installingIds.contains(depItem.id))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Screenshots Carousel

    private func screenshotsSection(_ urls: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Screenshots")
                    .font(.headline)
                Spacer()
                Text("Tap to zoom")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(urls, id: \.absoluteString) { url in
                        Button {
                            zoomedScreenshot = LightboxItem(url: url)
                        } label: {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .empty:
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color(.secondarySystemGroupedBackground))
                                        ProgressView()
                                    }
                                    .frame(width: 240, height: 165)
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 240, height: 165)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                        )
                                case .failure:
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color(.secondarySystemGroupedBackground))
                                        Image(systemName: "photo")
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(width: 140, height: 165)
                                @unknown default:
                                    EmptyView()
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - About & README Section

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Text(item.summary)
                    .font(.subheadline)

                if let repoDesc = details?.repoInfo?.description,
                   !repoDesc.isEmpty,
                   repoDesc.lowercased() != item.summary.lowercased() {
                    Text(repoDesc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let cleaned = details?.cleanedReadme, !cleaned.isEmpty {
                    Divider()
                    let previewLimit = 700
                    let isLong = cleaned.count > previewLimit
                    let displayedText = (showFullReadme || !isLong) ? cleaned : (String(cleaned.prefix(previewLimit)) + "…")

                    Text(displayedText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    if isLong {
                        Button(showFullReadme ? "Show Less" : "Read Full README") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showFullReadme.toggle()
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                } else if !isLoading, item.githubRepo != nil, details?.repoInfo == nil, details?.release == nil {
                    Divider()
                    Text("Live GitHub README and release details are unavailable right now. Pull to refresh or open on GitHub below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Latest Release Notes & Alternate Assets

    private func releaseSection(_ release: GitHubReleaseInfo, matchedAssetName: String?) -> some View {
        let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Latest Release")
                    .font(.headline)
                Spacer()
                Text(release.tag_name)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                if let body = release.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
                    Text(String(body.prefix(1200)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                if !zips.isEmpty {
                    Divider()
                    Text("Downloadable Packages (\(zips.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(zips) { asset in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(asset.name)
                                        .font(.caption.monospaced())
                                        .lineLimit(2)
                                    if asset.name == matchedAssetName {
                                        Text("Default")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                                    }
                                }
                                Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if installingAssetName == asset.name {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button("Install") {
                                    Task {
                                        installingAssetName = asset.name
                                        defer { installingAssetName = nil }
                                        let res = await catalog.installDirectURL(
                                            asset.browser_download_url,
                                            filenameOverride: asset.name,
                                            catalogId: item.id,
                                            githubRepo: item.githubRepo,
                                            releaseTag: release.tag_name,
                                            into: modStore
                                        )
                                        if case .failure(let err) = res { alertMessage = err.localizedDescription }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(isInstalling || installingAssetName != nil)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Links

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let home = item.homepageURL, let url = URL(string: home) {
                Link(destination: url) {
                    HStack {
                        Label("Open on GitHub", systemImage: "safari")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private func loadDetails(force: Bool) async {
        isLoading = true
        if !force, let cached = catalog.cachedDetails(for: item) {
            details = cached
            isLoading = false
            return
        }
        details = await catalog.fetchModDetails(for: item, forceRefresh: force)
        isLoading = false
    }

    private func iconForCategory(_ category: String) -> String {
        switch category.lowercased() {
        case "qol": return "sparkles"
        case "cheats": return "wand.and.stars"
        case "combat": return "flame.fill"
        case "visuals": return "paintbrush.fill"
        case "frameworks": return "shippingbox.fill"
        case "compatibility": return "wrench.and.screwdriver.fill"
        case "npcs & story": return "person.2.fill"
        default: return "puzzlepiece.extension.fill"
        }
    }
}

// MARK: - Pinch-to-Zoom Full-Screen Screenshot Lightbox

private struct ScreenshotLightboxView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .empty:
                        ProgressView().tint(.white)
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(scale)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { val in
                                        scale = min(max(1.0, lastScale * val), 4.0)
                                    }
                                    .onEnded { _ in
                                        lastScale = scale
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.spring(response: 0.25)) {
                                    scale = scale > 1.2 ? 1.0 : 2.2
                                    lastScale = scale
                                }
                            }
                    case .failure:
                        VStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(.white)
                            Text("Could not load screenshot")
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    @unknown default:
                        EmptyView()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
    }
}
