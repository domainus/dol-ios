import Foundation
import Network

struct ServerRouteConfig: Sendable {
    let activeGameRoot: URL?
    let modsDirectory: URL
    let imgOverridesDirectory: URL
    let enabledMods: [String]
}

final class LocalGameServer {
    static var defaultPort: UInt16 {
        let bid = Bundle.main.bundleIdentifier ?? "com.domainus.dol"
        if bid == "com.domainus.dol" { return 41937 }
        if bid == "com.domainus.dol.lyra" { return 41938 }
        let hash = bid.utf8.reduce(UInt32(5381)) { ($0 &<< 5) &+ $0 &+ UInt32($1) }
        return UInt16(41000 + (hash % 8000))
    }

    private static let streamChunkSize = 256 * 1024 // 256 KB streaming chunks to avoid OOM on large .mod.zip files

    let port: UInt16
    private let listenerQueue = DispatchQueue(label: "com.domainus.dol.server.listener")
    private let connectionQueue = DispatchQueue(label: "com.domainus.dol.server.connections", attributes: .concurrent)
    private let configLock = NSLock()
    private var config: ServerRouteConfig
    private var listener: NWListener?
    private var isRunning = false
    private var pendingReadySemaphore: DispatchSemaphore?

    var baseURL: URL {
        URL(string: "http://127.0.0.1:\(port)/")!
    }

    init(port: UInt16 = LocalGameServer.defaultPort, config: ServerRouteConfig) {
        self.port = port
        self.config = config
    }

    func updateConfig(_ newConfig: ServerRouteConfig) {
        configLock.lock()
        config = newConfig
        configLock.unlock()
    }

    private func snapshotConfig() -> ServerRouteConfig {
        configLock.lock()
        defer { configLock.unlock() }
        return config
    }

    func start() {
        let readySem = DispatchSemaphore(value: 0)
        var shouldWait = false
        listenerQueue.sync {
            if isRunning, listener != nil {
                return
            }
            shouldWait = startLocked(readySemaphore: readySem)
        }
        if shouldWait {
            _ = readySem.wait(timeout: .now() + 2.0)
        }
    }

    func ensureRunning() {
        listenerQueue.async { [weak self] in
            guard let self else { return }
            if !self.isRunning || self.listener == nil {
                _ = self.startLocked(readySemaphore: nil)
            }
        }
    }

    /// Forces a clean listener restart after returning from background in case iOS reclaimed the socket.
    func verifyOrRestart() {
        listenerQueue.async { [weak self] in
            guard let self else { return }
            if !self.isRunning || self.listener == nil {
                _ = self.startLocked(readySemaphore: nil)
                return
            }
            // Probe current listener state; if it entered waiting/failed/cancelled, rebind cleanly.
            if let current = self.listener {
                switch current.state {
                case .ready:
                    break
                default:
                    _ = self.startLocked(readySemaphore: nil)
                }
            }
        }
    }

    func stop() {
        listenerQueue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.isRunning = false
            self.signalReadyLocked()
        }
    }

    private func signalReadyLocked() {
        if let sem = pendingReadySemaphore {
            pendingReadySemaphore = nil
            sem.signal()
        }
    }

    @discardableResult
    private func startLocked(readySemaphore: DispatchSemaphore?) -> Bool {
        listener?.cancel()
        listener = nil
        signalReadyLocked()
        pendingReadySemaphore = readySemaphore

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            signalReadyLocked()
            return false
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isRunning = true
                    self.signalReadyLocked()
                case .failed, .cancelled:
                    self.isRunning = false
                    self.listener = nil
                    self.signalReadyLocked()
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }
            newListener.start(queue: listenerQueue)
            self.listener = newListener
            return true
        } catch {
            self.isRunning = false
            self.listener = nil
            signalReadyLocked()
            return false
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: connectionQueue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }

            let headerDelimiter = Data([13, 10, 13, 10]) // \r\n\r\n
            if let range = accumulated.range(of: headerDelimiter) {
                let headerData = accumulated.subdata(in: 0..<range.lowerBound)
                self.processRequest(headerData: headerData, connection: connection)
                return
            }

            if isComplete || error != nil || accumulated.count > 65536 {
                self.sendSmallResponse(
                    connection: connection,
                    status: "400 Bad Request",
                    contentType: "text/plain; charset=utf-8",
                    body: Data("Bad Request".utf8),
                    cacheControl: "no-store",
                    headOnly: false
                )
                return
            }

            self.receiveRequest(on: connection, buffer: accumulated)
        }
    }

    private func processRequest(headerData: Data, connection: NWConnection) {
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            sendError(connection: connection, status: "400 Bad Request", message: "Invalid HTTP request")
            return
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let firstLine = lines.first else {
            sendError(connection: connection, status: "400 Bad Request", message: "Empty request")
            return
        }

        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            sendError(connection: connection, status: "400 Bad Request", message: "Malformed request line")
            return
        }

        let method = String(parts[0]).uppercased()
        if method == "OPTIONS" {
            let corsHeaders = """
            HTTP/1.1 204 No Content\r
            Access-Control-Allow-Origin: *\r
            Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r
            Access-Control-Allow-Headers: *\r
            Connection: close\r
            \r\n
            """
            connection.send(content: Data(corsHeaders.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }

        guard method == "GET" || method == "HEAD" else {
            sendError(connection: connection, status: "405 Method Not Allowed", message: "Method Not Allowed")
            return
        }
        let headOnly = (method == "HEAD")

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "range" {
                    rangeHeader = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }

        let rawTarget = String(parts[1])
        let pathOnly = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget
        guard let decodedPath = pathOnly.removingPercentEncoding else {
            sendError(connection: connection, status: "400 Bad Request", message: "Invalid percent encoding")
            return
        }

        let cfg = snapshotConfig()

        // 1. Dynamic modList.json for sugarcube-2-ModLoader RemoteLoader
        if decodedPath == "/modList.json" {
            let list = buildModList(config: cfg)
            let data = (try? JSONSerialization.data(withJSONObject: list, options: [])) ?? Data("[]".utf8)
            sendSmallResponse(
                connection: connection,
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                body: data,
                cacheControl: "no-store",
                headOnly: headOnly
            )
            return
        }

        // 2. User mods served from Documents/mods/
        if decodedPath.hasPrefix("/user-mods/") {
            let filename = String(decodedPath.dropFirst("/user-mods/".count))
            guard !filename.isEmpty,
                  !filename.contains("/"),
                  !filename.contains(".."),
                  let fileURL = safeJoin(base: cfg.modsDirectory, relativePath: filename),
                  FileManager.default.fileExists(atPath: fileURL.path) else {
                sendError(connection: connection, status: "404 Not Found", message: "Mod not found")
                return
            }
            streamFile(fileURL, connection: connection, cacheControl: "no-store", headOnly: headOnly, rangeHeader: rangeHeader)
            return
        }

        // 3. Entry page (index.html or resolved DoL HTML)
        if decodedPath == "/" || decodedPath == "/index.html" {
            guard let gameRoot = cfg.activeGameRoot,
                  let entryURL = ModStore.resolveEntryHTML(in: gameRoot) else {
                sendSmallResponse(
                    connection: connection,
                    status: "200 OK",
                    contentType: "text/html; charset=utf-8",
                    body: Data(Self.missingBundleHTML.utf8),
                    cacheControl: "no-store",
                    headOnly: headOnly
                )
                return
            }
            streamFile(entryURL, connection: connection, cacheControl: "no-store", headOnly: headOnly, rangeHeader: rangeHeader)
            return
        }

        // 4. Optional disk-backed /img/ override layer
        let trimmedPath = decodedPath.hasPrefix("/") ? String(decodedPath.dropFirst()) : decodedPath
        if trimmedPath.hasPrefix("img/") {
            let imgRel = String(trimmedPath.dropFirst("img/".count))
            if let overrideURL = safeJoin(base: cfg.imgOverridesDirectory, relativePath: imgRel),
               FileManager.default.fileExists(atPath: overrideURL.path) {
                streamFile(overrideURL, connection: connection, cacheControl: "public, max-age=3600", headOnly: headOnly, rangeHeader: rangeHeader)
                return
            }
        }

        // 5. Static game assets from active game root
        guard let gameRoot = cfg.activeGameRoot,
              let assetURL = safeJoin(base: gameRoot, relativePath: trimmedPath) else {
            sendError(connection: connection, status: "404 Not Found", message: "Not Found")
            return
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: assetURL.path, isDirectory: &isDir), !isDir.boolValue else {
            sendError(connection: connection, status: "404 Not Found", message: "Not Found")
            return
        }

        let isHTML = assetURL.pathExtension.lowercased() == "html"
        let cache = isHTML ? "no-store" : "public, max-age=3600"
        streamFile(assetURL, connection: connection, cacheControl: cache, headOnly: headOnly, rangeHeader: rangeHeader)
    }

    private func buildModList(config: ServerRouteConfig) -> [String] {
        var result: [String] = []

        if let gameRoot = config.activeGameRoot {
            let bundledListURL = gameRoot.appendingPathComponent("modList.json")
            if let data = try? Data(contentsOf: bundledListURL),
               let parsed = try? JSONSerialization.jsonObject(with: data) as? [String] {
                result.append(contentsOf: parsed)
            }
        }

        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))
        for filename in config.enabledMods {
            let encoded = filename.addingPercentEncoding(withAllowedCharacters: allowed) ?? filename
            result.append("/user-mods/\(encoded)")
        }

        return result
    }

    private func safeJoin(base: URL, relativePath: String) -> URL? {
        let components = relativePath.split(separator: "/").map(String.init)
        if components.contains("..") || components.contains(".") {
            return nil
        }
        let candidate = base.appendingPathComponent(relativePath).standardizedFileURL
        let baseStd = base.standardizedFileURL.path
        let candPath = candidate.path
        guard candPath == baseStd || candPath.hasPrefix(baseStd + "/") else {
            return nil
        }
        return candidate
    }

    private func parseByteRange(_ header: String?, totalSize: UInt64) -> (start: UInt64, end: UInt64)? {
        guard let header, header.lowercased().hasPrefix("bytes="), totalSize > 0 else { return nil }
        let spec = String(header.dropFirst("bytes=".count)).split(separator: ",").first.map(String.init) ?? ""
        let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }

        let startStr = String(bounds[0]).trimmingCharacters(in: .whitespaces)
        let endStr = String(bounds[1]).trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty, let suffix = UInt64(endStr), suffix > 0 {
            let start = suffix >= totalSize ? 0 : totalSize - suffix
            return (start, totalSize - 1)
        }
        guard let start = UInt64(startStr), start < totalSize else { return nil }
        if endStr.isEmpty {
            return (start, totalSize - 1)
        }
        guard let end = UInt64(endStr), end >= start else { return nil }
        return (start, min(end, totalSize - 1))
    }

    /// Streams file contents in 256 KB chunks to prevent RAM spikes on large `.mod.zip` or asset files.
    private func streamFile(
        _ fileURL: URL,
        connection: NWConnection,
        cacheControl: String,
        headOnly: Bool,
        rangeHeader: String?
    ) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let sizeNum = attrs[.size] as? NSNumber else {
            sendError(connection: connection, status: "500 Internal Server Error", message: "Stat error")
            return
        }
        let totalSize = sizeNum.uint64Value
        let contentType = mimeType(for: fileURL.pathExtension)

        let startOffset: UInt64
        let lengthToSend: UInt64
        var statusLine = "200 OK"
        var extraHeaders = ""

        if let byteRange = parseByteRange(rangeHeader, totalSize: totalSize) {
            startOffset = byteRange.start
            lengthToSend = byteRange.end - byteRange.start + 1
            statusLine = "206 Partial Content"
            extraHeaders = "Content-Range: bytes \(byteRange.start)-\(byteRange.end)/\(totalSize)\r\n"
        } else {
            startOffset = 0
            lengthToSend = totalSize
        }

        var header = "HTTP/1.1 \(statusLine)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(lengthToSend)\r\n"
        header += "Accept-Ranges: bytes\r\n"
        header += extraHeaders
        header += "Cache-Control: \(cacheControl)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Connection: close\r\n\r\n"

        if headOnly || lengthToSend == 0 {
            connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            sendError(connection: connection, status: "500 Internal Server Error", message: "Open error")
            return
        }
        do {
            if startOffset > 0 {
                try handle.seek(toOffset: startOffset)
            }
        } catch {
            try? handle.close()
            sendError(connection: connection, status: "500 Internal Server Error", message: "Seek error")
            return
        }

        connection.send(content: Data(header.utf8), completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else {
                try? handle.close()
                connection.cancel()
                return
            }
            self.sendNextChunk(handle: handle, remaining: lengthToSend, connection: connection)
        })
    }

    private func sendNextChunk(handle: FileHandle, remaining: UInt64, connection: NWConnection) {
        if remaining == 0 {
            try? handle.close()
            connection.cancel()
            return
        }

        let toRead = Int(min(UInt64(Self.streamChunkSize), remaining))
        let chunk: Data
        do {
            chunk = (try handle.read(upToCount: toRead)) ?? Data()
        } catch {
            try? handle.close()
            connection.cancel()
            return
        }

        if chunk.isEmpty {
            try? handle.close()
            connection.cancel()
            return
        }

        let nextRemaining = remaining - UInt64(chunk.count)
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else {
                try? handle.close()
                connection.cancel()
                return
            }
            self.sendNextChunk(handle: handle, remaining: nextRemaining, connection: connection)
        })
    }

    private func sendError(connection: NWConnection, status: String, message: String) {
        sendSmallResponse(
            connection: connection,
            status: status,
            contentType: "text/plain; charset=utf-8",
            body: Data(message.utf8),
            cacheControl: "no-store",
            headOnly: false
        )
    }

    private func sendSmallResponse(
        connection: NWConnection,
        status: String,
        contentType: String,
        body: Data,
        cacheControl: String,
        headOnly: Bool
    ) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: \(cacheControl)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        if !headOnly {
            payload.append(body)
        }

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "mp3": return "audio/mpeg"
        case "ogg": return "audio/ogg"
        case "wav": return "audio/wav"
        case "mp4": return "video/mp4"
        case "webm": return "video/webm"
        case "zip": return "application/zip"
        case "txt", "twee", "save": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    private static let missingBundleHTML = """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
      <title>Degrees of Lewdity iOS</title>
      <style>
        body {
          margin: 0;
          padding: 32px 24px;
          background: #11131a;
          color: #e6e8f0;
          font-family: -apple-system, BlinkMacSystemFont, sans-serif;
          line-height: 1.5;
        }
        .card {
          max-width: 520px;
          margin: 48px auto;
          background: #1b1f2b;
          border: 1px solid #2d3447;
          border-radius: 16px;
          padding: 24px;
        }
        h1 { margin-top: 0; font-size: 20px; }
        code { background: #11131a; padding: 2px 6px; border-radius: 6px; }
      </style>
    </head>
    <body>
      <div class="card">
        <h1>No Game Bundle Found</h1>
        <p>This shell IPA was built without an embedded game release.</p>
        <p>Extract a Degrees of Lewdity (ModLoader or Lyra) release zip and copy its HTML file and <code>img/</code> folder into:</p>
        <p><strong>Files &rarr; On My iPhone &rarr; Degrees of Lewdity &rarr; game/</strong></p>
        <p>Then tap the floating menu button and choose <strong>Reload Game</strong>.</p>
      </div>
    </body>
    </html>
    """
}
