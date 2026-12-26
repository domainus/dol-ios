import Foundation
import SwiftUI
import UIKit

struct ModEntry: Identifiable, Codable, Equatable {
    let filename: String
    var enabled: Bool
    var sourceCatalogId: String?
    var sourceGitHubRepo: String?
    var installedTag: String?
    var bootMetadata: ModBootMetadata?

    var id: String { filename }

    var displayName: String {
        if let name = bootMetadata?.name, !name.isEmpty {
            return name
        }
        return filename
    }
}

struct BundleMetadata: Codable, Equatable {
    let source: String
    let variant: String
    let upstreamTag: String
    let gameVersion: String
    let builtAt: String
    let entryHTML: String
}

struct SaveFileEntry: Identifiable, Equatable {
    let url: URL
    let name: String
    let modifiedAt: Date
    let sizeBytes: Int64

    var id: String { url.path }
}

@MainActor
final class ModStore: ObservableObject {
    @Published private(set) var mods: [ModEntry] = []
    @Published private(set) var saves: [SaveFileEntry] = []
    @Published private(set) var hasCustomGameOverride: Bool = false
    @Published private(set) var bundleMetadata: BundleMetadata?
    @Published var pendingReload: Bool = false
    @Published var statusBanner: String?
    @Published var latestExportedSaveURL: URL?

    var onConfigChanged: (@MainActor () -> Void)?

    let documentsURL: URL
    let modsDirectoryURL: URL
    let gameOverrideDirectoryURL: URL
    let savesDirectoryURL: URL
    let backupsDirectoryURL: URL
    let imgOverridesDirectoryURL: URL
    private let configURL: URL

    var bundledGameDirectoryURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("GameBundle", isDirectory: true)
    }

    var isLyraBuild: Bool {
        bundleMetadata?.variant.lowercased() == "lyra"
            || (Bundle.main.bundleIdentifier?.lowercased().contains("lyra") == true)
    }

    init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())

        self.documentsURL = docs
        self.modsDirectoryURL = docs.appendingPathComponent("mods", isDirectory: true)
        self.gameOverrideDirectoryURL = docs.appendingPathComponent("game", isDirectory: true)
        self.savesDirectoryURL = docs.appendingPathComponent("saves", isDirectory: true)
        self.backupsDirectoryURL = savesDirectoryURL.appendingPathComponent("backups", isDirectory: true)
        self.imgOverridesDirectoryURL = docs.appendingPathComponent("img-overrides", isDirectory: true)
        self.configURL = docs.appendingPathComponent("mod-config.json", isDirectory: false)

        ensureDirectories()
        loadBundleMetadata()
        refresh()
    }

    func ensureDirectories() {
        let fm = FileManager.default
        for dir in [modsDirectoryURL, gameOverrideDirectoryURL, savesDirectoryURL, backupsDirectoryURL, imgOverridesDirectoryURL] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    func refresh() {
        ensureDirectories()
        syncModsFromDisk()
        refreshSaves()
        refreshGameOverrideStatus()
        onConfigChanged?()
    }

    private func loadBundleMetadata() {
        guard let bundled = bundledGameDirectoryURL else { return }
        let metaURL = bundled.appendingPathComponent("bundle-info.json")
        guard let data = try? Data(contentsOf: metaURL) else { return }
        bundleMetadata = try? JSONDecoder().decode(BundleMetadata.self, from: data)
    }

    private func syncModsFromDisk() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: modsDirectoryURL, includingPropertiesForKeys: nil)) ?? []
        let zipNames = files
            .filter { $0.pathExtension.lowercased() == "zip" && !$0.lastPathComponent.hasPrefix(".") }
            .map { $0.lastPathComponent }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        let zipSet = Set(zipNames)
        var savedEntries: [ModEntry] = []
        if let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode([ModEntry].self, from: data) {
            savedEntries = decoded.filter { zipSet.contains($0.filename) }
        }

        // Backfill boot.json metadata for any mod that hasn't been inspected yet
        for idx in savedEntries.indices where savedEntries[idx].bootMetadata == nil {
            let fileURL = modsDirectoryURL.appendingPathComponent(savedEntries[idx].filename)
            savedEntries[idx].bootMetadata = ZipInspector.inspectModArchive(at: fileURL)
        }

        let existing = Set(savedEntries.map(\.filename))
        for name in zipNames where !existing.contains(name) {
            let fileURL = modsDirectoryURL.appendingPathComponent(name)
            let meta = ZipInspector.inspectModArchive(at: fileURL)
            savedEntries.append(ModEntry(filename: name, enabled: true, bootMetadata: meta))
        }

        mods = savedEntries
        persistModConfig()
    }

    private func persistModConfig() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(mods) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    func toggleMod(_ filename: String, enabled: Bool) {
        guard let idx = mods.firstIndex(where: { $0.filename == filename }) else { return }
        mods[idx].enabled = enabled
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func moveMods(from offsets: IndexSet, to destination: Int) {
        mods.move(fromOffsets: offsets, toOffset: destination)
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
    }

    func deleteMods(at offsets: IndexSet) {
        let fm = FileManager.default
        for idx in offsets where mods.indices.contains(idx) {
            let fileURL = modsDirectoryURL.appendingPathComponent(mods[idx].filename)
            try? fm.removeItem(at: fileURL)
        }
        mods.remove(atOffsets: offsets)
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
    }

    func deleteMod(filename: String) {
        if let idx = mods.firstIndex(where: { $0.filename == filename }) {
            deleteMods(at: IndexSet(integer: idx))
        }
    }

    /// Returns human-readable QA warnings for a mod (invalid boot.json, missing/misordered dependencies, Lyra conflicts).
    func warnings(for mod: ModEntry) -> [String] {
        var issues: [String] = []
        guard let meta = mod.bootMetadata else { return issues }
        if let warn = meta.warning {
            issues.append(warn)
        }
        if isLyraBuild && mod.filename.lowercased().contains("gameoriginalimagepack") {
            issues.append("Do not enable GameOriginalImagePack on DoL Lyra; Lyra already bundles sprites.")
        }
        if mod.enabled, !meta.dependencies.isEmpty {
            let enabledEarlier = enabledModNamesBefore(mod.filename)
            let enabledAll = Set(mods.filter(\.enabled).map { $0.displayName.lowercased() })
            let ignoredBuiltins: Set<String> = [
                "modloader", "gameversion", "modloadergui", "sugarcube",
                "twee2", "tweereplacer", "beautify", "imageloaderhook", "simpleframeworks"
            ]
            for dep in meta.dependencies {
                let depLower = dep.modName.lowercased()
                if ignoredBuiltins.contains(depLower) || depLower.contains("modloader") || depLower.contains("dol") {
                    continue
                }
                if !enabledAll.contains(depLower) {
                    issues.append("Requires \(dep.modName)\(dep.version.isEmpty ? "" : " (\(dep.version))")")
                } else if !enabledEarlier.contains(depLower) {
                    issues.append("Load order: move \(dep.modName) above this mod")
                }
            }
        }
        return issues
    }

    private func enabledModNamesBefore(_ filename: String) -> Set<String> {
        var seen = Set<String>()
        for m in mods {
            if m.filename == filename { break }
            if m.enabled {
                seen.insert(m.displayName.lowercased())
            }
        }
        return seen
    }

    func installedMod(forCatalogId catalogId: String, githubRepo: String? = nil) -> ModEntry? {
        if let match = mods.first(where: { $0.sourceCatalogId == catalogId }) {
            return match
        }
        if let repo = githubRepo?.lowercased(),
           let match = mods.first(where: { $0.sourceGitHubRepo?.lowercased() == repo }) {
            return match
        }
        return nil
    }

    @discardableResult
    func installDownloadedMod(
        data: Data,
        filename: String,
        catalogId: String? = nil,
        githubRepo: String? = nil,
        releaseTag: String? = nil
    ) -> Result<ModEntry, Error> {
        ensureDirectories()
        let safeName = sanitizeFilename(filename, fallbackExt: "mod.zip")
        let destURL = modsDirectoryURL.appendingPathComponent(safeName)

        do {
            try data.write(to: destURL, options: .atomic)
            let bootMeta = ZipInspector.inspectModArchive(at: destURL)

            // If updating an existing catalog mod whose filename changed, remove old file cleanly
            if let catalogId, let existing = mods.first(where: { $0.sourceCatalogId == catalogId && $0.filename != safeName }) {
                let oldURL = modsDirectoryURL.appendingPathComponent(existing.filename)
                try? FileManager.default.removeItem(at: oldURL)
                mods.removeAll { $0.filename == existing.filename }
            }

            if let idx = mods.firstIndex(where: { $0.filename == safeName }) {
                mods[idx].enabled = true
                mods[idx].sourceCatalogId = catalogId ?? mods[idx].sourceCatalogId
                mods[idx].sourceGitHubRepo = githubRepo ?? mods[idx].sourceGitHubRepo
                mods[idx].installedTag = releaseTag ?? mods[idx].installedTag
                mods[idx].bootMetadata = bootMeta
            } else {
                let entry = ModEntry(
                    filename: safeName,
                    enabled: true,
                    sourceCatalogId: catalogId,
                    sourceGitHubRepo: githubRepo,
                    installedTag: releaseTag,
                    bootMetadata: bootMeta
                )
                mods.append(entry)
            }

            persistModConfig()
            pendingReload = true
            onConfigChanged?()
            UINotificationFeedbackGenerator().notificationOccurred(bootMeta.isValidMod ? .success : .warning)

            let finalEntry = mods.first(where: { $0.filename == safeName })!
            if bootMeta.isValidMod {
                statusBanner = "Installed \(finalEntry.displayName) — tap Reload to apply"
            } else {
                statusBanner = "Saved \(safeName) (warning: missing boot.json)"
            }
            return .success(finalEntry)
        } catch {
            return .failure(error)
        }
    }

    @discardableResult
    func importMod(from sourceURL: URL) -> Result<String, Error> {
        ensureDirectories()
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let filename = sourceURL.lastPathComponent
        guard filename.lowercased().hasSuffix(".zip") else {
            return .failure(NSError(domain: "DoLModStore", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Only .zip or .mod.zip mod archives are supported."
            ]))
        }

        do {
            let data = try Data(contentsOf: sourceURL)
            let result = installDownloadedMod(data: data, filename: filename)
            switch result {
            case .success(let entry):
                return .success(entry.filename)
            case .failure(let err):
                return .failure(err)
            }
        } catch {
            return .failure(error)
        }
    }

    func saveExportedData(_ data: Data, suggestedFilename: String) -> URL? {
        ensureDirectories()
        let finalName = sanitizeFilename(suggestedFilename, fallbackExt: "save")
        let destURL = savesDirectoryURL.appendingPathComponent(finalName)
        do {
            try data.write(to: destURL, options: .atomic)
            refreshSaves()
            latestExportedSaveURL = destURL
            statusBanner = "Saved to Files: saves/\(finalName)"
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return destURL
        } catch {
            statusBanner = "Failed to save file: \(error.localizedDescription)"
            return nil
        }
    }

    func writePreSyncBackup(_ data: Data) {
        ensureDirectories()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "pre-sync-\(formatter.string(from: Date())).json"
        let dest = backupsDirectoryURL.appendingPathComponent(name)
        try? data.write(to: dest, options: .atomic)

        // Keep only the 10 most recent safety backups
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(
            at: backupsDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) {
            let sorted = files.sorted {
                let d0 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d1 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d0 > d1
            }
            if sorted.count > 10 {
                for old in sorted.dropFirst(10) {
                    try? fm.removeItem(at: old)
                }
            }
        }
    }

    func refreshSaves() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? fm.contentsOfDirectory(at: savesDirectoryURL, includingPropertiesForKeys: keys)) ?? []
        saves = files.compactMap { url in
            guard !url.lastPathComponent.hasPrefix("."),
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                return nil
            }
            return SaveFileEntry(
                url: url,
                name: url.lastPathComponent,
                modifiedAt: values.contentModificationDate ?? .distantPast,
                sizeBytes: Int64(values.fileSize ?? 0)
            )
        }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    func deleteSave(_ entry: SaveFileEntry) {
        try? FileManager.default.removeItem(at: entry.url)
        refreshSaves()
    }

    func refreshGameOverrideStatus() {
        hasCustomGameOverride = resolveEntryHTML(in: gameOverrideDirectoryURL) != nil
    }

    func clearGameOverride() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: gameOverrideDirectoryURL, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        refreshGameOverrideStatus()
        pendingReload = true
        onConfigChanged?()
    }

    func activeGameRootURL() -> URL? {
        if resolveEntryHTML(in: gameOverrideDirectoryURL) != nil {
            return gameOverrideDirectoryURL
        }
        if let bundled = bundledGameDirectoryURL, resolveEntryHTML(in: bundled) != nil {
            return bundled
        }
        return nil
    }

    func enabledModFilenames() -> [String] {
        mods.filter(\.enabled).map(\.filename)
    }

    private func sanitizeFilename(_ raw: String, fallbackExt: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            return "dol-\(Int(Date().timeIntervalSince1970)).\(fallbackExt)"
        }
        return cleaned
    }

    nonisolated static func resolveEntryHTML(in directory: URL) -> URL? {
        let fm = FileManager.default
        let directIndex = directory.appendingPathComponent("index.html")
        if fm.fileExists(atPath: directIndex.path) {
            return directIndex
        }
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        let htmls = items
            .filter { $0.pathExtension.lowercased() == "html" && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        if let modHTML = htmls.first(where: {
            let lower = $0.lastPathComponent.lowercased()
            return lower.hasSuffix(".mod.html") && !lower.contains("polyfill")
        }) {
            return modHTML
        }
        if let standardHTML = htmls.first(where: { !$0.lastPathComponent.lowercased().contains("polyfill") }) {
            return standardHTML
        }
        return htmls.first
    }

    private func resolveEntryHTML(in directory: URL) -> URL? {
        Self.resolveEntryHTML(in: directory)
    }
}
