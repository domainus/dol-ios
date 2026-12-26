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

/// Zero-dependency ZIP reader that extracts `boot.json` from a ModLoader `.mod.zip` archive
/// without unpacking the entire archive into memory.
enum ZipInspector {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    static func inspectModArchive(at url: URL) -> ModBootMetadata {
        guard let bootData = extractFile(named: "boot.json", from: url) else {
            return ModBootMetadata(
                name: url.deletingPathExtension().lastPathComponent,
                version: "",
                dependencies: [],
                imageCount: 0,
                isValidMod: false,
                warning: "No boot.json found. This may not be a valid ModLoader archive."
            )
        }

        guard let obj = (try? JSONSerialization.jsonObject(with: bootData)) as? [String: Any] else {
            return ModBootMetadata(
                name: url.deletingPathExtension().lastPathComponent,
                version: "",
                dependencies: [],
                imageCount: 0,
                isValidMod: false,
                warning: "boot.json could not be parsed as JSON."
            )
        }

        let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = (obj["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let imgFiles = (obj["imgFileList"] as? [Any])?.count ?? 0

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
            warning = "Large image pack (\(imgFiles) images). Avoid enabling on DoL Lyra or low-RAM devices."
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

    static func extractFile(named targetName: String, from zipURL: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: zipURL) else { return nil }
        defer { try? handle.close() }

        guard let attrs = try? FileManager.default.attributesOfItem(atPath: zipURL.path),
              let fileSizeNum = attrs[.size] as? NSNumber else {
            return nil
        }
        let fileSize = fileSizeNum.uint64Value
        guard fileSize >= 22 else { return nil }

        // Read trailing window (max 65KB comment + 22B EOCD) to locate EOCD
        let tailLen = min(fileSize, 65557)
        let tailOffset = fileSize - tailLen
        guard (try? handle.seek(toOffset: tailOffset)) != nil,
              let tailData = try? handle.read(upToCount: Int(tailLen)),
              tailData.count >= 22 else {
            return nil
        }

        guard let eocdPos = findEOCD(in: tailData) else { return nil }
        let cdSize = UInt64(readUInt32LE(tailData, offset: eocdPos + 12))
        let cdOffset = UInt64(readUInt32LE(tailData, offset: eocdPos + 16))
        guard cdOffset + cdSize <= fileSize, cdSize <= 32 * 1024 * 1024 else { return nil }

        guard (try? handle.seek(toOffset: cdOffset)) != nil,
              let cdData = try? handle.read(upToCount: Int(cdSize)) else {
            return nil
        }

        var cursor = 0
        let loweredTarget = targetName.lowercased()
        var matchedEntry: (localOffset: UInt64, method: UInt16, compSize: Int, uncompSize: Int)?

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
                let normalized = entryName.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                if normalized == loweredTarget {
                    matchedEntry = (localOffset, method, compSize, uncompSize)
                    break
                }
                if matchedEntry == nil && normalized.hasSuffix("/" + loweredTarget) {
                    matchedEntry = (localOffset, method, compSize, uncompSize)
                }
            }

            cursor = nameEnd + extraLen + commentLen
        }

        guard let match = matchedEntry, match.compSize <= 10 * 1024 * 1024, match.uncompSize <= 10 * 1024 * 1024 else {
            return nil
        }

        guard (try? handle.seek(toOffset: match.localOffset)) != nil,
              let localHeader = try? handle.read(upToCount: 30),
              localHeader.count == 30,
              readUInt32LE(localHeader, offset: 0) == localHeaderSignature else {
            return nil
        }

        let lhNameLen = UInt64(readUInt16LE(localHeader, offset: 26))
        let lhExtraLen = UInt64(readUInt16LE(localHeader, offset: 28))
        let dataOffset = match.localOffset + 30 + lhNameLen + lhExtraLen

        guard (try? handle.seek(toOffset: dataOffset)) != nil,
              let compressed = try? handle.read(upToCount: match.compSize),
              compressed.count == match.compSize else {
            return nil
        }

        if match.method == 0 {
            return compressed
        } else if match.method == 8 {
            return inflateRawDeflate(compressed, expectedSize: max(match.uncompSize, 1024))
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
