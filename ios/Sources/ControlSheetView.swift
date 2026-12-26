import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ControlSheetView: View {
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    @ObservedObject var catalog: ModCatalogService
    @ObservedObject var cloudSync: CloudSyncManager
    @ObservedObject var displaySettings: DisplaySettings
    let viewportWidth: CGFloat
    let onReload: () -> Void
    let onShareFile: (URL) -> Void
    let onPushCloudSync: (Bool) async -> Void
    let onPullCloudSync: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0
    @State private var showingModImporter = false
    @State private var showingCloudFolderPicker = false
    @State private var importError: String?
    @State private var confirmClearCache = false
    @State private var confirmClearOverride = false
    @State private var confirmRestoreCloud = false
    @State private var logFilter = 0 // 0 = All, 1 = Errors/Warn, 2 = ModLoader

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedTab) {
                    Text("Mods").tag(0)
                    Text("Browse").tag(1)
                    Text("Saves").tag(2)
                    Text("Display").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 10)

                Group {
                    switch selectedTab {
                    case 0:
                        modsTab
                            .fileImporter(
                                isPresented: $showingModImporter,
                                allowedContentTypes: [.zip],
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
                            .fileImporter(
                                isPresented: $showingCloudFolderPicker,
                                allowedContentTypes: [.folder],
                                allowsMultipleSelection: false
                            ) { result in
                                switch result {
                                case .success(let urls):
                                    if let folderURL = urls.first {
                                        switch cloudSync.setSyncFolder(url: folderURL) {
                                        case .success:
                                            Task { await cloudSync.checkRemoteSnapshot() }
                                        case .failure(let err):
                                            importError = err.localizedDescription
                                        }
                                    }
                                case .failure(let err):
                                    importError = err.localizedDescription
                                }
                            }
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
        }
        .onAppear {
            modStore.refresh()
        }
    }

    // MARK: - Mods Tab

    private var modsTab: some View {
        List {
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
                    Label("Import Local .mod.zip / .zip", systemImage: "plus.circle")
                }

                Button {
                    modStore.refresh()
                } label: {
                    Label("Rescan Files/mods Folder", systemImage: "folder.badge.gearshape")
                }
            } footer: {
                Text("Mods load top-to-bottom via ModLoader RemoteLoader (/modList.json). Tap Edit below to drag and reorder, or drop .mod.zip files in Files → On My iPhone → Degrees of Lewdity → mods/.")
            }

            Section("Installed Mods (\(modStore.mods.count))") {
                if modStore.mods.isEmpty {
                    Text("No external mods installed yet. Open the Browse tab to install mods in one tap.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(modStore.mods) { mod in
                        let issues = modStore.warnings(for: mod)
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

                            ForEach(issues, id: \.self) { warning in
                                Label(warning, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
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

    // MARK: - Saves & iCloud Tab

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

                if let remote = cloudSync.remoteSummary {
                    LabeledContent("Cloud Save") {
                        Text("\(remote.deviceName) • \(remote.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                    }
                }

                if !cloudSync.isConfigured {
                    Button {
                        showingCloudFolderPicker = true
                    } label: {
                        Label("Link iCloud Drive Folder", systemImage: "folder.badge.plus")
                            .fontWeight(.semibold)
                    }
                } else {
                    Toggle("Auto-Sync on Background & Launch", isOn: $cloudSync.autoSyncEnabled)

                    Button {
                        Task { await onPushCloudSync(true) }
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

                    Button {
                        Task { await cloudSync.checkRemoteSnapshot() }
                    } label: {
                        Label("Check for Newer Cloud Save", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(cloudSync.isSyncing)

                    Button("Change iCloud Drive Folder") {
                        showingCloudFolderPicker = true
                    }

                    Button("Unlink iCloud Folder", role: .destructive) {
                        cloudSync.unlinkFolder()
                    }
                }
            } header: {
                Text("iCloud Drive Save Sync")
            } footer: {
                Text("Pick any folder inside iCloud Drive (e.g., iCloud Drive → DoL Saves) on both your iPhone and iPad. Works on free AltStore/SideStore accounts with no paid Apple Developer entitlements. A safety backup is always written to saves/backups/ before restoring.")
            }

            Section {
                Text("In-game Save → Save to Disk writes directly to Files → saves/ (and mirrors to your linked iCloud Drive folder under exports/). Tap any save below to share.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Exported Save Files (\(modStore.saves.count))") {
                if modStore.saves.isEmpty {
                    Text("No exported save files yet.")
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
    }

    // MARK: - Display, Game & Logs Tab

    private var displayAndLogsTab: some View {
        List {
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
            } footer: {
                Text("Auto-Scale adapts text and layout for iPhone, iPad portrait/landscape, and Split View. Comfortable Reading Width prevents ultra-wide lines on iPad screens.")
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
                Button("Rescan Files/game/ Override") {
                    modStore.refresh()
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
            } footer: {
                Text("To override the bundled game without reinstalling the IPA, drop an extracted game HTML + img/ folder into Files → On My iPhone → Degrees of Lewdity → game/.")
            }

            Section {
                Picker("Filter", selection: $logFilter) {
                    Text("All").tag(0)
                    Text("Warn/Err").tag(1)
                    Text("ModLoader").tag(2)
                }
                .pickerStyle(.segmented)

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
                HStack {
                    Text("Console & ModLoader Logs")
                    Spacer()
                    if !logStore.entries.isEmpty {
                        Button("Clear") {
                            logStore.clear()
                        }
                        .font(.caption)
                    }
                }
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
