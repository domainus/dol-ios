import Compression
import Foundation

struct ModBootMetadata: Codable, Equatable {
    let name: String
    let version: String
    let dependencies: [ModDependency]
    let imageCount: Int
    let isValidMod: Bool
    let warning: String?
}

struct ModDependency: Codable, Equatable {
    let modName: String
    let version: String
}

struct ZipExtractResult: Sendable {
    let extractedCount: Int
    let skippedCount: Int
    let totalBytes: Int64
}

/// Zero-dependency ZIP reader & selective extractor using Apple's native `Compression` framework.
/// Reads `boot.json` metadata and extracts `img/` image overlays one entry at a time with minimal RAM usage.
enum ZipInspector {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    private struct CentralDirEntry {
        let name: String
        let localOffset: UInt64
        let method: UInt16
        let compSize: Int
        let uncompSize: Int
    }

    static func inspectModArchive(at url: URL) -> ModBootMetadata {
        let entries = listCentralDirectory(at: url)
        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]
        let zipImageFilesCount = entries.filter { entry in
            guard !entry.name.hasSuffix("/") else { return false }
            let ext = (entry.name as NSString).pathExtension.lowercased()
            return imageExtensions.contains(ext)
        }.count

        guard let bootData = extractFile(named: "boot.json", from: url, entries: entries) else {
            return ModBootMetadata(
                name: url.deletingPathExtension().lastPathComponent,
                version: "",
                dependencies: [],
                imageCount: zipImageFilesCount,
                isValidMod: false,
                warning: "No boot.json found. This may not be a valid ModLoader archive."
            )
        }

        guard let obj = (try? JSONSerialization.jsonObject(with: bootData)) as? [String: Any] else {
            return ModBootMetadata(
                name: url.deletingPathExtension().lastPathComponent,
                version: "",
                dependencies: [],
                imageCount: zipImageFilesCount,
                isValidMod: false,
                warning: "boot.json could not be parsed as JSON."
            )
        }

        let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = (obj["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let manifestImgCount = (obj["imgFileList"] as? [Any])?.count ?? 0
        let imgFiles = max(manifestImgCount, zipImageFilesCount)

        var deps: [ModDependency] = []
        if let depArray = obj["dependenceInfo"] as? [[String: Any]] {
            for item in depArray {
                if let depName = item["modName"] as? String {
                    let depVer = (item["version"] as? String) ?? ""
                    deps.append(ModDependency(modName: depName, version: depVer))
                }
            }
        }

        let resolvedName = (name?.isEmpty == false) ? name! : url.deletingPathExtension().lastPathComponent
        var warning: String?
        if imgFiles > 200 || resolvedName.lowercased().contains("imagepack") {
            warning = "Large image pack (\(imgFiles) images). Tip: extract to Disk Overlay to save RAM."
        }

        return ModBootMetadata(
            name: resolvedName,
            version: version,
            dependencies: deps,
            imageCount: imgFiles,
            isValidMod: true,
            warning: warning
        )
    }

    /// Extracts all image assets under `img/` from a `.mod.zip` directly into `imgOverridesDir` on disk.
    static func extractImageOverlay(from zipURL: URL, to imgOverridesDir: URL) throws -> ZipExtractResult {
        let entries = listCentralDirectory(at: zipURL)
        guard let handle = try? FileHandle(forReadingFrom: zipURL) else {
            throw NSError(domain: "DoLZipInspector", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Could not open archive \(zipURL.lastPathComponent)."
            ])
        }
        defer { try? handle.close() }

        let fm = FileManager.default
        try fm.createDirectory(at: imgOverridesDir, withIntermediateDirectories: true)
        let destRootStd = imgOverridesDir.standardizedFileURL.path

        let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]
        var extracted = 0
        var skipped = 0
        var totalBytes: Int64 = 0

        for entry in entries {
            guard !entry.name.hasSuffix("/") else { continue }
            let ext = (entry.name as NSString).pathExtension.lowercased()
            guard imageExtensions.contains(ext) else { continue }

            // Normalize relative path under `img/` (handles `img/foo.png` or `prefix/img/foo.png`)
            let normalized = entry.name.replacingOccurrences(of: "\\", with: "/")
            let relUnderImg: String
            if normalized.lowercased().hasPrefix("img/") {
                relUnderImg = String(normalized.dropFirst(4))
            } else if let range = normalized.range(of: "/img/", options: .caseInsensitive) {
                relUnderImg = String(normalized[range.upperBound...])
            } else {
                skipped += 1
                continue
            }

            let safeParts = relUnderImg.split(separator: "/").map(String.init)
            if safeParts.isEmpty || safeParts.contains("..") || safeParts.contains(".") {
                skipped += 1
                continue
            }

            let targetURL = imgOverridesDir.appendingPathComponent(safeParts.joined(separator: "/")).standardizedFileURL
            guard targetURL.path.hasPrefix(destRootStd + "/") else {
                skipped += 1
                continue
            }

            guard let data = readEntryData(entry, handle: handle) else {
                skipped += 1
                continue
            }

            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: targetURL, options: .atomic)
            extracted += 1
            totalBytes += Int64(data.count)
        }

        return ZipExtractResult(extractedCount: extracted, skippedCount: skipped, totalBytes: totalBytes)
    }

    static func extractFile(named targetName: String, from zipURL: URL) -> Data? {
        let entries = listCentralDirectory(at: zipURL)
        return extractFile(named: targetName, from: zipURL, entries: entries)
    }

    private static func extractFile(named targetName: String, from zipURL: URL, entries: [CentralDirEntry]) -> Data? {
        let loweredTarget = targetName.lowercased()
        var matched: CentralDirEntry?
        for entry in entries {
            let normalized = entry.name.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            if normalized == loweredTarget {
                matched = entry
                break
            }
            if matched == nil && normalized.hasSuffix("/" + loweredTarget) {
                matched = entry
            }
        }
        guard let match = matched,
              let handle = try? FileHandle(forReadingFrom: zipURL) else {
            return nil
        }
        defer { try? handle.close() }
        return readEntryData(match, handle: handle)
    }

    private static func listCentralDirectory(at zipURL: URL) -> [CentralDirEntry] {
        guard let handle = try? FileHandle(forReadingFrom: zipURL) else { return [] }
        defer { try? handle.close() }

        guard let attrs = try? FileManager.default.attributesOfItem(atPath: zipURL.path),
              let fileSizeNum = attrs[.size] as? NSNumber else {
            return []
        }
        let fileSize = fileSizeNum.uint64Value
        guard fileSize >= 22 else { return [] }

        let tailLen = min(fileSize, 65557)
        let tailOffset = fileSize - tailLen
        guard (try? handle.seek(toOffset: tailOffset)) != nil,
              let tailData = try? handle.read(upToCount: Int(tailLen)),
              tailData.count >= 22,
              let eocdPos = findEOCD(in: tailData) else {
            return []
        }

        let cdSize = UInt64(readUInt32LE(tailData, offset: eocdPos + 12))
        let cdOffset = UInt64(readUInt32LE(tailData, offset: eocdPos + 16))
        guard cdOffset + cdSize <= fileSize, cdSize <= 64 * 1024 * 1024 else { return [] }

        guard (try? handle.seek(toOffset: cdOffset)) != nil,
              let cdData = try? handle.read(upToCount: Int(cdSize)) else {
            return []
        }

        var entries: [CentralDirEntry] = []
        var cursor = 0
        while cursor + 46 <= cdData.count {
            guard readUInt32LE(cdData, offset: cursor) == centralDirSignature else { break }
            let method = readUInt16LE(cdData, offset: cursor + 10)
            let compSize = Int(readUInt32LE(cdData, offset: cursor + 20))
            let uncompSize = Int(readUInt32LE(cdData, offset: cursor + 24))
            let nameLen = Int(readUInt16LE(cdData, offset: cursor + 28))
            let extraLen = Int(readUInt16LE(cdData, offset: cursor + 30))
            let commentLen = Int(readUInt16LE(cdData, offset: cursor + 32))
            let localOffset = UInt64(readUInt32LE(cdData, offset: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= cdData.count else { break }

            if let entryName = String(data: cdData[nameStart..<nameEnd], encoding: .utf8) {
                entries.append(CentralDirEntry(
                    name: entryName,
                    localOffset: localOffset,
                    method: method,
                    compSize: compSize,
                    uncompSize: uncompSize
                ))
            }

            cursor = nameEnd + extraLen + commentLen
        }
        return entries
    }

    private static func readEntryData(_ entry: CentralDirEntry, handle: FileHandle) -> Data? {
        guard entry.compSize >= 0, entry.uncompSize >= 0,
              entry.compSize <= 25 * 1024 * 1024,
              entry.uncompSize <= 25 * 1024 * 1024 else {
            return nil
        }

        guard (try? handle.seek(toOffset: entry.localOffset)) != nil,
              let localHeader = try? handle.read(upToCount: 30),
              localHeader.count == 30,
              readUInt32LE(localHeader, offset: 0) == localHeaderSignature else {
            return nil
        }

        let lhNameLen = UInt64(readUInt16LE(localHeader, offset: 26))
        let lhExtraLen = UInt64(readUInt16LE(localHeader, offset: 28))
        let dataOffset = entry.localOffset + 30 + lhNameLen + lhExtraLen

        if entry.compSize == 0 {
            return Data()
        }

        guard (try? handle.seek(toOffset: dataOffset)) != nil,
              let compressed = try? handle.read(upToCount: entry.compSize),
              compressed.count == entry.compSize else {
            return nil
        }

        if entry.method == 0 {
            return compressed
        } else if entry.method == 8 {
            return inflateRawDeflate(compressed, expectedSize: max(entry.uncompSize, 1024))
        }
        return nil
    }

    private static func findEOCD(in data: Data) -> Int? {
        var idx = data.count - 22
        while idx >= 0 {
            if readUInt32LE(data, offset: idx) == eocdSignature {
                return idx
            }
            idx -= 1
        }
        return nil
    }

    private static func inflateRawDeflate(_ data: Data, expectedSize: Int) -> Data? {
        let bufferCapacity = max(expectedSize + 1024, data.count * 4)
        var output = Data(count: bufferCapacity)
        let decodedSize = data.withUnsafeBytes { srcRaw -> Int in
            guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { dstRaw -> Int in
                guard let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstPtr, bufferCapacity, srcPtr, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedSize > 0 else { return nil }
        output.count = decodedSize
        return output
    }

    private static func readUInt16LE(_ data: Data, offset: Int) -> UInt16 {
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
