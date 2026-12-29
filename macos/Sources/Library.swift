import SwiftUI
import UniformTypeIdentifiers

struct ModWindow: View {
    let game: GameSession
    @ObservedObject var store: ModStore
    @ObservedObject var catalog: ModCatalogService
    @SceneStorage("mods.tab") private var tab = "Installed"
    @State private var category = "All Categories"
    @State private var query = ""
    @State private var profile = ""
    @State private var targeted = false
    @State private var error: String?
    @State private var deleting: ModEntry?

    var body: some View {
        NavigationSplitView {
            List(selection: $tab) {
                Section("Library") {
                    Label("Installed", systemImage: "puzzlepiece.extension").tag("Installed").badge(store.mods.count)
                    Label("Profiles", systemImage: "square.stack").tag("Profiles").badge(store.profiles.count)
                }
                Section("Catalog") {
                    Label("Browse", systemImage: "square.grid.2x2").tag("Browse")
                    Label("Updates", systemImage: "arrow.down.circle").tag("Updates").badge(catalog.availableUpdates.count)
                }
            }.listStyle(.sidebar).navigationSplitViewColumnWidth(min: 165, ideal: 185, max: 250)
        } detail: {
            VStack(spacing: 0) {
                switch tab {
                case "Browse": browse
                case "Profiles": profiles
                case "Updates": updates
                default: installed
                }
                let message = error ?? (tab == "Browse" ? catalog.catalogError : nil)
                if message != nil || store.pendingReload || store.statusBanner != nil {
                    HStack {
                        if let message {
                            Label(message, systemImage: "exclamationmark.triangle").textSelection(.enabled)
                        } else {
                            Text(store.statusBanner ?? "Mods changed").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.pendingReload {
                            Button("Reload Game") { game.requestReload() }.buttonStyle(.borderedProminent)
                        }
                    }.font(.callout).padding(.horizontal, 16).padding(.vertical, 9).background(.bar)
                }
            }
            .navigationTitle(tab)
            .toolbar {
                if tab == "Browse" {
                    Picker("Category", selection: $category) {
                        Text("All Categories").tag("All Categories")
                        Divider()
                        ForEach(Set(catalog.items.map(\.category)).sorted(), id: \.self) { Text($0) }
                    }.pickerStyle(.menu).fixedSize()
                }
                Button("Import", systemImage: "plus", action: chooseFiles)
                    .help("Import Mods or Profiles (⌘I)").keyboardShortcut("i")
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.open(store.modsDirectoryURL)
                }.help("Show Mods in Finder")
            }
        }
        .frame(minWidth: 680, minHeight: 420)
        .overlay { if targeted { RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 4) } }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.isFileURL && ["zip", "json"].contains($0.pathExtension.lowercased()) }
            guard !files.isEmpty else { return false }
            add(files)
            return true
        } isTargeted: { targeted = $0 }
        .alert("Remove this mod?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { mod in
            Button("Remove", role: .destructive) { store.deleteMod(filename: mod.filename) }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.displayName) }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip, .json]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ urls: [URL]) {
        error = nil
        for url in urls {
            do {
                if url.pathExtension.lowercased() == "json" { _ = try store.importProfile(from: url).get() }
                else { _ = try store.importMod(from: url).get() }
            } catch { self.error = error.localizedDescription }
        }
        tab = urls.last?.pathExtension.lowercased() == "json" ? "Profiles" : "Installed"
    }

    private var installed: some View {
        List {
            ForEach(store.mods) { mod in
                HStack {
                    Text(String((store.mods.firstIndex(where: { $0.id == mod.id }) ?? 0) + 1))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(minWidth: 20, alignment: .trailing).help("Load Order")
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.title2).foregroundStyle(mod.enabled ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mod.displayName).font(.headline).lineLimit(2).help(mod.filename)
                        if let tag = mod.installedTag { Text(tag).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Toggle(mod.displayName, isOn: Binding(get: { mod.enabled }, set: { store.toggleMod(mod.filename, enabled: $0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    Menu {
                        Button("Load First") { store.promoteModToTop(mod.filename) }
                            .disabled(store.mods.first?.id == mod.id)
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([store.modsDirectoryURL.appendingPathComponent(mod.filename)])
                        }
                        Button("Extract Graphics") {
                            Task {
                                if case .failure(let err) = await store.extractModToDiskOverlay(mod) { error = err.localizedDescription }
                            }
                        }
                        Button("Remove…", role: .destructive) { deleting = mod }
                    } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("Actions for " + mod.displayName)
                }.padding(.vertical, 5)
                ForEach(store.warnings(for: mod), id: \.self) { Text($0).foregroundStyle(.orange) }
            }.onMove(perform: store.moveMods)
        }.overlay {
            if store.mods.isEmpty {
                ContentUnavailableView {
                    Label("Add Mods", systemImage: "puzzlepiece.extension.fill")
                } description: {
                    Text("Explore the catalog or drop a mod ZIP into this window.")
                } actions: {
                    HStack {
                        Button("Import…", action: chooseFiles)
                        Button("Browse") { tab = "Browse" }.buttonStyle(.borderedProminent)
                    }.controlSize(.large).fixedSize()
                }
            }
        }
    }

    private var browse: some View {
        let matches = catalog.items.filter { item in
            (category == "All Categories" || category == item.category) &&
                (query.isEmpty || [item.name, item.author, item.summary].contains { $0.localizedCaseInsensitiveContains(query) })
        }
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 285), spacing: 28, alignment: .top)], spacing: 0) {
                ForEach(matches) { item in
                    catalogEntry(item)
                }
            }.padding(.horizontal, 24)
        }
        .overlay {
            if matches.isEmpty {
                if catalog.isLoadingCatalog { ProgressView("Loading Catalog") }
                else { ContentUnavailableView.search(text: query.isEmpty ? category : query) }
            }
        }
        .searchable(text: $query, prompt: "Search mods and authors").task { await catalog.fetchCatalogIfNeeded() }
    }

    private func catalogEntry(_ item: CatalogModItem) -> some View {
        let categories: [String: (String, Color)] = [
            "Visuals": ("paintpalette", .pink), "Combat": ("shield", .orange),
            "NPCs & Story": ("book", .purple), "Frameworks": ("shippingbox", .indigo),
            "QoL": ("wand.and.stars", .teal), "Gameplay": ("gamecontroller", .blue)
        ]
        let (icon, color) = categories[item.category] ?? ("puzzlepiece.extension", .blue)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 46, height: 46).background(color.gradient, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.headline).lineLimit(2).help(item.name)
                    Text(item.author + " · " + item.category).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if catalog.installingIds.contains(item.id) {
                    ProgressView().controlSize(.small).accessibilityLabel("Installing " + item.name)
                } else if store.installedMod(forCatalogId: item.id, githubRepo: item.githubRepo) != nil {
                    Label("Installed", systemImage: "checkmark").font(.callout).foregroundStyle(.secondary)
                } else {
                    Button("Install") {
                        error = nil
                        Task {
                            if case .failure(let err) = await catalog.installCatalogMod(item, into: store) { error = err.localizedDescription }
                        }
                    }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.accentColor)
                }
            }
            Text(item.summary).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true)
                .help(item.summary).textSelection(.enabled)
            Divider()
        }.padding(.top, 18)
    }

    private var profiles: some View {
        VStack {
            HStack {
                TextField("Profile name", text: $profile).textFieldStyle(.roundedBorder)
                Button("Save Load Order") { store.saveCurrentAsProfile(name: profile); profile = "" }.buttonStyle(.borderedProminent).disabled(profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
            List(store.profiles) { item in
                HStack {
                    Label(item.name, systemImage: store.activeProfileId == item.id ? "checkmark.circle.fill" : "square.stack")
                    Spacer()
                    Text(item.entries.count == 1 ? "1 mod" : "\(item.entries.count) mods").foregroundStyle(.secondary)
                    Button("Apply") { _ = store.applyProfile(item) }
                    Button("Export…") {
                        if let file = store.exportProfileToFile(item) { exportFile(file) }
                    }
                }
            }.overlay {
                if store.profiles.isEmpty {
                    ContentUnavailableView("No Profiles", systemImage: "square.stack", description: Text("Name your current load order to switch back to it later."))
                }
            }
        }
    }

    private var updates: some View {
        VStack {
            List(catalog.availableUpdates) { item in
                VStack(alignment: .leading) {
                    Text(item.modName + "  " + item.latestTag).bold()
                    Text(item.releaseNotes).lineLimit(4)
                }
            }.overlay {
                if catalog.isCheckingUpdates { ProgressView("Checking for Updates") }
                else if catalog.availableUpdates.isEmpty { ContentUnavailableView("No Updates Found", systemImage: "checkmark.circle") }
            }
            HStack {
                Button("Check for Updates") { Task { await catalog.checkAllModUpdates(for: store.mods) } }
                    .disabled(catalog.isCheckingUpdates)
                Button("Update All") { Task { await catalog.applyAllUpdates(into: store) } }
                    .disabled(catalog.availableUpdates.isEmpty)
            }.padding()
        }.task { await catalog.checkAllModUpdates(for: store.mods) }
    }
}

@MainActor
private func exportFile(_ url: URL) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = url.lastPathComponent
    guard panel.runModal() == .OK, let dest = panel.url else { return }
    do { try Data(contentsOf: url).write(to: dest, options: .atomic) }
    catch { NSAlert(error: error).runModal() }
}

struct SaveWindow: View {
    let game: GameSession
    @ObservedObject var cloud: CloudSyncManager
    @ObservedObject var store: ModStore
    @State private var restore = false
    @State private var slots: [InGameSaveSlot] = []

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: cloud.pendingRemoteUpdate != nil ? "icloud.and.arrow.down.fill" : "icloud.fill")
                        .font(.system(size: 32)).foregroundStyle(.blue.gradient)
                        .frame(width: 60, height: 60).background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cloud.folderName ?? "iCloud Drive").font(.title2.bold())
                        Text(cloud.lastStatusMessage).foregroundStyle(.secondary)
                        if let remote = cloud.remoteSummary {
                            HStack(spacing: 4) { Text(remote.deviceName); Text("·"); Text(remote.updatedAt, style: .relative) }
                                .font(.caption).foregroundStyle(.secondary).help(remote.updatedAt.formatted())
                        }
                    }
                    Spacer()
                    if cloud.isSyncing { ProgressView().controlSize(.small) }
                }.padding(.vertical, 4)
                if cloud.isConfigured {
                    Toggle("Sync when switching apps", isOn: $cloud.autoSyncEnabled)
                    if cloud.targetMode == .folder {
                        Toggle("Include mods and profiles", isOn: $cloud.syncModsEnabled)
                    }
                    HStack {
                        Button("Check") { Task { await game.sync(upload: false) } }
                        Button("Upload Saves") { Task { await game.sync(upload: true) } }
                        Button("Restore…") { restore = true }
                        Spacer()
                        Button("Unlink") { cloud.unlinkFolder() }
                    }.disabled(cloud.isSyncing)
                } else {
                    Text("Choose the file or folder you use on your iPhone. Restore your saves before playing on this Mac.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Link Existing File…") { link(.file) }.buttonStyle(.borderedProminent)
                        Button("Link Folder…") { link(.folder) }
                        Button("Create File…") { Task { await create() } }
                    }
                }
            }
            Section("Game Saves") {
                if !slots.contains(where: \.occupied) {
                    Label("No saved games yet", systemImage: "tray").foregroundStyle(.secondary).padding(.vertical, 6)
                }
                ForEach(slots.filter(\.occupied)) { slot in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(slot.label).font(.headline)
                            Text(slot.title).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if let date = slot.date { Text(date, style: .relative).font(.caption).help(date.formatted()) }
                        Spacer()
                        Button("Back Up") {
                            Task {
                                do {
                                    let json = try await game.bridge.exportSingleSlot(kind: slot.kind, index: slot.index)
                                    if let url = store.saveSlotBackup(jsonString: json, label: slot.label) { exportFile(url) }
                                } catch { NSAlert(error: error).runModal() }
                            }
                        }
                    }
                }
            }
            Section("Disk Saves") {
                ForEach(store.saves) { entry in
                    Button(entry.name) { exportFile(entry.url) }
                }
                Button("Show Saves in Finder") { NSWorkspace.shared.open(store.savesDirectoryURL) }
            }
        }.formStyle(.grouped).frame(minWidth: 500, minHeight: 380)
        .toolbar {
            Button("Refresh Slots", systemImage: "arrow.clockwise") {
                Task { slots = await game.bridge.inspectSaveSlots() }
            }.help("Refresh Save Slots")
        }
        .task { slots = await game.bridge.inspectSaveSlots(); await cloud.checkRemoteSnapshot() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { event in
            guard let window = event.object as? NSWindow, window.title == "Saves and Sync" else { return }
            Task { slots = await game.bridge.inspectSaveSlots() }
        }
        .alert("Restore from iCloud Drive?", isPresented: $restore) {
            Button("Back Up and Restore", role: .destructive) { Task { await game.restore() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This replaces local saves and reloads the game. Unsaved progress will be lost.") }
    }

    private func link(_ mode: CloudSyncTargetMode) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = mode == .folder
        panel.canChooseFiles = mode == .file
        if mode == .file { panel.allowedContentTypes = [.json] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try cloud.setSyncTarget(url: url, mode: mode).get()
            Task { await cloud.checkRemoteSnapshot() }
        } catch { NSAlert(error: error).runModal() }
    }

    private func create() async {
        do {
            let data = try await game.bridge.exportCloudState()
            guard let seed = cloud.createSeedSyncFile(initialPayloadJSON: data) else { throw CocoaError(.fileWriteUnknown) }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = seed.lastPathComponent
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try Data(contentsOf: seed).write(to: url, options: .atomic)
            try cloud.setSyncTarget(url: url, mode: .file).get()
        } catch { NSAlert(error: error).runModal() }
    }
}
