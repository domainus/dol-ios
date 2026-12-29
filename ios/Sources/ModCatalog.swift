import Foundation
import SwiftUI

struct CatalogDocument: Codable {
    let schemaVersion: Int
    let updatedAt: String?
    let mods: [CatalogModItem]
}

struct CatalogModItem: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let author: String
    let category: String
    let languages: [String]
    let summary: String
    let githubRepo: String?
    let assetRegex: String?
    let directURL: String?
    let homepageURL: String?
    let recommendedFor: String?

    var supportsEnglish: Bool {
        languages.contains { $0.lowercased() == "en" }
    }
}

struct GitHubReleaseAsset: Identifiable, Codable, Equatable {
    let name: String
    let size: Int64
    let browser_download_url: String

    var id: String { name }
}

struct GitHubReleaseInfo: Codable {
    let tag_name: String
    let name: String?
    let html_url: String?
    let published_at: String?
    let body: String?
    let assets: [GitHubReleaseAsset]
}

struct GitHubLicenseInfo: Codable {
    let spdx_id: String?
}

struct GitHubRepoInfo: Codable {
    let full_name: String?
    let description: String?
    let stargazers_count: Int?
    let default_branch: String?
    let pushed_at: String?
    let html_url: String?
    let license: GitHubLicenseInfo?
}

struct ModRichDetails {
    let repoInfo: GitHubRepoInfo?
    let release: GitHubReleaseInfo?
    let readmeMarkdown: String?
    let cleanedReadme: String
    let screenshotURLs: [URL]
    let matchedAssetName: String?
    let fetchedAt: Date
}

struct AppUpdateInfo: Equatable {
    let currentVersion: String
    let latestVersion: String
    let downloadURL: String
    let releasePageURL: String
}

private struct AltStoreSourcePreview: Codable {
    struct AppEntry: Codable {
        struct VersionEntry: Codable {
            let version: String
            let downloadURL: String
        }
        let bundleIdentifier: String
        let versions: [VersionEntry]
    }
    let apps: [AppEntry]
}

struct ModUpdateCandidate: Identifiable, Equatable {
    let filename: String
    let modName: String
    let githubRepo: String
    let catalogId: String?
    let currentTag: String
    let latestTag: String
    let releaseNotes: String
    let assetName: String
    let downloadURL: String

    var id: String { filename }
}

@MainActor
final class ModCatalogService: ObservableObject {
    static let defaultCatalogURL = "https://raw.githubusercontent.com/domainus/dol-ios/main/catalog/mods.json"
    static let altStoreSourceURL = "https://raw.githubusercontent.com/domainus/dol-ios/main/altstore/source.json"
    private static let customCatalogKey = "dol.catalog.customURL"
    private nonisolated static let userAgent = "OpenAI File Downloader, XaiImageApiFetch/1.0"

    @Published private(set) var items: [CatalogModItem] = ModCatalogService.loadBundledCatalog()
    @Published private(set) var isLoadingCatalog: Bool = false
    @Published private(set) var isCheckingUpdates: Bool = false
    @Published private(set) var availableUpdates: [ModUpdateCandidate] = []
    @Published private(set) var availableAppUpdate: AppUpdateInfo?
    @Published private(set) var installingIds: Set<String> = []
    @Published private(set) var latestTagsByRepo: [String: String] = [:]
    @Published var catalogError: String?
    private var detailsCache: [String: ModRichDetails] = [:]
    private var hasFetchedRemote = false
    private var hasCheckedAppUpdate = false
    @Published var customCatalogURL: String {
        didSet {
            UserDefaults.standard.set(customCatalogURL, forKey: Self.customCatalogKey)
        }
    }

    init() {
        self.customCatalogURL = UserDefaults.standard.string(forKey: Self.customCatalogKey) ?? ""
    }

    func fetchCatalogIfNeeded() async {
        guard !hasFetchedRemote, !isLoadingCatalog else { return }
        await fetchCatalog()
    }

    func checkAppUpdateIfNeeded() async {
        guard !hasCheckedAppUpdate else { return }
        hasCheckedAppUpdate = true
        await checkAppUpdate()
    }

    func checkAppUpdate() async {
        guard let url = URL(string: Self.altStoreSourceURL) else { return }
        let currentBundle = Bundle.main.bundleIdentifier ?? "com.domainus.dol"
        let currentVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let source = try? JSONDecoder().decode(AltStoreSourcePreview.self, from: data),
              let app = source.apps.first(where: { $0.bundleIdentifier == currentBundle }),
              let latest = app.versions.first else {
            return
        }

        if Self.isVersionNewer(latest.version, than: currentVersion) {
            availableAppUpdate = AppUpdateInfo(
                currentVersion: currentVersion,
                latestVersion: latest.version,
                downloadURL: latest.downloadURL,
                releasePageURL: "https://github.com/domainus/dol-ios/releases"
            )
        } else {
            availableAppUpdate = nil
        }
    }

    private static func isVersionNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(a.count, b.count)
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    /// Finds a catalog mod matching a `boot.json` dependency name (e.g. "Simple Frameworks", "BeautySelectorAddon").
    func findCatalogMatch(forDependencyName depName: String) -> CatalogModItem? {
        let norm = ModStore.normalizeModName(depName)
        guard !norm.isEmpty else { return nil }
        return items.first { item in
            let idNorm = ModStore.normalizeModName(item.id)
            let nameNorm = ModStore.normalizeModName(item.name)
            let repoNorm = ModStore.normalizeModName(item.githubRepo?.split(separator: "/").last.map(String.init) ?? "")
            return idNorm == norm || nameNorm == norm || repoNorm == norm
                || nameNorm.contains(norm) || norm.contains(idNorm)
        }
    }

    func fetchCatalog() async {
        isLoadingCatalog = true
        catalogError = nil
        defer { isLoadingCatalog = false }

        let urlString = customCatalogURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultCatalogURL
            : customCatalogURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: urlString) else {
            catalogError = "Invalid catalog URL."
            return
        }

        do {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(domain: "DoLCatalog", code: http.statusCode, userInfo: [
                    NSLocalizedDescriptionKey: "Catalog returned HTTP \(http.statusCode)"
                ])
            }
            let decoded = try JSONDecoder().decode(CatalogDocument.self, from: data)
            if !decoded.mods.isEmpty {
                items = decoded.mods
                hasFetchedRemote = true
            }
        } catch {
            // Keep bundled fallback catalog usable offline
            catalogError = "Using offline catalog (\(error.localizedDescription))"
        }
    }

    func fetchLatestRelease(repo: String) async throws -> GitHubReleaseInfo {
        let cleaned = Self.normalizeGitHubRepo(repo)
        guard let url = URL(string: "https://api.github.com/repos/\(cleaned)/releases/latest") else {
            throw NSError(domain: "DoLCatalog", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid GitHub repository: \(repo)"
            ])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DoLCatalog", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "GitHub API returned HTTP \(http.statusCode) for \(cleaned)"
            ])
        }
        let info = try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
        latestTagsByRepo[cleaned.lowercased()] = info.tag_name
        return info
    }

    func cachedDetails(for item: CatalogModItem) -> ModRichDetails? {
        detailsCache[item.id]
    }

    /// Fetches rich mod metadata, latest GitHub release notes/assets, README markdown, and screenshot URLs in parallel.
    func fetchModDetails(for item: CatalogModItem, forceRefresh: Bool = false) async -> ModRichDetails {
        if !forceRefresh, let cached = detailsCache[item.id] {
            return cached
        }

        guard let rawRepo = item.githubRepo, !rawRepo.isEmpty else {
            let minimal = ModRichDetails(
                repoInfo: nil,
                release: nil,
                readmeMarkdown: nil,
                cleanedReadme: item.summary,
                screenshotURLs: [],
                matchedAssetName: nil,
                fetchedAt: Date()
            )
            detailsCache[item.id] = minimal
            return minimal
        }

        let repo = Self.normalizeGitHubRepo(rawRepo)

        async let repoTask: GitHubRepoInfo? = try? Self.fetchRepoInfoStatic(repo: repo)
        async let releaseTask: GitHubReleaseInfo? = try? Self.fetchLatestReleaseStatic(repo: repo)
        async let readmeTask: String? = try? Self.fetchReadmeStatic(repo: repo)

        let repoInfo = await repoTask
        let release = await releaseTask
        let readme = await readmeTask

        if let tag = release?.tag_name {
            latestTagsByRepo[repo.lowercased()] = tag
        }

        let branch = repoInfo?.default_branch ?? "HEAD"
        let combinedMarkdown = [readme ?? "", release?.body ?? ""].joined(separator: "\n\n")
        let screenshots = Self.extractScreenshotURLs(from: combinedMarkdown, repo: repo, defaultBranch: branch)
        let cleaned = Self.cleanReadmeForDisplay(readme ?? "")

        var matchedAssetName: String?
        if let release {
            let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
            if let pattern = item.assetRegex, !pattern.isEmpty,
               let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let matched = zips.first(where: { asset in
                   let range = NSRange(asset.name.startIndex..., in: asset.name)
                   return regex.firstMatch(in: asset.name, range: range) != nil
               }) {
                matchedAssetName = matched.name
            } else {
                matchedAssetName = (zips.first(where: { $0.name.lowercased().hasSuffix(".mod.zip") }) ?? zips.first)?.name
            }
        }

        let details = ModRichDetails(
            repoInfo: repoInfo,
            release: release,
            readmeMarkdown: readme,
            cleanedReadme: cleaned,
            screenshotURLs: screenshots,
            matchedAssetName: matchedAssetName,
            fetchedAt: Date()
        )
        detailsCache[item.id] = details
        return details
    }

    private nonisolated static func fetchRepoInfoStatic(repo: String) async throws -> GitHubRepoInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)") else {
            throw NSError(domain: "DoLCatalog", code: 10)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DoLCatalog", code: http.statusCode)
        }
        return try JSONDecoder().decode(GitHubRepoInfo.self, from: data)
    }

    private nonisolated static func fetchReadmeStatic(repo: String) async throws -> String {
        // Try raw.githubusercontent.com first (no GitHub API 60 req/hr quota)
        if let rawURL = URL(string: "https://raw.githubusercontent.com/\(repo)/HEAD/README.md") {
            var rawReq = URLRequest(url: rawURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            rawReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: rawReq),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let text = String(data: data, encoding: .utf8),
               !text.isEmpty {
                return text
            }
        }

        // Fallback to GitHub README API (handles lowercase readme.md, README_EN.md, etc.)
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/readme") else {
            throw NSError(domain: "DoLCatalog", code: 11)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DoLCatalog", code: http.statusCode)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private nonisolated static func extractScreenshotURLs(from markdown: String, repo: String, defaultBranch: String) -> [URL] {
        guard !markdown.isEmpty else { return [] }
        let pattern = #"!\[[^\]]*\]\(([^)\s]+)|<img[^>]+src=["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let ns = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
        let blockedSubstrings = [
            "shields.io", "badgen.net", "badge", "ko-fi.com", "buymeacoffee",
            "patreon", "stargazers", "visitor", "komarev", "hits.seeyoufarm",
            "travis-ci", "codecov", "workflow", "/avatar/", "gravatar"
        ]

        var seen = Set<String>()
        var results: [URL] = []

        for m in matches {
            let r1 = m.range(at: 1)
            let r2 = m.range(at: 2)
            let raw: String
            if r1.location != NSNotFound {
                raw = ns.substring(with: r1)
            } else if r2.location != NSNotFound {
                raw = ns.substring(with: r2)
            } else {
                continue
            }

            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"' "))
            guard !trimmed.isEmpty, !trimmed.hasPrefix("data:") else { continue }
            let lower = trimmed.lowercased()
            if blockedSubstrings.contains(where: { lower.contains($0) }) { continue }
            if lower.hasSuffix(".svg") && !lower.contains("screenshot") { continue }

            var resolvedString = trimmed
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                // Rewrite GitHub /blob/<branch>/ links to raw.githubusercontent.com so AsyncImage receives raw image bytes
                if let blobRange = resolvedString.range(of: "https://github.com/"),
                   resolvedString.contains("/blob/") {
                    resolvedString = resolvedString
                        .replacingOccurrences(of: "https://github.com/", with: "https://raw.githubusercontent.com/", range: blobRange)
                        .replacingOccurrences(of: "/blob/", with: "/")
                }
            } else {
                let cleanRel = trimmed
                    .replacingOccurrences(of: "^\\./+", with: "", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let encoded = cleanRel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanRel
                resolvedString = "https://raw.githubusercontent.com/\(repo)/\(defaultBranch)/\(encoded)"
            }

            if !seen.contains(resolvedString), let url = URL(string: resolvedString) {
                seen.insert(resolvedString)
                results.append(url)
                if results.count >= 12 { break }
            }
        }
        return results
    }

    private nonisolated static func cleanReadmeForDisplay(_ markdown: String) -> String {
        guard !markdown.isEmpty else { return "" }
        var text = markdown
        // Strip HTML comments
        text = text.replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
        // Strip inline markdown images (already displayed in the screenshots carousel)
        text = text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]+\)"#, with: "", options: .regularExpression)
        // Strip raw HTML tags while preserving inner text
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        // Collapse 3+ consecutive newlines
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Queries GitHub Releases in parallel for every installed mod with a known GitHub source.
    func checkAllModUpdates(for mods: [ModEntry]) async {
        let trackable = mods.filter { ($0.sourceGitHubRepo?.isEmpty == false) }
        guard !trackable.isEmpty else {
            availableUpdates = []
            return
        }

        isCheckingUpdates = true
        defer { isCheckingUpdates = false }

        let catalogSnapshot = items
        var found: [ModUpdateCandidate] = []

        await withTaskGroup(of: ModUpdateCandidate?.self) { group in
            for mod in trackable {
                guard let repo = mod.sourceGitHubRepo else { continue }
                let catalogItem = catalogSnapshot.first(where: {
                    $0.id == mod.sourceCatalogId || $0.githubRepo?.lowercased() == repo.lowercased()
                })
                let assetRegex = catalogItem?.assetRegex
                let currentTag = mod.installedTag ?? ""
                let modName = mod.displayName
                let filename = mod.filename
                let catalogId = mod.sourceCatalogId

                group.addTask {
                    do {
                        let release = try await Self.fetchLatestReleaseStatic(repo: repo)
                        guard !release.tag_name.isEmpty, release.tag_name != currentTag else {
                            return nil
                        }
                        let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
                        guard !zips.isEmpty else { return nil }

                        let chosen: GitHubReleaseAsset
                        if let pattern = assetRegex, !pattern.isEmpty,
                           let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                           let matched = zips.first(where: { asset in
                               let range = NSRange(asset.name.startIndex..., in: asset.name)
                               return regex.firstMatch(in: asset.name, range: range) != nil
                           }) {
                            chosen = matched
                        } else if let sameName = zips.first(where: { $0.name.caseInsensitiveCompare(filename) == .orderedSame }) {
                            chosen = sameName
                        } else {
                            chosen = zips.first(where: { $0.name.lowercased().hasSuffix(".mod.zip") }) ?? zips[0]
                        }

                        let notes = (release.body ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .prefix(400)

                        return ModUpdateCandidate(
                            filename: filename,
                            modName: modName,
                            githubRepo: repo,
                            catalogId: catalogId,
                            currentTag: currentTag.isEmpty ? "unknown" : currentTag,
                            latestTag: release.tag_name,
                            releaseNotes: String(notes),
                            assetName: chosen.name,
                            downloadURL: chosen.browser_download_url
                        )
                    } catch {
                        return nil
                    }
                }
            }

            for await candidate in group {
                if let candidate {
                    found.append(candidate)
                }
            }
        }

        availableUpdates = found.sorted { $0.modName.localizedCaseInsensitiveCompare($1.modName) == .orderedAscending }
    }

    func applyUpdate(_ candidate: ModUpdateCandidate, into modStore: ModStore) async -> Result<ModEntry, Error> {
        installingIds.insert(candidate.id)
        defer { installingIds.remove(candidate.id) }

        do {
            let data = try await downloadBytes(from: candidate.downloadURL)
            let res = modStore.installDownloadedMod(
                data: data,
                filename: candidate.assetName,
                catalogId: candidate.catalogId,
                githubRepo: candidate.githubRepo,
                releaseTag: candidate.latestTag
            )
            if case .success = res {
                availableUpdates.removeAll { $0.id == candidate.id }
            }
            return res
        } catch {
            return .failure(error)
        }
    }

    func applyAllUpdates(into modStore: ModStore) async {
        let targets = availableUpdates
        for item in targets {
            _ = await applyUpdate(item, into: modStore)
        }
    }

    private nonisolated static func fetchLatestReleaseStatic(repo: String) async throws -> GitHubReleaseInfo {
        let cleaned = normalizeGitHubRepo(repo)
        guard let url = URL(string: "https://api.github.com/repos/\(cleaned)/releases/latest") else {
            throw NSError(domain: "DoLCatalog", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid GitHub repository: \(repo)"
            ])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DoLCatalog", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "GitHub API returned HTTP \(http.statusCode)"
            ])
        }
        return try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
    }

    func installCatalogMod(_ item: CatalogModItem, into modStore: ModStore) async -> Result<ModEntry, Error> {
        installingIds.insert(item.id)
        defer { installingIds.remove(item.id) }

        do {
            let downloadURLString: String
            let filename: String
            var releaseTag: String?

            if let repo = item.githubRepo, !repo.isEmpty {
                let release = try await fetchLatestRelease(repo: repo)
                releaseTag = release.tag_name
                let zips = release.assets.filter { $0.name.lowercased().hasSuffix(".zip") }
                guard !zips.isEmpty else {
                    throw NSError(domain: "DoLCatalog", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "No .zip mod asset found in \(repo)@\(release.tag_name)"
                    ])
                }
                let chosen: GitHubReleaseAsset
                if let pattern = item.assetRegex, !pattern.isEmpty,
                   let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                   let matched = zips.first(where: { asset in
                       let range = NSRange(asset.name.startIndex..., in: asset.name)
                       return regex.firstMatch(in: asset.name, range: range) != nil
                   }) {
                    chosen = matched
                } else {
                    chosen = zips.first(where: { $0.name.lowercased().hasSuffix(".mod.zip") }) ?? zips[0]
                }
                downloadURLString = chosen.browser_download_url
                filename = chosen.name
            } else if let direct = item.directURL, !direct.isEmpty, let url = URL(string: direct) {
                downloadURLString = direct
                filename = url.lastPathComponent.isEmpty ? "\(item.id).mod.zip" : url.lastPathComponent
            } else {
                throw NSError(domain: "DoLCatalog", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Catalog item has no download source."
                ])
            }

            let data = try await downloadBytes(from: downloadURLString)
            return modStore.installDownloadedMod(
                data: data,
                filename: filename,
                catalogId: item.id,
                githubRepo: item.githubRepo,
                releaseTag: releaseTag
            )
        } catch {
            return .failure(error)
        }
    }

    func installDirectURL(
        _ urlString: String,
        filenameOverride: String? = nil,
        catalogId: String? = nil,
        githubRepo: String? = nil,
        releaseTag: String? = nil,
        into modStore: ModStore
    ) async -> Result<ModEntry, Error> {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https" || url.scheme == "http" else {
            return .failure(NSError(domain: "DoLCatalog", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "Please enter a valid http(s) URL or GitHub owner/repo."
            ]))
        }
        do {
            let data = try await downloadBytes(from: trimmed)
            var name = filenameOverride ?? url.lastPathComponent
            if name.isEmpty || !name.lowercased().hasSuffix(".zip") {
                name = (name.isEmpty ? "downloaded-mod" : name) + ".mod.zip"
            }
            return modStore.installDownloadedMod(
                data: data,
                filename: name,
                catalogId: catalogId,
                githubRepo: githubRepo,
                releaseTag: releaseTag
            )
        } catch {
            return .failure(error)
        }
    }

    private func downloadBytes(from urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "DoLCatalog", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "Invalid download URL."
            ])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DoLCatalog", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Download failed with HTTP \(http.statusCode)"
            ])
        }
        return data
    }

    nonisolated static func normalizeGitHubRepo(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = s.range(of: "github.com/", options: .caseInsensitive) {
            s = String(s[range.upperBound...])
        }
        let comps = s.split(separator: "/").map(String.init)
        if comps.count >= 2 {
            let repo = comps[1].replacingOccurrences(of: ".git", with: "")
            return "\(comps[0])/\(repo)"
        }
        return s
    }

    static func looksLikeGitHubRepo(_ input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().contains("github.com/") && !trimmed.lowercased().hasSuffix(".zip") {
            return true
        }
        let parts = trimmed.split(separator: "/")
        return parts.count == 2 && !trimmed.contains("://") && !trimmed.contains(" ")
    }

    static func loadBundledCatalog() -> [CatalogModItem] {
        if let url = Bundle.main.url(forResource: "mods", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let doc = try? JSONDecoder().decode(CatalogDocument.self, from: data),
           !doc.mods.isEmpty {
            return doc.mods
        }
        return fallbackItems
    }

    static let fallbackItems: [CatalogModItem] = [
        CatalogModItem(
            id: "enemy-stats-display",
            name: "Enemy Stats Display",
            author: "DGCK81LNN",
            category: "QoL",
            languages: ["en"],
            summary: "Displays detailed enemy stats during combat encounters (English build).",
            githubRepo: "DGCK81LNN/dol-enemy-stats-display-mod",
            assetRegex: "^LNN_Enemy_Stats_Display_v.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/DGCK81LNN/dol-enemy-stats-display-mod",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "bccm",
            name: "Better Cheat Command Management",
            author: "Tony70124",
            category: "Cheats",
            languages: ["en", "zh"],
            summary: "Streamlined in-game cheat command manager and quick toggles for DoL.",
            githubRepo: "Tony70124/BetterCheatCommandManagement-for-DOL",
            assetRegex: "^BCCM.*\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/Tony70124/BetterCheatCommandManagement-for-DOL",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "cheat-extended",
            name: "Cheat Extended",
            author: "chris81605",
            category: "Cheats",
            languages: ["en", "zh"],
            summary: "Expanded cheat menu with stats, clothing, NPC, and event controls.",
            githubRepo: "chris81605/Degrees-of-Lewdity_Cheat_Extended",
            assetRegex: "cheat_extended\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/chris81605/Degrees-of-Lewdity_Cheat_Extended",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "doli",
            name: "D.O.L.I (AI Agent Mod)",
            author: "ArsNativa",
            category: "Gameplay",
            languages: ["en"],
            summary: "Adds LLM-powered dynamic dialogue and AI agent features to Degrees of Lewdity.",
            githubRepo: "ArsNativa/Degrees-of-Lewdity-Intelligence",
            assetRegex: "DOLI\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/ArsNativa/Degrees-of-Lewdity-Intelligence",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "phone-mod",
            name: "Phone Mod",
            author: "HCPTangHY",
            category: "Gameplay",
            languages: ["en", "zh"],
            summary: "Adds an interactive smartphone interface with messaging and extra apps.",
            githubRepo: "HCPTangHY/DOL-PhoneMod",
            assetRegex: "PhoneMod.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/HCPTangHY/DOL-PhoneMod",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "more-love-interests",
            name: "More Love Interests",
            author: "Nephthelana",
            category: "Gameplay",
            languages: ["en", "zh"],
            summary: "Removes the 3-partner limit so you can have more active love interests.",
            githubRepo: "Nephthelana/DoL-More-Love-Interests-Mod",
            assetRegex: "More\\.Love\\.Interests.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/Nephthelana/DoL-More-Love-Interests-Mod",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "npc-avatars",
            name: "NPC Avatars",
            author: "Eudemonism00",
            category: "Visuals",
            languages: ["en", "zh"],
            summary: "Displays small character portrait avatars alongside NPCs.",
            githubRepo: "Eudemonism00/DOL-NPC-Avatars-Mod",
            assetRegex: "NPC\\.Avatars.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/Eudemonism00/DOL-NPC-Avatars-Mod",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "maplebirch-framework",
            name: "Maplebirch Framework",
            author: "MaplebirchLeaf",
            category: "Frameworks",
            languages: ["en", "zh"],
            summary: "Shared ModLoader 2.x framework required by Maplebirch story expansion mods.",
            githubRepo: "MaplebirchLeaf/SCML-DOL-maplebirchFramework",
            assetRegex: "maplebirch.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/MaplebirchLeaf/SCML-DOL-maplebirchFramework",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "combat-status-display",
            name: "Combat Status Display",
            author: "DoL-Lyra",
            category: "QoL",
            languages: ["en", "zh"],
            summary: "Compact combat HUD showing live combat state and status indicators.",
            githubRepo: "DoL-Lyra/CombatStatusDisplay",
            assetRegex: "CombatStatusDisplay.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/DoL-Lyra/CombatStatusDisplay",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "lyra-cheat",
            name: "Lyra Cheat Shortcut",
            author: "DoL-Lyra",
            category: "Cheats",
            languages: ["en", "zh"],
            summary: "Lightweight quick-access cheat module from the DoL-Lyra project.",
            githubRepo: "DoL-Lyra/Cheat",
            assetRegex: "Cheat-Lyra.*\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/DoL-Lyra/Cheat",
            recommendedFor: "all"
        ),
        CatalogModItem(
            id: "game-original-image-pack",
            name: "Game Original Image Pack",
            author: "Lyoko-Jeremie",
            category: "Visuals",
            languages: ["en"],
            summary: "Baseline original DoL image pack for ModLoader image hooks. Do NOT use on DoL Lyra.",
            githubRepo: "Lyoko-Jeremie/DoLModLoaderBuild",
            assetRegex: "^GameOriginalImagePack\\.mod\\.zip$",
            directURL: nil,
            homepageURL: "https://github.com/Lyoko-Jeremie/DoLModLoaderBuild",
            recommendedFor: "modloader-only"
        ),
    ]
}

struct ModCategoryIcon: View {
    let category: String

    private var appearance: (String, Color) {
        switch category {
        case "Visuals": return ("paintpalette", .pink)
        case "Combat": return ("shield", .orange)
        case "NPCs & Story": return ("book", .purple)
        case "Frameworks": return ("shippingbox", .indigo)
        case "QoL": return ("wand.and.stars", .teal)
        case "Gameplay": return ("gamecontroller", .blue)
        default: return ("puzzlepiece.extension", .blue)
        }
    }

    var body: some View {
        let (icon, color) = appearance
        Image(systemName: icon)
            .font(.title2.weight(.semibold)).foregroundStyle(.white)
            .frame(width: 46, height: 46).background(color.gradient, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}
