import SwiftUI

struct ModBrowserView: View {
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var modStore: ModStore
    let onReload: () -> Void

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @State private var searchText = ""
    @State private var selectedCategory = "All"
    @State private var englishOnly = true
    @State private var installedOnly = false
    @State private var showingURLSheet = false
    @State private var alertMessage: String?

    private var installedCatalogCount: Int {
        catalog.items.filter { modStore.installedMod(forCatalogId: $0.id, githubRepo: $0.githubRepo) != nil }.count
    }

    private var categories: [String] {
        var seen = Set<String>()
        var result = ["All"]
        for item in catalog.items where !seen.contains(item.category) {
            seen.insert(item.category)
            result.append(item.category)
        }
        return result
    }

    private var filteredItems: [CatalogModItem] {
        catalog.items.filter { item in
            if modStore.isLyraBuild && item.recommendedFor == "modloader-only" {
                return false
            }
            if englishOnly && !item.supportsEnglish {
                return false
            }
            if installedOnly && modStore.installedMod(forCatalogId: item.id, githubRepo: item.githubRepo) == nil {
                return false
            }
            if selectedCategory != "All" && item.category != selectedCategory {
                return false
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return item.name.lowercased().contains(q)
                || item.author.lowercased().contains(q)
                || item.summary.lowercased().contains(q)
                || item.category.lowercased().contains(q)
        }
    }

    private var columns: [GridItem] {
        if hSizeClass == .regular {
            return [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 12)]
        }
        return [GridItem(.flexible(), spacing: 12)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if modStore.pendingReload {
                    Button {
                        onReload()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise.circle.fill")
                            Text("Reload Game to Activate Installed Mods")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Search + Install from URL / GitHub
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search mods...", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                    Button {
                        showingURLSheet = true
                    } label: {
                        Label("URL / GitHub", systemImage: "link.badge.plus")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                // Category chips + English + Installed filter
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Toggle(englishOnly ? "EN (\(catalog.items.filter(\.supportsEnglish).count))" : "All (\(catalog.items.count))", isOn: $englishOnly)
                            .toggleStyle(.button)
                            .controlSize(.mini)

                        if installedCatalogCount > 0 {
                            Toggle("Installed (\(installedCatalogCount))", isOn: $installedOnly)
                                .toggleStyle(.button)
                                .controlSize(.mini)
                        }

                        ForEach(categories, id: \.self) { cat in
                            Button(cat) {
                                selectedCategory = cat
                            }
                            .font(.caption.weight(selectedCategory == cat ? .semibold : .regular))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                selectedCategory == cat
                                    ? Color.accentColor
                                    : Color(.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(selectedCategory == cat ? .white : .primary)
                        }
                    }
                }

                if let err = catalog.catalogError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if filteredItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "puzzlepiece.extension")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No matching mods found.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if !searchText.isEmpty || selectedCategory != "All" || installedOnly || englishOnly {
                            Button("Reset Filters") {
                                searchText = ""
                                selectedCategory = "All"
                                installedOnly = false
                                englishOnly = false
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    Text("Showing \(filteredItems.count) mod\(filteredItems.count == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 2)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filteredItems) { item in
                            modCard(item)
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await catalog.fetchCatalog()
        }
        .task {
            await catalog.fetchCatalogIfNeeded()
        }
        .sheet(isPresented: $showingURLSheet) {
            InstallFromURLSheet(catalog: catalog, modStore: modStore)
        }
        .alert("Mod Browser", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    @ViewBuilder
    private func modCard(_ item: CatalogModItem) -> some View {
        let installed = modStore.installedMod(forCatalogId: item.id, githubRepo: item.githubRepo)
        let pendingUpdate = installed.flatMap { mod in
            catalog.availableUpdates.first { $0.filename == mod.filename }
        }
        let isInstalling = catalog.installingIds.contains(item.id)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                NavigationLink {
                    ModDetailView(item: item, catalog: catalog, modStore: modStore, onReload: onReload)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text(item.author)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("•")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.category)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                            ForEach(item.languages, id: \.self) { lang in
                                Text(lang.uppercased())
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isInstalling {
                    ProgressView()
                } else if let installed {
                    Menu {
                        Button("Reinstall / Update Latest") {
                            Task {
                                let res = await catalog.installCatalogMod(item, into: modStore)
                                if case .failure(let err) = res {
                                    alertMessage = err.localizedDescription
                                }
                            }
                        }
                        Button(installed.enabled ? "Disable" : "Enable") {
                            modStore.toggleMod(installed.filename, enabled: !installed.enabled)
                        }
                        Button("Remove", role: .destructive) {
                            modStore.deleteMod(filename: installed.filename)
                        }
                    } label: {
                        Label(installed.enabled ? "Installed" : "Disabled", systemImage: installed.enabled ? "checkmark.circle.fill" : "pause.circle")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button("Install") {
                        Task {
                            let res = await catalog.installCatalogMod(item, into: modStore)
                            if case .failure(let err) = res {
                                alertMessage = err.localizedDescription
                            }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            NavigationLink {
                ModDetailView(item: item, catalog: catalog, modStore: modStore, onReload: onReload)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let installed {
                        HStack(spacing: 6) {
                            if let upd = pendingUpdate {
                                Text("Update \(upd.latestTag)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.orange, in: Capsule())
                            }
                            if let ver = installed.bootMetadata?.version, !ver.isEmpty {
                                Text("v\(ver)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else if let tag = installed.installedTag {
                                Text(tag)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(installed.filename)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 4) {
                        Text("Details, README & screenshots")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.tint)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tint)
                        Spacer()
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct InstallFromURLSheet: View {
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var modStore: ModStore
    @Environment(\.dismiss) private var dismiss

    @State private var inputText = ""
    @State private var isBusy = false
    @State private var statusText: String?
    @State private var resolvedRepo: String?
    @State private var resolvedRelease: GitHubReleaseInfo?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("owner/repo or https://.../mod.zip", text: $inputText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("GitHub Repository or Direct .mod.zip URL")
                } footer: {
                    Text("Examples: DGCK81LNN/dol-enemy-stats-display-mod, https://github.com/owner/repo, or a direct link to any .mod.zip archive.")
                }

                Section {
                    Button {
                        Task { await resolveOrInstall() }
                    } label: {
                        HStack {
                            if isBusy { ProgressView().padding(.trailing, 4) }
                            Text(ModCatalogService.looksLikeGitHubRepo(inputText) ? "Fetch Latest GitHub Release" : "Download & Install Mod")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isBusy || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let release = resolvedRelease, let repo = resolvedRepo {
                    let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
                    Section("Assets in \(repo) @ \(release.tag_name)") {
                        if zips.isEmpty {
                            Text("No .zip assets found in this release.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(zips) { asset in
                                Button {
                                    Task {
                                        isBusy = true
                                        let res = await catalog.installDirectURL(
                                            asset.browser_download_url,
                                            filenameOverride: asset.name,
                                            githubRepo: repo,
                                            releaseTag: release.tag_name,
                                            into: modStore
                                        )
                                        isBusy = false
                                        switch res {
                                        case .success:
                                            dismiss()
                                        case .failure(let err):
                                            statusText = err.localizedDescription
                                        }
                                    }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(asset.name)
                                                .font(.subheadline)
                                                .foregroundStyle(.primary)
                                            Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.down.circle.fill")
                                            .foregroundStyle(.tint)
                                    }
                                }
                                .disabled(isBusy)
                            }
                        }
                    }
                }

                if let statusText {
                    Section {
                        Text(statusText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Install from URL / GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func resolveOrInstall() async {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isBusy = true
        statusText = nil
        resolvedRelease = nil
        resolvedRepo = nil
        defer { isBusy = false }

        if ModCatalogService.looksLikeGitHubRepo(trimmed) {
            let repo = ModCatalogService.normalizeGitHubRepo(trimmed)
            do {
                let release = try await catalog.fetchLatestRelease(repo: repo)
                let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
                if zips.count == 1 {
                    let asset = zips[0]
                    let res = await catalog.installDirectURL(
                        asset.browser_download_url,
                        filenameOverride: asset.name,
                        githubRepo: repo,
                        releaseTag: release.tag_name,
                        into: modStore
                    )
                    switch res {
                    case .success:
                        dismiss()
                    case .failure(let err):
                        statusText = err.localizedDescription
                    }
                } else {
                    resolvedRepo = repo
                    resolvedRelease = release
                }
            } catch {
                statusText = error.localizedDescription
            }
        } else {
            let res = await catalog.installDirectURL(trimmed, into: modStore)
            switch res {
            case .success:
                dismiss()
            case .failure(let err):
                statusText = err.localizedDescription
            }
        }
    }
}
