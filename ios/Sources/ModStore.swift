import Foundation
import SwiftUI

struct ModEntry: Identifiable, Codable, Equatable {
    let filename: String
    var enabled: Bool

    var id: String { filename }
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

    let documentsURL: URL
    let modsDirectoryURL: URL
    let gameOverrideDirectoryURL: URL
    let savesDirectoryURL: URL
    let imgOverridesDirectoryURL: URL
    private let configURL: URL

    var bundledGameDirectoryURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("GameBundle", isDirectory: true)
    }

    init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())

        self.documentsURL = docs
        self.modsDirectoryURL = docs.appendingPathComponent("mods", isDirectory: true)
        self.gameOverrideDirectoryURL = docs.appendingPathComponent("game", isDirectory: true)
        self.savesDirectoryURL = docs.appendingPathComponent("saves", isDirectory: true)
        self.imgOverridesDirectoryURL = docs.appendingPathComponent("img-overrides", isDirectory: true)
        self.configURL = docs.appendingPathComponent("mod-config.json", isDirectory: false)

        ensureDirectories()
        loadBundleMetadata()
        refresh()
    }

    func ensureDirectories() {
        let fm = FileManager.default
        for dir in [modsDirectoryURL, gameOverrideDirectoryURL, savesDirectoryURL, imgOverridesDirectoryURL] {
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

        let existing = Set(savedEntries.map(\.filename))
        for name in zipNames where !existing.contains(name) {
            savedEntries.append(ModEntry(filename: name, enabled: true))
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
    }

    func moveMods(from offsets: IndexSet, to destination: Int) {
        mods.move(fromOffsets: offsets, toOffset: destination)
        persistModConfig()
        pendingReload = true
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

        let destURL = modsDirectoryURL.appendingPathComponent(filename)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.copyItem(at: sourceURL, to: destURL)
            syncModsFromDisk()
            pendingReload = true
            statusBanner = "Imported mod: \(filename)"
            return .success(filename)
        } catch {
            return .failure(error)
        }
    }

    func saveExportedData(_ data: Data, suggestedFilename: String) -> URL? {
        ensureDirectories()
        let sanitized = suggestedFilename
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = sanitized.isEmpty ? "dol-save-\(Int(Date().timeIntervalSince1970)).save" : sanitized
        let destURL = savesDirectoryURL.appendingPathComponent(finalName)
        do {
            try data.write(to: destURL, options: .atomic)
            refreshSaves()
            statusBanner = "Saved to Files: saves/\(finalName)"
            return destURL
        } catch {
            statusBanner = "Failed to save file: \(error.localizedDescription)"
            return nil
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
