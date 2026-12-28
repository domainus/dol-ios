import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct CloudSyncEnvelope: Codable {
    let schemaVersion: Int
    let bundleIdentifier: String
    let deviceId: String
    let deviceName: String
    let updatedAt: TimeInterval
    let payloadJSON: String
}

struct CloudRemoteSummary: Equatable {
    let deviceId: String
    let deviceName: String
    let updatedAt: Date
    let sizeBytes: Int
}

/// Zero-entitlement iCloud Drive save sync manager.
///
/// Free AltStore / SideStore Apple IDs cannot sign CloudKit/Ubiquity entitlements, so this manager uses
/// an iOS Security-Scoped Bookmark to any folder the user picks in iCloud Drive (via the native Files folder picker),
/// coordinated with `NSFileCoordinator` + `startDownloadingUbiquitousItem(at:)`.
/// If the app is built with a paid Apple Developer iCloud container entitlement, it also detects that automatically.
enum CloudSyncTargetMode: String {
    case file = "file"
    case folder = "folder"
}

@MainActor
final class CloudSyncManager: ObservableObject {
    @Published private(set) var folderName: String?
    @Published private(set) var targetMode: CloudSyncTargetMode = .file
    @Published private(set) var isConfigured: Bool = false
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastStatusMessage: String = "Not connected"
    @Published private(set) var remoteSummary: CloudRemoteSummary?
    @Published var pendingRemoteUpdate: CloudRemoteSummary?
    @Published var autoSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoSyncEnabled, forKey: Keys.autoSync)
        }
    }
    @Published var syncModsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(syncModsEnabled, forKey: Keys.syncMods)
        }
    }
    @Published private(set) var lastModSyncSummary: String?

    private enum Keys {
        static let bookmark = "dol.cloudSync.folderBookmark"
        static let folderName = "dol.cloudSync.folderName"
        static let targetMode = "dol.cloudSync.targetMode"
        static let deviceId = "dol.cloudSync.deviceId"
        static let lastLocalPush = "dol.cloudSync.lastLocalPush"
        static let autoSync = "dol.cloudSync.autoSync"
        static let syncMods = "dol.cloudSync.syncMods"
    }

    let deviceId: String
    let deviceName: String
    private let bundleId: String

    private var snapshotFilename: String {
        let safeBundle = bundleId.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return "dol-cloud-sync-\(safeBundle).json"
    }

    init() {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: Keys.deviceId), !existing.isEmpty {
            self.deviceId = existing
        } else {
            let fresh = UUID().uuidString
            defaults.set(fresh, forKey: Keys.deviceId)
            self.deviceId = fresh
        }
        #if os(macOS)
        self.deviceName = Host.current().localizedName ?? "Mac"
        #else
        self.deviceName = UIDevice.current.name
        #endif
        self.bundleId = Bundle.main.bundleIdentifier ?? "com.domainus.dol"
        self.autoSyncEnabled = defaults.object(forKey: Keys.autoSync) as? Bool ?? true
        self.syncModsEnabled = defaults.object(forKey: Keys.syncMods) as? Bool ?? true

        if let savedName = defaults.string(forKey: Keys.folderName),
           defaults.data(forKey: Keys.bookmark) != nil {
            self.folderName = savedName
            self.targetMode = CloudSyncTargetMode(rawValue: defaults.string(forKey: Keys.targetMode) ?? "") ?? .folder
            self.isConfigured = true
            self.lastStatusMessage = "Linked to \(savedName)"
        } else if let ubiquityURL = Self.nativeUbiquityFolder() {
            self.folderName = "iCloud Container (\(ubiquityURL.lastPathComponent))"
            self.targetMode = .folder
            self.isConfigured = true
            self.lastStatusMessage = "Using native iCloud container"
        }
    }

    private static func nativeUbiquityFolder() -> URL? {
        guard let root = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
            return nil
        }
        return root.appendingPathComponent("Documents", isDirectory: true)
    }

    /// Creates a temporary seed `DoL-iCloud-Sync.json` file to hand to `UIDocumentPickerViewController(forExporting:asCopy:false)`.
    func createSeedSyncFile(initialPayloadJSON: String?) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
        let seedName = bundleId.lowercased().contains("lyra") ? "DoL-Lyra-iCloud-Sync.json" : "DoL-iCloud-Sync.json"
        let seedURL = tempDir.appendingPathComponent(seedName)
        let envelope = CloudSyncEnvelope(
            schemaVersion: 1,
            bundleIdentifier: bundleId,
            deviceId: deviceId,
            deviceName: deviceName,
            updatedAt: Date().timeIntervalSince1970,
            payloadJSON: initialPayloadJSON ?? "{\"localStorage\":{},\"indexedDB\":{}}"
        )
        guard let encoded = try? JSONEncoder().encode(envelope) else { return nil }
        do {
            try? FileManager.default.removeItem(at: seedURL)
            try encoded.write(to: seedURL, options: .atomic)
            return seedURL
        } catch {
            return nil
        }
    }

    private func makeBookmark(for url: URL) throws -> Data {
        #if os(macOS) || targetEnvironment(macCatalyst)
        return try url.bookmarkData(options: .withSecurityScope)
        #else
        if let minimal = try? url.bookmarkData(options: .minimalBookmark) { return minimal }
        return try url.bookmarkData(options: [])
        #endif
    }

    #if os(macOS) || targetEnvironment(macCatalyst)
    private let bookmarkResolution: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private let bookmarkResolution: URL.BookmarkResolutionOptions = []
    #endif

    func setSyncTarget(url: URL, mode: CloudSyncTargetMode) -> Result<Void, Error> {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let bookmark = try makeBookmark(for: url)
            UserDefaults.standard.removeObject(forKey: Keys.lastLocalPush)
            pendingRemoteUpdate = nil
            remoteSummary = nil
            UserDefaults.standard.set(bookmark, forKey: Keys.bookmark)
            UserDefaults.standard.set(url.lastPathComponent, forKey: Keys.folderName)
            UserDefaults.standard.set(mode.rawValue, forKey: Keys.targetMode)
            folderName = url.lastPathComponent
            targetMode = mode
            isConfigured = true
            let kindLabel = mode == .file ? "iCloud sync file" : "iCloud Drive folder"
            lastStatusMessage = "Linked to \(kindLabel) “\(url.lastPathComponent)”"
            #if !os(macOS)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
            return .success(())
        } catch {
            lastStatusMessage = "Could not link target: \(error.localizedDescription)"
            return .failure(error)
        }
    }

    func setSyncFolder(url: URL) -> Result<Void, Error> {
        setSyncTarget(url: url, mode: .folder)
    }

    func unlinkFolder() {
        UserDefaults.standard.removeObject(forKey: Keys.bookmark)
        UserDefaults.standard.removeObject(forKey: Keys.folderName)
        UserDefaults.standard.removeObject(forKey: Keys.targetMode)
        folderName = nil
        isConfigured = false
        remoteSummary = nil
        pendingRemoteUpdate = nil
        lastModSyncSummary = nil
        lastStatusMessage = "Unlinked"
    }

    private func resolveSyncTarget() -> (url: URL, mode: CloudSyncTargetMode, needsStopAccess: Bool)? {
        if let data = UserDefaults.standard.data(forKey: Keys.bookmark) {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: bookmarkResolution,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                let accessed = url.startAccessingSecurityScopedResource()
                if isStale, accessed,
                   let refreshed = try? makeBookmark(for: url) {
                    UserDefaults.standard.set(refreshed, forKey: Keys.bookmark)
                }
                return (url, targetMode, accessed)
            }
        }
        if let ubiquity = Self.nativeUbiquityFolder() {
            return (ubiquity, .folder, false)
        }
        return nil
    }

    private nonisolated static func snapshotURL(for base: URL, mode: CloudSyncTargetMode, filename: String) -> URL {
        mode == .file ? base : base.appendingPathComponent(filename)
    }

    /// Mirrors an exported `.save` file into `<SyncFolder>/exports/<filename>` (folder mode only).
    func mirrorExportedSave(fileURL: URL) {
        guard isConfigured, targetMode == .folder, let resolved = resolveSyncTarget() else { return }
        let filename = fileURL.lastPathComponent
        guard let data = try? Data(contentsOf: fileURL) else { return }

        Task.detached(priority: .utility) {
            defer {
                if resolved.needsStopAccess {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }
            let exportsDir = resolved.url.appendingPathComponent("exports", isDirectory: true)
            let destURL = exportsDir.appendingPathComponent(filename)
            let coordinator = NSFileCoordinator()
            var coordError: NSError?
            coordinator.coordinate(writingItemAt: destURL, options: .forReplacing, error: &coordError) { target in
                try? FileManager.default.createDirectory(at: exportsDir, withIntermediateDirectories: true)
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    /// Reads remote snapshot metadata (triggering iCloud Drive download if needed) without modifying local saves.
    func checkRemoteSnapshot() async {
        guard isConfigured, let resolved = resolveSyncTarget() else { return }
        let filename = snapshotFilename
        let myDeviceId = deviceId
        let lastPush = UserDefaults.standard.double(forKey: Keys.lastLocalPush)

        isSyncing = true
        defer { isSyncing = false }

        let result: Result<CloudRemoteSummary?, Error> = await Task.detached(priority: .utility) {
            defer {
                if resolved.needsStopAccess {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }
            let snapshotURL = Self.snapshotURL(for: resolved.url, mode: resolved.mode, filename: filename)
            try? FileManager.default.startDownloadingUbiquitousItem(at: snapshotURL)

            let coordinator = NSFileCoordinator()
            var coordError: NSError?
            var readData: Data?
            var readError: Error?
            coordinator.coordinate(readingItemAt: snapshotURL, options: [], error: &coordError) { url in
                guard FileManager.default.fileExists(atPath: url.path) else { return }
                do {
                    readData = try Data(contentsOf: url)
                } catch {
                    readError = error
                }
            }
            if let coordError { return .failure(coordError) }
            if let readError { return .failure(readError) }
            guard let data = readData else { return .success(nil) }
            do {
                let env = try JSONDecoder().decode(CloudSyncEnvelope.self, from: data)
                return .success(CloudRemoteSummary(
                    deviceId: env.deviceId,
                    deviceName: env.deviceName,
                    updatedAt: Date(timeIntervalSince1970: env.updatedAt),
                    sizeBytes: data.count
                ))
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let summary):
            remoteSummary = summary
            if let summary {
                if summary.deviceId != myDeviceId && summary.updatedAt.timeIntervalSince1970 > lastPush + 2 {
                    pendingRemoteUpdate = summary
                    lastStatusMessage = "Newer save available from \(summary.deviceName)"
                } else {
                    lastStatusMessage = "Up to date (\(summary.updatedAt.formatted(date: .abbreviated, time: .shortened)))"
                }
            } else {
                lastStatusMessage = "Ready — no cloud snapshot yet"
            }
        case .failure(let err):
            lastStatusMessage = "Sync check failed: \(err.localizedDescription)"
        }
    }

    /// Uploads the exported SugarCube WebView state JSON to the linked iCloud Drive file or folder.
    /// When `force == false` (background auto-sync), checks for a newer snapshot from another device first
    /// to prevent silent overwrites.
    func pushSnapshot(payloadJSON: String, force: Bool = false) async -> Bool {
        guard isConfigured else {
            lastStatusMessage = "Link an iCloud sync file or folder first"
            return false
        }

        if !force && !Self.payloadContainsSaveData(payloadJSON) {
            lastStatusMessage = "Skipped push: no local save data found yet"
            return false
        }

        let now = Date().timeIntervalSince1970
        let envelope = CloudSyncEnvelope(
            schemaVersion: 1,
            bundleIdentifier: bundleId,
            deviceId: deviceId,
            deviceName: deviceName,
            updatedAt: now,
            payloadJSON: payloadJSON
        )

        guard let encoded = try? JSONEncoder().encode(envelope) else {
            lastStatusMessage = "Failed to encode cloud snapshot"
            return false
        }

        guard let resolved = resolveSyncTarget() else {
            lastStatusMessage = "Link an iCloud sync file or folder first"
            return false
        }

        isSyncing = true
        defer { isSyncing = false }

        let filename = snapshotFilename
        let myDeviceId = deviceId
        let lastPush = UserDefaults.standard.double(forKey: Keys.lastLocalPush)

        enum PushOutcome {
            case pushed(Int)
            case remoteNewer(CloudRemoteSummary)
            case failed(Error)
        }

        let writeResult: PushOutcome = await Task.detached(priority: .utility) {
            defer {
                if resolved.needsStopAccess {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }
            let snapshotURL = Self.snapshotURL(for: resolved.url, mode: resolved.mode, filename: filename)
            let coordinator = NSFileCoordinator()

            // Conflict guard on automatic pushes: don't clobber a newer save from another device
            if !force {
                var readCoordErr: NSError?
                var existingData: Data?
                coordinator.coordinate(readingItemAt: snapshotURL, options: [], error: &readCoordErr) { url in
                    if FileManager.default.fileExists(atPath: url.path) {
                        existingData = try? Data(contentsOf: url)
                    }
                }
                if let existingData,
                   let remoteEnv = try? JSONDecoder().decode(CloudSyncEnvelope.self, from: existingData),
                   remoteEnv.deviceId != myDeviceId,
                   remoteEnv.updatedAt > lastPush + 2 {
                    return .remoteNewer(CloudRemoteSummary(
                        deviceId: remoteEnv.deviceId,
                        deviceName: remoteEnv.deviceName,
                        updatedAt: Date(timeIntervalSince1970: remoteEnv.updatedAt),
                        sizeBytes: existingData.count
                    ))
                }
            }

            var coordError: NSError?
            var writeError: Error?
            coordinator.coordinate(writingItemAt: snapshotURL, options: .forReplacing, error: &coordError) { target in
                do {
                    try encoded.write(to: target, options: .atomic)
                } catch {
                    writeError = error
                }
            }
            if let coordError { return .failed(coordError) }
            if let writeError { return .failed(writeError) }
            return .pushed(encoded.count)
        }.value

        switch writeResult {
        case .pushed(let bytes):
            UserDefaults.standard.set(now, forKey: Keys.lastLocalPush)
            lastSyncedAt = Date(timeIntervalSince1970: now)
            remoteSummary = CloudRemoteSummary(
                deviceId: deviceId,
                deviceName: deviceName,
                updatedAt: Date(timeIntervalSince1970: now),
                sizeBytes: bytes
            )
            pendingRemoteUpdate = nil
            lastStatusMessage = "Synced to iCloud Drive (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))"
            return true
        case .remoteNewer(let summary):
            remoteSummary = summary
            pendingRemoteUpdate = summary
            lastStatusMessage = "Skipped auto-push: newer save on \(summary.deviceName)"
            return false
        case .failed(let err):
            lastStatusMessage = "Push failed: \(err.localizedDescription)"
            return false
        }
    }

    /// Downloads the remote snapshot JSON payload so the WebView can restore IndexedDB + localStorage.
    func pullSnapshotPayload() async -> Result<CloudSyncEnvelope, Error> {
        guard isConfigured, let resolved = resolveSyncTarget() else {
            return .failure(NSError(domain: "DoLCloudSync", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No iCloud sync file or folder is linked."
            ]))
        }

        isSyncing = true
        defer { isSyncing = false }

        let filename = snapshotFilename
        let readResult: Result<CloudSyncEnvelope, Error> = await Task.detached(priority: .utility) {
            defer {
                if resolved.needsStopAccess {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }
            let snapshotURL = Self.snapshotURL(for: resolved.url, mode: resolved.mode, filename: filename)
            try? FileManager.default.startDownloadingUbiquitousItem(at: snapshotURL)

            let coordinator = NSFileCoordinator()
            var coordError: NSError?
            var data: Data?
            var readErr: Error?
            coordinator.coordinate(readingItemAt: snapshotURL, options: [], error: &coordError) { url in
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    readErr = error
                }
            }
            if let coordError { return .failure(coordError) }
            if let readErr { return .failure(readErr) }
            guard let data else {
                return .failure(NSError(domain: "DoLCloudSync", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "No cloud save snapshot found."
                ]))
            }
            do {
                let env = try JSONDecoder().decode(CloudSyncEnvelope.self, from: data)
                return .success(env)
            } catch {
                return .failure(error)
            }
        }.value

        if case .failure(let err) = readResult {
            lastStatusMessage = "Restore failed: \(err.localizedDescription)"
        }
        return readResult
    }

    // A failed WebKit import must leave the remote conflict guard in place.
    func didRestore(_ env: CloudSyncEnvelope) {
        UserDefaults.standard.set(env.updatedAt, forKey: Keys.lastLocalPush)
        lastSyncedAt = Date()
        pendingRemoteUpdate = nil
        remoteSummary = CloudRemoteSummary(
            deviceId: env.deviceId,
            deviceName: env.deviceName,
            updatedAt: Date(timeIntervalSince1970: env.updatedAt),
            sizeBytes: env.payloadJSON.utf8.count
        )
        lastStatusMessage = "Restored save from \(env.deviceName)"
    }

    /// Mirrors local mods, `mod-config.json`, and `mod-profiles.json` bidirectionally with `<SyncFolder>/mods/` (folder mode).
    func syncMods(with modStore: ModStore) async {
        guard isConfigured else {
            lastModSyncSummary = "Link an iCloud Drive sync target first"
            return
        }
        guard targetMode == .folder else {
            lastModSyncSummary = "Single-file iCloud mode syncs saves (link a folder or export Mod Profiles to sync mods)"
            return
        }
        guard let resolved = resolveSyncTarget() else {
            lastModSyncSummary = "Could not resolve linked folder"
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let localModsDir = modStore.modsDirectoryURL
        let localConfigURL = modStore.configURL
        let localProfilesURL = modStore.profilesURL

        let result: Result<(uploaded: Int, downloaded: Int), Error> = await Task.detached(priority: .utility) {
            defer {
                if resolved.needsStopAccess {
                    resolved.url.stopAccessingSecurityScopedResource()
                }
            }
            let fm = FileManager.default
            let remoteModsDir = resolved.url.appendingPathComponent("mods", isDirectory: true)
            let remoteConfigURL = resolved.url.appendingPathComponent("mod-config.json")
            let remoteProfilesURL = resolved.url.appendingPathComponent("mod-profiles.json")

            var uploaded = 0
            var downloaded = 0
            let coordinator = NSFileCoordinator()
            var coordError: NSError?
            var opError: Error?

            coordinator.coordinate(writingItemAt: remoteModsDir, options: .forMerging, error: &coordError) { dir in
                do {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)

                    let localZips = ((try? fm.contentsOfDirectory(at: localModsDir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                        .filter { $0.pathExtension.lowercased() == "zip" && !$0.lastPathComponent.hasPrefix(".") }
                    let remoteZips = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                        .filter { $0.pathExtension.lowercased() == "zip" && !$0.lastPathComponent.hasPrefix(".") }

                    let localMap = Dictionary(uniqueKeysWithValues: localZips.map { ($0.lastPathComponent, $0) })
                    let remoteMap = Dictionary(uniqueKeysWithValues: remoteZips.map { ($0.lastPathComponent, $0) })

                    // 1. Upload local mods not yet in iCloud (or differing in size)
                    for (name, localURL) in localMap {
                        let remoteTarget = dir.appendingPathComponent(name)
                        let localSize = (try? localURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
                        let remoteSize = (try? remoteTarget.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -2
                        if remoteMap[name] == nil || localSize != remoteSize {
                            let data = try Data(contentsOf: localURL)
                            try data.write(to: remoteTarget, options: .atomic)
                            uploaded += 1
                        }
                    }

                    // 2. Download remote mods added on another device
                    for (name, remoteURL) in remoteMap where localMap[name] == nil {
                        try? fm.startDownloadingUbiquitousItem(at: remoteURL)
                        if let data = try? Data(contentsOf: remoteURL), !data.isEmpty {
                            let localTarget = localModsDir.appendingPathComponent(name)
                            try data.write(to: localTarget, options: .atomic)
                            downloaded += 1
                        }
                    }

                    // 3. Sync mod-config.json & mod-profiles.json (prefer newer modification date)
                    for (localMeta, remoteMeta) in [(localConfigURL, remoteConfigURL), (localProfilesURL, remoteProfilesURL)] {
                        try? fm.startDownloadingUbiquitousItem(at: remoteMeta)
                        let localDate = (try? localMeta.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        let remoteDate = (try? remoteMeta.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        if let rDate = remoteDate, (localDate == nil || rDate > localDate!) {
                            if let data = try? Data(contentsOf: remoteMeta), !data.isEmpty {
                                try? data.write(to: localMeta, options: .atomic)
                            }
                        } else if localDate != nil, let data = try? Data(contentsOf: localMeta), !data.isEmpty {
                            try? data.write(to: remoteMeta, options: .atomic)
                        }
                    }
                } catch {
                    opError = error
                }
            }

            if let coordError { return .failure(coordError) }
            if let opError { return .failure(opError) }
            return .success((uploaded, downloaded))
        }.value

        switch result {
        case .success(let counts):
            modStore.refresh()
            if counts.downloaded > 0 {
                modStore.pendingReload = true
            }
            if counts.uploaded == 0 && counts.downloaded == 0 {
                lastModSyncSummary = "Mods & profiles are up to date"
            } else {
                lastModSyncSummary = "Mods synced: ↑\(counts.uploaded) uploaded, ↓\(counts.downloaded) downloaded"
                modStore.statusBanner = lastModSyncSummary
            }
        case .failure(let err):
            lastModSyncSummary = "Mod sync failed: \(err.localizedDescription)"
        }
    }

    private static func payloadContainsSaveData(_ payloadJSON: String) -> Bool {
        guard let data = payloadJSON.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        if let ls = root["localStorage"] as? [String: Any], !ls.isEmpty {
            return true
        }
        if let idb = root["indexedDB"] as? [String: Any] {
            for (_, dbVal) in idb {
                if let dbObj = dbVal as? [String: Any],
                   let stores = dbObj["stores"] as? [String: Any] {
                    for (_, storeVal) in stores {
                        if let storeObj = storeVal as? [String: Any],
                           let records = storeObj["records"] as? [Any],
                           !records.isEmpty {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }
}
