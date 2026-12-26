import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ControlSheetView: View {
    @ObservedObject var modStore: ModStore
    @ObservedObject var logStore: ConsoleLogStore
    let onReload: () -> Void
    let onShareFile: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0
    @State private var showingModImporter = false
    @State private var importError: String?
    @State private var confirmClearCache = false
    @State private var confirmClearOverride = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedTab) {
                    Text("Mods").tag(0)
                    Text("Saves").tag(1)
                    Text("Game & Logs").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                Group {
                    switch selectedTab {
                    case 0:
                        modsTab
                    case 1:
                        savesTab
                    default:
                        gameTab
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
            .alert("Import Failed", isPresented: Binding(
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
                    showingModImporter = true
                } label: {
                    Label("Import .mod.zip / .zip", systemImage: "plus.circle.fill")
                }

                Button {
                    modStore.refresh()
                } label: {
                    Label("Rescan Files/mods Folder", systemImage: "folder.badge.gearshape")
                }
            } footer: {
                Text("Mods are loaded in order via ModLoader RemoteLoader (/modList.json). You can also drop .mod.zip files directly in the iOS Files app under On My iPhone → Degrees of Lewdity → mods, or use the in-game ModLoaderGui.")
            }

            Section("Installed Mods (\(modStore.mods.count))") {
                if modStore.mods.isEmpty {
                    Text("No external mods installed yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(modStore.mods) { mod in
                        Toggle(isOn: Binding(
                            get: { mod.enabled },
                            set: { modStore.toggleMod(mod.filename, enabled: $0) }
                        )) {
                            Text(mod.filename)
                                .font(.subheadline)
                                .lineLimit(2)
                        }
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

    // MARK: - Saves Tab

    private var savesTab: some View {
        List {
            Section {
                Text("Use the in-game Save → Save to Disk button to automatically write a backup into the Files app under saves/. Tap any file below to share or back it up.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Exported Saves (\(modStore.saves.count))") {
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
    }

    // MARK: - Game & Logs Tab

    private var gameTab: some View {
        List {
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
                Button("Rescan Files/game/ Override") {
                    modStore.refresh()
                }

                if modStore.hasCustomGameOverride {
                    Button("Remove Custom Game Override", role: .destructive) {
                        confirmClearOverride = true
                    }
                }

                Button("Clear Web Cache (Keeps IndexedDB Saves)", role: .destructive) {
                    confirmClearCache = true
                }
            } header: {
                Text("Maintenance")
            } footer: {
                Text("To override the bundled game without reinstalling the IPA, drop an extracted game HTML + img/ folder into Files → On My iPhone → Degrees of Lewdity → game/.")
            }

            Section {
                if logStore.entries.isEmpty {
                    Text("No JS warnings or errors recorded.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(logStore.entries.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            } header: {
                HStack {
                    Text("JS Console Warnings/Errors")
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
}
