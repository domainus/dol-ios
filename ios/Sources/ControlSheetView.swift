import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ControlSheetView: View {
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var displaySettings: DisplaySettings
    @ObservedObject var webBridge: WebViewBridge
    let viewportWidth: CGFloat
    let onReload: () -> Void
    let onShareFile: (URL) -> Void
    let onPushCloudSync: (Bool) async -> Void
    let onPullCloudSync: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Namespace private var tabBarNamespace
    @State private var selectedTab = 0
    @State private var showingModImporter = false
    @State private var importError: String?
    @State private var confirmClearCache = false
    @State private var confirmClearOverride = false
    @State private var confirmClearOverlay = false
    @State private var confirmRestoreCloud = false
    @State private var logFilter = 0
    @State private var copiedLogsRecently = false

    // Feature #1: Mod Profiles
    @State private var showingNewProfilePrompt = false
    @State private var newProfileName = ""
    @State private var missingProfileMods: [ModProfileEntry] = []

    // Feature #4: Save Slot Inspector
    @State private var saveSlots: [InGameSaveSlot] = []
    @State private var isLoadingSlots = false
    @State private var restoringSlotBackup: SlotBackupEntry?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                sectionTabBar
                    .padding(.horizontal)
                    .padding(.vertical, 10)

                Group {
                    switch selectedTab {
                    case 0:
                        modsTab
                            .fileImporter(
                                isPresented: $showingModImporter,
                                allowedContentTypes: [.zip, .json],
                                allowsMultipleSelection: true
                            ) { result in
                                switch result {
                                case .success(let urls):
                                    for url in urls {
                                        if case .failure(let err) = modStore.importMod(from: url) {
                                            importError = err.localizedDescription
                                        }
                                    }
                                case .failure(let err):
                                    importError = err.localizedDescription
                                }
                            }
                    case 1:
                        ModBrowserView(
                            catalog: catalog,
                            modStore: modStore,
                            onReload: {
                                onReload()
                                dismiss()
                            }
                        )
                    case 2:
                        savesAndCloudTab
                    default:
                        displayAndLogsTab
                    }
                }
            }
            .navigationTitle("DoL Manager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Reload") {
                        onReload()
                        dismiss()
                    }
                    .fontWeight(modStore.pendingReload ? .semibold : .regular)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .alert("Error", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .alert("Save Mod Profile", isPresented: $showingNewProfilePrompt) {
                TextField("Profile name (e.g. Story Pack)", text: $newProfileName)
                Button("Save") {
                    modStore.saveCurrentAsProfile(name: newProfileName)
                    newProfileName = ""
                }
                Button("Cancel", role: .cancel) {
                    newProfileName = ""
                }
            } message: {
                Text("Saves your current enabled mods and load order as a switchable preset.")
            }
        }
        .onAppear {
            modStore.refresh()
        }
    }

    private var sectionTabBar: some View {
        let tabs: [(Int, String)] = [
            (0, "Mods"),
            (1, "Browse"),
            (2, "Saves"),
            (3, "Display"),
        ]
        return HStack(spacing: 2) {
            ForEach(tabs, id: \.0) { index, title in
                let isSelected = selectedTab == index
                Button {
                    guard selectedTab != index else { return }
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selectedTab = index
                    }
                } label: {
                    Text(title)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color(.systemBackground).opacity(0.92))
                                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "activeSectionTab", in: tabBarNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .liquidGlassCapsule(interactive: true)
    }

    // MARK: - Mods Tab (Profiles, Updates, Disk Overlay, Manual Import)

    private var modsTab: some View {
        List {
            if let appUpdate = catalog.availableAppUpdate {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("App Update Available", systemImage: "arrow.down.app.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tint)
                            Spacer()
                            Text("v\(appUpdate.latestVersion)")
                                .font(.caption.monospaced().weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.18), in: Capsule())
                        }
                        Text("Installed: v\(appUpdate.currentVersion). Refresh your AltStore/SideStore source or download the latest IPA from GitHub Releases.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let relURL = URL(string: appUpdate.releasePageURL) {
                            Link(destination: relURL) {
                                Label("Open GitHub Releases", systemImage: "safari")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if modStore.pendingReload {
                Section {
                    Button {
                        onReload()
                        dismiss()
                    } label: {
                        Label("Reload Game to Apply Mod Changes", systemImage: "arrow.clockwise.circle.fill")
                            .fontWeight(.semibold)
                    }
                }
            }

            // Feature #3: One-Tap Check All Mod Updates
            if !modStore.mods.isEmpty {
                Section {
                    HStack {
                        Button {
                            Task { await catalog.checkAllModUpdates(for: modStore.mods) }
                        } label: {
                            Label(
                                catalog.isCheckingUpdates ? "Checking GitHub Releases..." : "Check All Mod Updates",
                                systemImage: "arrow.triangle.2.circlepath.circle"
                            )
                        }
                        .disabled(catalog.isCheckingUpdates)

                        Spacer()

                        if catalog.isCheckingUpdates {
                            ProgressView()
                        } else if !catalog.availableUpdates.isEmpty {
                            Text("\(catalog.availableUpdates.count) available")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor, in: Capsule())
                        }
                    }

                    if !catalog.availableUpdates.isEmpty {
                        Button {
                            Task { await catalog.applyAllUpdates(into: modStore) }
                        } label: {
                            Label("Update All (\(catalog.availableUpdates.count))", systemImage: "arrow.down.circle.fill")
                                .fontWeight(.semibold)
                        }

                        ForEach(catalog.availableUpdates) { update in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(update.modName)
                                            .font(.subheadline.weight(.semibold))
                                        Text("\(update.currentTag) → \(update.latestTag)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if catalog.installingIds.contains(update.id) {
                                        ProgressView()
                                    } else {
                                        Button("Update") {
                                            Task {
                                                let res = await catalog.applyUpdate(update, into: modStore)
                                                if case .failure(let err) = res {
                                                    importError = err.localizedDescription
                                                }
                                            }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.mini)
                                    }
                                }
                                if !update.releaseNotes.isEmpty {
                                    Text(update.releaseNotes)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("Mod Updates")
                }
            }

            // Feature #1: Mod Profiles / Presets
            Section {
                Button {
                    newProfileName = ""
                    showingNewProfilePrompt = true
                } label: {
                    Label("Save Current Load Order as Profile", systemImage: "bookmark.fill")
                }

                ForEach(modStore.profiles) { profile in
                    HStack {
                        Button {
                            missingProfileMods = modStore.applyProfile(profile)
                        } label: {
                            HStack {
                                Image(systemName: modStore.activeProfileId == profile.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(modStore.activeProfileId == profile.id ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("\(profile.entries.filter(\.enabled).count) enabled / \(profile.entries.count) total")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        Button {
                            if let url = modStore.exportProfileToFile(profile) {
                                onShareFile(url)
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            modStore.deleteProfile(profile)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }

                if !missingProfileMods.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Missing from active profile:")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        ForEach(missingProfileMods, id: \.filename) { item in
                            HStack {
                                Text(item.filename)
                                    .font(.caption2.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                if let repo = item.sourceGitHubRepo, !repo.isEmpty {
                                    Button("Install") {
                                        Task {
                                            if let catItem = catalog.items.first(where: {
                                                $0.id == item.sourceCatalogId || $0.githubRepo?.lowercased() == repo.lowercased()
                                            }) {
                                                _ = await catalog.installCatalogMod(catItem, into: modStore)
                                                missingProfileMods.removeAll { $0.filename == item.filename }
                                            }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("Mod Profiles (\(modStore.profiles.count))")
            }

            Section {
                Button {
                    selectedTab = 1
                } label: {
                    Label("Browse & Install Mods (1-Tap)", systemImage: "sparkles.rectangle.stack.fill")
                        .fontWeight(.medium)
                }

                Button {
                    showingModImporter = true
                } label: {
                    Label("Import .mod.zip or .dolprofile.json", systemImage: "plus.circle")
                }

                Button {
                    modStore.refresh()
                } label: {
                    Label("Rescan Files/mods Folder", systemImage: "folder.badge.gearshape")
                }
            } footer: {
                Text("Mods load top-to-bottom via ModLoader RemoteLoader (/modList.json). Tap Edit below to drag and reorder.")
            }

            Section("Installed Mods (\(modStore.mods.count))") {
                if modStore.mods.isEmpty {
                    Text("No external mods installed yet. Open the Browse tab to install mods in one tap.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(modStore.mods) { mod in
                        let issues = modStore.warnings(for: mod)
                        let hasManyImages = (mod.bootMetadata?.imageCount ?? 0) >= 20
                            || mod.filename.lowercased().contains("imagepack")
                            || mod.filename.lowercased().contains("avatar")

                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: Binding(
                                get: { mod.enabled },
                                set: { modStore.toggleMod(mod.filename, enabled: $0) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(mod.displayName)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(2)
                                        if let ver = mod.bootMetadata?.version, !ver.isEmpty {
                                            Text("v\(ver)")
                                                .font(.caption2)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.secondary.opacity(0.16), in: Capsule())
                                        }
                                    }
                                    Text(mod.filename)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            // Feature #5: Auto-Unzip Disk Image Pack Overlay
                            if hasManyImages && !modStore.isLyraBuild {
                                Button {
                                    Task {
                                        let res = await modStore.extractModToDiskOverlay(mod, disableModAfter: true)
                                        if case .failure(let err) = res {
                                            importError = err.localizedDescription
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        if modStore.isExtractingOverlay {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Image(systemName: "externaldrive.badge.plus")
                                        }
                                        Text("Extract \(mod.bootMetadata?.imageCount ?? 0) Images to Disk Overlay (Low RAM)")
                                    }
                                    .font(.caption2.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(modStore.isExtractingOverlay)
                            }

                            ForEach(issues, id: \.self) { warning in
                                Label(warning, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption2)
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
                                                importError = err.localizedDescription
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if catalog.installingIds.contains(depItem.id) {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: "arrow.down.circle.fill")
                                            }
                                            Text("Install Missing Dependency: \(depItem.name)")
                                        }
                                        .font(.caption2.weight(.semibold))
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                    .disabled(catalog.installingIds.contains(depItem.id))
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { offsets, dest in
                        modStore.moveMods(from: offsets, to: dest)
                    }
                    .onDelete { offsets in
                        modStore.deleteMods(at: offsets)
                    }
                }
            }
        }
        .toolbar {
            if !modStore.mods.isEmpty {
                ToolbarItem(placement: .bottomBar) {
                    EditButton()
                }
            }
        }
    }

    // MARK: - Saves, iCloud Sync & Save Slot Inspector Tab

    private var savesAndCloudTab: some View {
        List {
            Section {
                HStack {
                    Label(
                        cloudSync.isConfigured ? (cloudSync.folderName ?? "iCloud Drive") : "Not Connected",
                        systemImage: cloudSync.isConfigured ? "icloud.fill" : "icloud.slash"
                    )
                    .foregroundStyle(cloudSync.isConfigured ? .primary : .secondary)
                    Spacer()
                    if cloudSync.isSyncing {
                        ProgressView()
                    }
                }

                Text(cloudSync.lastStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let modSummary = cloudSync.lastModSyncSummary {
                    Text(modSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let remote = cloudSync.remoteSummary {
                    LabeledContent("Cloud Save") {
                        Text("\(remote.deviceName) • \(remote.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                    }
                }

                if !cloudSync.isConfigured {
                    Button {
                        Task { await createNewICloudSyncFile() }
                    } label: {
                        Label("Create iCloud Sync File (Recommended)", systemImage: "icloud.and.arrow.up.fill")
                            .fontWeight(.semibold)
                    }

                    Button {
                        linkExistingICloudSyncFile()
                    } label: {
                        Label("Link Existing iCloud Sync File", systemImage: "doc.badge.plus")
                    }

                    Button {
                        openICloudFolderPicker()
                    } label: {
                        Label("Link Folder Instead (Saves + Mods)", systemImage: "folder.badge.plus")
                    }
                } else {
                    Toggle("Auto-Sync on Background & Launch", isOn: $cloudSync.autoSyncEnabled)
                    if cloudSync.targetMode == .folder {
                        Toggle("Sync Mods & Profiles via iCloud", isOn: $cloudSync.syncModsEnabled)
                    }

                    Button {
                        Task {
                            await onPushCloudSync(true)
                            if cloudSync.targetMode == .folder && cloudSync.syncModsEnabled {
                                await cloudSync.syncMods(with: modStore)
                            }
                        }
                    } label: {
                        Label("Sync Saves to iCloud Now", systemImage: "icloud.and.arrow.up")
                    }
                    .disabled(cloudSync.isSyncing)

                    Button {
                        confirmRestoreCloud = true
                    } label: {
                        Label("Restore Saves from iCloud", systemImage: "icloud.and.arrow.down")
                    }
                    .disabled(cloudSync.isSyncing)

                    if cloudSync.targetMode == .folder && cloudSync.syncModsEnabled {
                        Button {
                            Task { await cloudSync.syncMods(with: modStore) }
                        } label: {
                            Label("Sync Mods & Profiles Now", systemImage: "puzzlepiece.extension")
                        }
                        .disabled(cloudSync.isSyncing)
                    }

                    Menu("Change iCloud Target") {
                        Button("Create New iCloud Sync File") {
                            Task { await createNewICloudSyncFile() }
                        }
                        Button("Link Existing iCloud Sync File") {
                            linkExistingICloudSyncFile()
                        }
                        Button("Link Folder") {
                            openICloudFolderPicker()
                        }
                    }

                    Button("Unlink iCloud Sync", role: .destructive) {
                        cloudSync.unlinkFolder()
                    }
                }
            } header: {
                Text("iCloud Drive Sync")
            } footer: {
                Text("Recommended: Tap “Create iCloud Sync File” on your first device and save DoL-iCloud-Sync.json anywhere in iCloud Drive. On your second device (iPad/iPhone), tap “Link Existing iCloud Sync File” and select that same file. Works on all iOS versions with zero paid entitlements.")
            }

            // Feature #4: In-Game Save Slot Inspector
            Section {
                if isLoadingSlots {
                    HStack {
                        ProgressView()
                        Text("Inspecting SugarCube save slots...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if saveSlots.isEmpty {
                    Text("No live SugarCube save slots detected yet. Start or load a game and tap Refresh.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(saveSlots) { slot in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(slot.label)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            slot.occupied ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.15),
                                            in: Capsule()
                                        )
                                    Text(slot.occupied ? slot.title : "Empty")
                                        .font(.subheadline)
                                        .foregroundStyle(slot.occupied ? .primary : .secondary)
                                        .lineLimit(1)
                                }
                                if let d = slot.date {
                                    Text(d.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if slot.occupied {
                                Button("Backup") {
                                    Task {
                                        do {
                                            let json = try await webBridge.exportSingleSlot(kind: slot.kind, index: slot.index)
                                            if let url = modStore.saveSlotBackup(jsonString: json, label: "\(slot.label)-\(slot.title)") {
                                                cloudSync.mirrorExportedSave(fileURL: url)
                                            }
                                        } catch {
                                            importError = error.localizedDescription
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .swipeActions {
                            if slot.occupied {
                                Button(role: .destructive) {
                                    Task {
                                        _ = await webBridge.deleteSingleSlot(kind: slot.kind, index: slot.index)
                                        await loadSaveSlots()
                                    }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            } header: {
                HStack {
                    Text("In-Game Save Slots")
                    Spacer()
                    Button("Refresh") {
                        Task { await loadSaveSlots() }
                    }
                    .font(.caption)
                }
            }

            if !modStore.slotBackups.isEmpty {
                Section("Single-Slot Backups (\(modStore.slotBackups.count))") {
                    ForEach(modStore.slotBackups) { backup in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(backup.name)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Text("\(ByteCountFormatter.string(fromByteCount: backup.sizeBytes, countStyle: .file)) • \(backup.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Restore...") {
                                restoringSlotBackup = backup
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            Button {
                                onShareFile(backup.url)
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.borderless)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                modStore.deleteSlotBackup(backup)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section("Exported Save Files (\(modStore.saves.count))") {
                if modStore.saves.isEmpty {
                    Text("Use in-game Save → Save to Disk to write a backup here and mirror it to iCloud Drive.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(modStore.saves) { entry in
                        Button {
                            onShareFile(entry.url)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.name)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Text("\(ByteCountFormatter.string(fromByteCount: entry.sizeBytes, countStyle: .file)) • \(entry.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                                    .foregroundStyle(.tint)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                modStore.deleteSave(entry)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .task {
            await loadSaveSlots()
        }
        .confirmationDialog("Restore saves from iCloud Drive?", isPresented: $confirmRestoreCloud) {
            Button("Backup Current & Restore from iCloud", role: .destructive) {
                Task {
                    await onPullCloudSync()
                    dismiss()
                }
            }
        } message: {
            Text("Your current local saves will be backed up to saves/backups/ first, then replaced with the iCloud snapshot and reloaded.")
        }
        .confirmationDialog(
            "Choose target slot for \(restoringSlotBackup?.name ?? "backup")",
            isPresented: Binding(
                get: { restoringSlotBackup != nil },
                set: { if !$0 { restoringSlotBackup = nil } }
            )
        ) {
            ForEach(0..<8, id: \.self) { idx in
                Button("Restore into Slot \(idx + 1)") {
                    guard let backup = restoringSlotBackup else { return }
                    restoringSlotBackup = nil
                    Task {
                        do {
                            let str = try String(contentsOf: backup.url, encoding: .utf8)
                            try await webBridge.importSingleSlot(kind: "slot", index: idx, slotJSON: str)
                            modStore.statusBanner = "Restored backup into Slot \(idx + 1) — reloading"
                            onReload()
                            dismiss()
                        } catch {
                            importError = error.localizedDescription
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) { restoringSlotBackup = nil }
        }
    }

    private func createNewICloudSyncFile() async {
        let initialPayload = try? await webBridge.exportCloudState()
        guard let seedURL = cloudSync.createSeedSyncFile(initialPayloadJSON: initialPayload) else {
            importError = "Could not create temporary sync seed file."
            return
        }
        FolderPickerPresenter.shared.presentCreateSyncFilePicker(
            initialFileURL: seedURL,
            onPicked: { destURL in
                logStore.append("info", message: "Created iCloud sync file: \(destURL.path)")
                switch cloudSync.setSyncTarget(url: destURL, mode: .file) {
                case .success:
                    modStore.statusBanner = "Linked iCloud sync file: \(destURL.lastPathComponent)"
                    Task { await onPushCloudSync(true) }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            },
            onCancel: {}
        )
    }

    private func linkExistingICloudSyncFile() {
        FolderPickerPresenter.shared.presentOpenSyncFilePicker(
            onPicked: { fileURL in
                logStore.append("info", message: "Linked existing iCloud sync file: \(fileURL.path)")
                switch cloudSync.setSyncTarget(url: fileURL, mode: .file) {
                case .success:
                    modStore.statusBanner = "Linked iCloud sync file: \(fileURL.lastPathComponent)"
                    Task { await cloudSync.checkRemoteSnapshot() }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            },
            onCancel: {}
        )
    }

    private func openICloudFolderPicker() {
        FolderPickerPresenter.shared.presentFolderPicker(
            onPicked: { folderURL in
                logStore.append("info", message: "Picked sync folder: \(folderURL.path)")
                switch cloudSync.setSyncTarget(url: folderURL, mode: .folder) {
                case .success:
                    modStore.statusBanner = "Linked iCloud folder: \(folderURL.lastPathComponent)"
                    Task {
                        await cloudSync.checkRemoteSnapshot()
                        if cloudSync.syncModsEnabled {
                            await cloudSync.syncMods(with: modStore)
                        }
                    }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            },
            onCancel: {}
        )
    }

    private func loadSaveSlots() async {
        let showSpinner = saveSlots.isEmpty
        if showSpinner { isLoadingSlots = true }
        let slots = await webBridge.inspectSaveSlots()
        saveSlots = slots
        if showSpinner { isLoadingSlots = false }
    }

    // MARK: - Display, Controls, Overlay & Logs Tab

    private var displayAndLogsTab: some View {
        List {
            Section {
                Toggle("Apple Native HUD & Sidebar", isOn: $displaySettings.nativeUIEnabled)
                Toggle("Apple Native Theme (HIG Styling)", isOn: $displaySettings.appleThemeEnabled)

                if displaySettings.appleThemeEnabled {
                    Picker("Appearance", selection: $displaySettings.themeAppearance) {
                        ForEach(AppleThemeAppearance.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }

                    Picker("Reading Font", selection: $displaySettings.readingFont) {
                        ForEach(AppleReadingFont.allCases) { font in
                            Text(font.label).tag(font)
                        }
                    }
                }

                Toggle("Subtle Tap Haptics", isOn: $displaySettings.tapHapticsEnabled)
            } header: {
                Text("Apple Native Interface")
            } footer: {
                Text("Native HUD mirrors live SugarCube stats, character portrait, and mod-injected buttons into SwiftUI while keeping the full DOM active underneath for 100% mod compatibility. Toggle off anytime for Classic Web UI.")
            }

            Section {
                Toggle("Ambient Atmosphere (Time, Weather & Danger)", isOn: $displaySettings.ambientAtmosphereEnabled)
                Toggle("Contextual Core Haptics (Combat & Events)", isOn: $displaySettings.contextualHapticsEnabled)
                Toggle("Procedural Ambient Soundscape", isOn: $displaySettings.ambientSoundscapeEnabled)

                if displaySettings.ambientSoundscapeEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Soundscape Volume")
                            Spacer()
                            Text("\(Int(round(displaySettings.ambientSoundscapeVolume * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $displaySettings.ambientSoundscapeVolume, in: 0.1...1.0, step: 0.05)
                    }
                }

                Toggle("Immersive Reading Mode (Auto-Fade HUD)", isOn: $displaySettings.immersiveReadingMode)
                Toggle("Smooth Passage Transitions", isOn: $displaySettings.passageTransitionsEnabled)
                Toggle("Live Mini-Portrait in Top Pill", isOn: $displaySettings.miniPortraitInTopBar)
                Toggle("Floating PiP Character Card (iPhone)", isOn: $displaySettings.floatingCharacterPiPEnabled)
                Toggle("Live Animated Portrait (Blinking & Motion)", isOn: $displaySettings.liveAnimatedPortraitEnabled)
                Toggle("Character Change Alerts (Outfit & State)", isOn: $displaySettings.characterChangeAlertsEnabled)
                Toggle("Scenic Location Backdrop", isOn: $displaySettings.scenicBackdropEnabled)
            } header: {
                Text("Immersion")
            } footer: {
                Text("Ambient soundscape synthesizes rain, wind, surf, and subtle stress heartbeats natively with zero extra audio files, respects the silent switch, and mixes cleanly with your music. Live Animated Portrait streams only while your character is visible to save battery.")
            }

            Section {
                Toggle("Auto-Scale for Screen Size", isOn: $displaySettings.autoScale)

                if displaySettings.autoScale {
                    LabeledContent(
                        "Current Auto Scale",
                        value: "\(Int(round(displaySettings.effectiveScale(for: viewportWidth) * 100)))% (\(Int(viewportWidth))pt)"
                    )
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Text & UI Scale")
                            Spacer()
                            Text("\(Int(round(displaySettings.customScale * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $displaySettings.customScale, in: 0.85...1.40, step: 0.05)
                    }
                }

                Toggle("iPad Comfortable Reading Width", isOn: $displaySettings.iPadReadingLayout)
                Toggle("Keep Screen Awake", isOn: $displaySettings.keepScreenAwake)
                Toggle("Auto-Open Share Sheet on Save Export", isOn: $displaySettings.autoShareExports)
            } header: {
                Text("Display & Scaling")
            }

            // Feature #6: Touch Gestures & Hardware Keyboard Shortcuts
            Section {
                Toggle("Two-Finger Swipe Toggles Sidebar", isOn: $displaySettings.twoFingerSidebarGesture)
                Toggle("Number Keys (1–9) Pick Choices", isOn: $displaySettings.numberKeyChoices)
                LabeledContent("Reload Game", value: "⌘R")
                LabeledContent("Open/Close Manager", value: "⌘M")
                LabeledContent("Toggle Sidebar", value: "⌘B")
                LabeledContent("Quick iCloud Sync", value: "⌘S")
            } header: {
                Text("Gestures & iPad Keyboard")
            }

            Section("Bundled Release") {
                if let meta = modStore.bundleMetadata {
                    LabeledContent("Source", value: meta.source)
                    LabeledContent("Variant", value: meta.variant)
                    LabeledContent("Version", value: meta.gameVersion)
                    LabeledContent("Upstream Tag", value: meta.upstreamTag)
                    LabeledContent("Built", value: meta.builtAt)
                } else {
                    Text("Shell build (no bundled metadata)")
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Active Root", value: modStore.hasCustomGameOverride ? "Files/game/ override" : "Bundled IPA")
                LabeledContent("Disk Image Overlay", value: "\(modStore.diskOverlayFileCount) file(s)")
            }

            Section {
                TextField("Default (domainus/dol-ios catalog)", text: $catalog.customCatalogURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Refresh Mod Catalog") {
                    Task { await catalog.fetchCatalog() }
                }
            } header: {
                Text("Custom Mod Catalog JSON (Optional)")
            }

            Section {
                Button("Rescan Files & Overlay") {
                    modStore.refresh()
                }

                if modStore.diskOverlayFileCount > 0 {
                    Button("Clear Disk Image Overlay (\(modStore.diskOverlayFileCount) files)", role: .destructive) {
                        confirmClearOverlay = true
                    }
                }

                if modStore.hasCustomGameOverride {
                    Button("Remove Custom Game Override", role: .destructive) {
                        confirmClearOverride = true
                    }
                }

                Button("Clear Web Cache (Keeps Saves)", role: .destructive) {
                    confirmClearCache = true
                }
            } header: {
                Text("Maintenance")
            }

            Section {
                HStack(spacing: 4) {
                    ForEach([(0, "All"), (1, "Warn/Err"), (2, "ModLoader")], id: \.0) { idx, label in
                        Button {
                            logFilter = idx
                        } label: {
                            Text(label)
                                .font(.caption.weight(logFilter == idx ? .semibold : .medium))
                                .foregroundStyle(logFilter == idx ? .white : .primary)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(
                                    logFilter == idx ? Color.accentColor : Color.secondary.opacity(0.14),
                                    in: Capsule()
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)

                let visibleLogs = filteredLogs
                if visibleLogs.isEmpty {
                    Text("No matching console entries.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(visibleLogs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            } header: {
                HStack(spacing: 12) {
                    Text("Console & ModLoader Logs")
                    Spacer()
                    if !filteredLogs.isEmpty {
                        Button(copiedLogsRecently ? "Copied" : "Copy") {
                            UIPasteboard.general.string = filteredLogs.joined(separator: "\n")
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            copiedLogsRecently = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                copiedLogsRecently = false
                            }
                        }
                        .font(.caption)
                    }
                    if !logStore.entries.isEmpty {
                        Button("Clear") {
                            logStore.clear()
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Clear extracted disk image overlay?", isPresented: $confirmClearOverlay) {
            Button("Clear img-overrides/ & Reload", role: .destructive) {
                modStore.clearDiskOverlay()
                onReload()
            }
        }
        .confirmationDialog("Remove custom game override?", isPresented: $confirmClearOverride) {
            Button("Remove Files/game/ Contents", role: .destructive) {
                modStore.clearGameOverride()
                onReload()
            }
        }
        .confirmationDialog("Clear HTTP disk/memory cache?", isPresented: $confirmClearCache) {
            Button("Clear Cache & Reload", role: .destructive) {
                let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
                WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
                    Task { @MainActor in
                        onReload()
                    }
                }
            }
        }
    }

    private var filteredLogs: [String] {
        switch logFilter {
        case 1:
            return logStore.entries.filter { $0.contains("[ERROR]") || $0.contains("[WARN]") }
        case 2:
            return logStore.entries.filter { $0.contains("[INFO]") || $0.localizedCaseInsensitiveContains("ModLoader") }
        default:
            return logStore.entries
        }
    }
}
