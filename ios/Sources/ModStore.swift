import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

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

struct ModProfileEntry: Codable, Equatable {
    let filename: String
    let enabled: Bool
    let sourceCatalogId: String?
    let sourceGitHubRepo: String?
}

struct ModProfile: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var updatedAt: Date
    var entries: [ModProfileEntry]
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

struct SlotBackupEntry: Identifiable, Equatable {
    let url: URL
    let name: String
    let modifiedAt: Date
    let sizeBytes: Int64

    var id: String { url.path }
}

@MainActor
final class ModStore: ObservableObject {
    @Published private(set) var mods: [ModEntry] = []
    @Published private(set) var profiles: [ModProfile] = []
    @Published var activeProfileId: String? {
        didSet {
            UserDefaults.standard.set(activeProfileId, forKey: "dol.mods.activeProfileId")
        }
    }
    @Published private(set) var saves: [SaveFileEntry] = []
    @Published private(set) var slotBackups: [SlotBackupEntry] = []
    @Published private(set) var diskOverlayFileCount: Int = 0
    @Published private(set) var isExtractingOverlay: Bool = false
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
    let slotBackupsDirectoryURL: URL
    let imgOverridesDirectoryURL: URL
    let configURL: URL
    let profilesURL: URL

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
        self.slotBackupsDirectoryURL = savesDirectoryURL.appendingPathComponent("slots", isDirectory: true)
        self.imgOverridesDirectoryURL = docs.appendingPathComponent("img-overrides", isDirectory: true)
        self.configURL = docs.appendingPathComponent("mod-config.json", isDirectory: false)
        self.profilesURL = docs.appendingPathComponent("mod-profiles.json", isDirectory: false)
        self.activeProfileId = UserDefaults.standard.string(forKey: "dol.mods.activeProfileId")

        ensureDirectories()
        loadBundleMetadata()
        loadProfiles()
        refresh()
    }

    func ensureDirectories() {
        let fm = FileManager.default
        let dirs = [
            modsDirectoryURL,
            gameOverrideDirectoryURL,
            savesDirectoryURL,
            backupsDirectoryURL,
            slotBackupsDirectoryURL,
            imgOverridesDirectoryURL,
        ]
        for dir in dirs where !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    func refresh() {
        ensureDirectories()
        syncModsFromDisk()
        loadProfiles()
        refreshSaves()
        refreshSlotBackups()
        refreshGameOverrideStatus()
        refreshDiskOverlayCount()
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

    // MARK: - Mod Profiles (Feature #1)

    private func loadProfiles() {
        guard let data = try? Data(contentsOf: profilesURL),
              let decoded = try? JSONDecoder().decode([ModProfile].self, from: data) else {
            return
        }
        profiles = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persistProfiles() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(profiles) {
            try? data.write(to: profilesURL, options: .atomic)
        }
    }

    func saveCurrentAsProfile(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let entries = mods.map {
            ModProfileEntry(
                filename: $0.filename,
                enabled: $0.enabled,
                sourceCatalogId: $0.sourceCatalogId,
                sourceGitHubRepo: $0.sourceGitHubRepo
            )
        }
        if let idx = profiles.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            profiles[idx].entries = entries
            profiles[idx].updatedAt = Date()
            activeProfileId = profiles[idx].id
        } else {
            let profile = ModProfile(id: UUID().uuidString, name: trimmed, updatedAt: Date(), entries: entries)
            profiles.insert(profile, at: 0)
            activeProfileId = profile.id
        }
        persistProfiles()
        statusBanner = "Saved mod profile “\(trimmed)”"
        #if !os(macOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    /// Applies a saved profile's load order and enabled states to installed mods.
    /// Returns any profile entries whose `.mod.zip` is not yet installed locally.
    @discardableResult
    func applyProfile(_ profile: ModProfile) -> [ModProfileEntry] {
        var byFile = Dictionary(uniqueKeysWithValues: mods.map { ($0.filename, $0) })
        var ordered: [ModEntry] = []
        var missing: [ModProfileEntry] = []

        for item in profile.entries {
            if var found = byFile.removeValue(forKey: item.filename) {
                found.enabled = item.enabled
                ordered.append(found)
            } else {
                missing.append(item)
            }
        }

        // Keep any extra locally installed mods disabled at the bottom so nothing is deleted
        for remaining in mods where byFile[remaining.filename] != nil {
            var copy = remaining
            copy.enabled = false
            ordered.append(copy)
        }

        mods = ordered
        activeProfileId = profile.id
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
        #if !os(macOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif

        if missing.isEmpty {
            statusBanner = "Switched to profile “\(profile.name)” — tap Reload"
        } else {
            statusBanner = "Profile “\(profile.name)” applied (\(missing.count) mod(s) not installed)"
        }
        return missing
    }

    func deleteProfile(_ profile: ModProfile) {
        profiles.removeAll { $0.id == profile.id }
        if activeProfileId == profile.id {
            activeProfileId = nil
        }
        persistProfiles()
    }

    func exportProfileToFile(_ profile: ModProfile) -> URL? {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(profile) else { return nil }
        let safe = sanitizeFilename(profile.name, fallbackExt: "json")
        let filename = safe.lowercased().hasSuffix(".json") ? safe : "\(safe).dolprofile.json"
        let url = documentsURL.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    func importProfile(from url: URL) -> Result<ModProfile, Error> {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(ModProfile.self, from: data)
            if let idx = profiles.firstIndex(where: { $0.id == decoded.id }) {
                profiles[idx] = decoded
            } else {
                profiles.insert(decoded, at: 0)
            }
            persistProfiles()
            statusBanner = "Imported profile “\(decoded.name)”"
            return .success(decoded)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Mod Toggling, Ordering, Deletion & QA Warnings

    func toggleMod(_ filename: String, enabled: Bool) {
        guard let idx = mods.firstIndex(where: { $0.filename == filename }) else { return }
        mods[idx].enabled = enabled
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
        #if !os(macOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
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

    func missingDependencies(for mod: ModEntry) -> [ModDependency] {
        guard mod.enabled, let meta = mod.bootMetadata, !meta.dependencies.isEmpty else { return [] }
        let enabledAll = Set(mods.filter(\.enabled).map { $0.displayName.lowercased() })
        let enabledNorm = Set(mods.filter(\.enabled).map { Self.normalizeModName($0.displayName) })
        var ignoredBuiltins: Set<String> = [
            "modloader", "gameversion", "modloadergui", "sugarcube",
            "twee2", "tweereplacer", "beautify", "imageloaderhook"
        ]
        if isLyraBuild {
            ignoredBuiltins.insert("simpleframeworks")
        }
        var missing: [ModDependency] = []
        for dep in meta.dependencies {
            let depLower = dep.modName.lowercased()
            let depNorm = Self.normalizeModName(dep.modName)
            if ignoredBuiltins.contains(depNorm) || depLower.contains("modloader") || depLower.contains("dol") {
                continue
            }
            if !enabledAll.contains(depLower) && !enabledNorm.contains(depNorm) {
                missing.append(dep)
            }
        }
        return missing
    }

    func promoteModToTop(_ filename: String) {
        guard let idx = mods.firstIndex(where: { $0.filename == filename }), idx > 0 else { return }
        let entry = mods.remove(at: idx)
        mods.insert(entry, at: 0)
        persistModConfig()
        pendingReload = true
        onConfigChanged?()
    }

    static func normalizeModName(_ raw: String) -> String {
        raw.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }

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
            let enabledEarlierNorm = Set(enabledEarlier.map { Self.normalizeModName($0) })
            let enabledAll = Set(mods.filter(\.enabled).map { $0.displayName.lowercased() })
            let enabledAllNorm = Set(enabledAll.map { Self.normalizeModName($0) })
            var ignoredBuiltins: Set<String> = [
                "modloader", "gameversion", "modloadergui", "sugarcube",
                "twee2", "tweereplacer", "beautify", "imageloaderhook"
            ]
            if isLyraBuild {
                ignoredBuiltins.insert("simpleframeworks")
            }
            for dep in meta.dependencies {
                let depLower = dep.modName.lowercased()
                let depNorm = Self.normalizeModName(dep.modName)
                if ignoredBuiltins.contains(depNorm) || depLower.contains("modloader") || depLower.contains("dol") {
                    continue
                }
                if !enabledAll.contains(depLower) && !enabledAllNorm.contains(depNorm) {
                    issues.append("Requires \(dep.modName)\(dep.version.isEmpty ? "" : " (\(dep.version))")")
                } else if !enabledEarlier.contains(depLower) && !enabledEarlierNorm.contains(depNorm) {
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

    // MARK: - Auto-Unzip Disk Image Overlay (Feature #5)

    func extractModToDiskOverlay(_ mod: ModEntry, disableModAfter: Bool = true) async -> Result<ZipExtractResult, Error> {
        let zipURL = modsDirectoryURL.appendingPathComponent(mod.filename)
        let destURL = imgOverridesDirectoryURL
        isExtractingOverlay = true
        defer { isExtractingOverlay = false }

        let result: Result<ZipExtractResult, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let res = try ZipInspector.extractImageOverlay(from: zipURL, to: destURL)
                return .success(res)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let stats):
            refreshDiskOverlayCount()
            if disableModAfter && stats.extractedCount > 0 {
                toggleMod(mod.filename, enabled: false)
            }
            pendingReload = true
            statusBanner = "Extracted \(stats.extractedCount) images to Disk Overlay — tap Reload"
            #if !os(macOS)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
        case .failure(let err):
            statusBanner = "Overlay extract failed: \(err.localizedDescription)"
        }
        return result
    }

    func refreshDiskOverlayCount() {
        let dir = imgOverridesDirectoryURL
        Task.detached(priority: .utility) { [weak self] in
            var count = 0
            if let enumerator = FileManager.default.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let url as URL in enumerator {
                    if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                        count += 1
                    }
                }
            }
            await MainActor.run {
                self?.diskOverlayFileCount = count
            }
        }
    }

    func clearDiskOverlay() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: imgOverridesDirectoryURL, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        diskOverlayFileCount = 0
        pendingReload = true
        statusBanner = "Cleared disk image overlay — tap Reload"
    }

    // MARK: - Installing Mods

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
            #if !os(macOS)
            UINotificationFeedbackGenerator().notificationOccurred(bootMeta.isValidMod ? .success : .warning)
            #endif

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
        if filename.lowercased().hasSuffix(".json") {
            if case .success(let profile) = importProfile(from: sourceURL) {
                return .success(profile.name)
            }
        }

        guard filename.lowercased().hasSuffix(".zip") else {
            return .failure(NSError(domain: "DoLModStore", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Only .zip / .mod.zip mod archives or .dolprofile.json files are supported."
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

    // MARK: - Saves & Single-Slot Backups (Feature #4)

    func saveExportedData(_ data: Data, suggestedFilename: String) -> URL? {
        ensureDirectories()
        let finalName = sanitizeFilename(suggestedFilename, fallbackExt: "save")
        let destURL = savesDirectoryURL.appendingPathComponent(finalName)
        do {
            try data.write(to: destURL, options: .atomic)
            refreshSaves()
            latestExportedSaveURL = destURL
            statusBanner = "Saved to Files: saves/\(finalName)"
            #if !os(macOS)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
            return destURL
        } catch {
            statusBanner = "Failed to save file: \(error.localizedDescription)"
            return nil
        }
    }

    func saveSlotBackup(jsonString: String, label: String) -> URL? {
        ensureDirectories()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = sanitizeFilename(label, fallbackExt: "json")
        let name = "\(base)-\(formatter.string(from: Date())).slot.json"
        let dest = slotBackupsDirectoryURL.appendingPathComponent(name)
        guard let data = jsonString.data(using: .utf8) else { return nil }
        do {
            try data.write(to: dest, options: .atomic)
            refreshSlotBackups()
            statusBanner = "Backed up slot: \(name)"
            #if !os(macOS)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
            return dest
        } catch {
            statusBanner = "Slot backup failed: \(error.localizedDescription)"
            return nil
        }
    }

    func refreshSlotBackups() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? fm.contentsOfDirectory(at: slotBackupsDirectoryURL, includingPropertiesForKeys: keys)) ?? []
        slotBackups = files.compactMap { url in
            guard !url.lastPathComponent.hasPrefix("."),
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                return nil
            }
            return SlotBackupEntry(
                url: url,
                name: url.lastPathComponent,
                modifiedAt: values.contentModificationDate ?? .distantPast,
                sizeBytes: Int64(values.fileSize ?? 0)
            )
        }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    func deleteSlotBackup(_ entry: SlotBackupEntry) {
        try? FileManager.default.removeItem(at: entry.url)
        refreshSlotBackups()
    }

    @discardableResult
    func writePreSyncBackup(_ data: Data) -> Bool {
        ensureDirectories()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "pre-sync-\(formatter.string(from: Date())).json"
        let dest = backupsDirectoryURL.appendingPathComponent(name)
        do { try data.write(to: dest, options: .atomic) } catch { return false }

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
        return true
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
