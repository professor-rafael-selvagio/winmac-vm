import Foundation
import Network

public enum WebDAVServerError: Error, LocalizedError, Sendable {
    case invalidRootDirectory(String)
    case invalidPort(UInt16)
    case listenerFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRootDirectory(let path):
            return "Diretório raiz WebDAV inválido: \(path)"
        case .invalidPort(let port):
            return "Porta WebDAV inválida: \(port)"
        case .listenerFailed(let reason):
            return "Falha ao iniciar servidor WebDAV: \(reason)"
        }
    }
}

public final class WebDAVServer: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.windowsformac.webdav", qos: .userInitiated)
    private var listener: NWListener?
    private var rootDirectory: URL?
    private var readOnly: Bool = false
    private var _isRunning: Bool = false
    private var _listeningPort: UInt16 = 0

    public init() {}

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isRunning
    }

    public var listeningPort: UInt16 {
        lock.lock()
        defer { lock.unlock() }
        return _listeningPort
    }

    public func start(rootDirectory: URL, port: UInt16 = 9843, readOnly: Bool = false) throws {
        stop()

        let resolvedRoot = rootDirectory.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolvedRoot.path, isDirectory: &isDir), isDir.boolValue else {
            throw WebDAVServerError.invalidRootDirectory(rootDirectory.path)
        }

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw WebDAVServerError.invalidPort(port)
        }

        let listener: NWListener
        do {
            listener = try NWListener(using: .tcp, on: nwPort)
        } catch {
            throw WebDAVServerError.listenerFailed(error.localizedDescription)
        }

        lock.lock()
        self.rootDirectory = resolvedRoot
        self.readOnly = readOnly
        self.listener = listener
        lock.unlock()

        let readySemaphore = DispatchSemaphore(value: 0)
        let stateBox = StartStateBox()

        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let boundPort = listener.port?.rawValue ?? port
                self.lock.lock()
                self._isRunning = true
                self._listeningPort = boundPort
                self.lock.unlock()
                if stateBox.completeIfNeeded(error: nil) {
                    readySemaphore.signal()
                }
            case .failed(let error):
                self.lock.lock()
                self._isRunning = false
                self._listeningPort = 0
                self.lock.unlock()
                if stateBox.completeIfNeeded(error: WebDAVServerError.listenerFailed(error.localizedDescription)) {
                    readySemaphore.signal()
                }
            case .cancelled:
                self.lock.lock()
                self._isRunning = false
                self._listeningPort = 0
                self.lock.unlock()
                if stateBox.completeIfNeeded(error: WebDAVServerError.listenerFailed("Listener cancelado.")) {
                    readySemaphore.signal()
                }
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener.start(queue: queue)

        let waitResult = readySemaphore.wait(timeout: .now() + 2.0)
        if waitResult == .timedOut {
            stop()
            throw WebDAVServerError.listenerFailed("Tempo esgotado aguardando porta \(port).")
        }
        if let startError = stateBox.error {
            stop()
            throw startError
        }
    }

    public func stop() {
        lock.lock()
        let activeListener = listener
        listener = nil
        rootDirectory = nil
        _isRunning = false
        _listeningPort = 0
        lock.unlock()

        activeListener?.stateUpdateHandler = nil
        activeListener?.newConnectionHandler = nil
        activeListener?.cancel()
    }

    public static func buildPropfindXML(for directoryURL: URL, requestPath: String, depth: Int) throws -> String {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directoryURL.path, isDirectory: &isDir) else {
            throw WebDAVServerError.invalidRootDirectory(directoryURL.path)
        }

        let normalizedBase = normalizeRequestPath(requestPath, isDirectory: isDir.boolValue)
        var responses: [String] = []

        responses.append(try propfindResponseElement(for: directoryURL, href: normalizedBase, isDirectory: isDir.boolValue))

        if depth >= 1 && isDir.boolValue {
            let children = try fm.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: []
            ).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

            for childURL in children {
                var childIsDir: ObjCBool = false
                guard fm.fileExists(atPath: childURL.path, isDirectory: &childIsDir) else { continue }
                let encodedSegment = encodePathSegment(childURL.lastPathComponent)
                let childHref = normalizedBase + encodedSegment + (childIsDir.boolValue ? "/" : "")
                responses.append(try propfindResponseElement(for: childURL, href: childHref, isDirectory: childIsDir.boolValue))
            }
        }

        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        xml += "<D:multistatus xmlns:D=\"DAV:\">\n"
        for response in responses {
            xml += response
        }
        xml += "</D:multistatus>\n"
        return xml
    }

    // MARK: - Connection & HTTP Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if error != nil {
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            if let headerRange = accumulated.range(of: headerDelimiter) {
                let headerData = accumulated.subdata(in: 0..<headerRange.lowerBound)
                let bodyStart = headerRange.upperBound

                guard let parsed = Self.parseHTTPHeaders(headerData) else {
                    self.sendResponse(on: connection, status: "400 Bad Request", headers: [:], body: Data())
                    return
                }

                let contentLength = Int(parsed.headers["content-length"] ?? "0") ?? 0
                let receivedBodyLength = accumulated.count - bodyStart
                if receivedBodyLength >= contentLength || isComplete {
                    let bodyEnd = min(accumulated.count, bodyStart + max(0, contentLength))
                    let body = accumulated.subdata(in: bodyStart..<bodyEnd)
                    self.processRequest(
                        method: parsed.method,
                        target: parsed.target,
                        headers: parsed.headers,
                        body: body,
                        connection: connection
                    )
                    return
                }
            } else if accumulated.count > 65_536 || isComplete {
                self.sendResponse(on: connection, status: "400 Bad Request", headers: [:], body: Data())
                return
            }

            self.receiveRequest(on: connection, buffer: accumulated)
        }
    }

    private func processRequest(
        method: String,
        target: String,
        headers: [String: String],
        body: Data,
        connection: NWConnection
    ) {
        lock.lock()
        let currentRoot = rootDirectory
        let isReadOnly = readOnly
        lock.unlock()

        guard let root = currentRoot else {
            sendResponse(on: connection, status: "503 Service Unavailable", headers: [:], body: Data())
            return
        }

        let upperMethod = method.uppercased()

        if upperMethod == "OPTIONS" {
            let allow = isReadOnly
                ? "OPTIONS, GET, HEAD, PROPFIND"
                : "OPTIONS, GET, HEAD, PROPFIND, PUT, MKCOL, DELETE"
            sendResponse(
                on: connection,
                status: "200 OK",
                headers: [
                    "DAV": "1, 2",
                    "Allow": allow,
                    "MS-Author-Via": "DAV",
                ],
                body: Data()
            )
            return
        }

        guard let localURL = Self.resolveLocalURL(requestPath: target, rootDirectory: root) else {
            sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
            return
        }

        let fm = FileManager.default

        switch upperMethod {
        case "PROPFIND":
            guard fm.fileExists(atPath: localURL.path) else {
                sendResponse(on: connection, status: "404 Not Found", headers: [:], body: Data())
                return
            }
            let depthHeader = headers["depth"]?.lowercased() ?? "1"
            let depth = depthHeader == "0" ? 0 : 1
            let cleanTarget = Self.stripQueryAndFragment(target)
            do {
                let xml = try Self.buildPropfindXML(for: localURL, requestPath: cleanTarget, depth: depth)
                let data = Data(xml.utf8)
                sendResponse(
                    on: connection,
                    status: "207 Multi-Status",
                    headers: ["Content-Type": "application/xml; charset=utf-8"],
                    body: data
                )
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "GET", "HEAD":
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: localURL.path, isDirectory: &isDir) else {
                sendResponse(on: connection, status: "404 Not Found", headers: [:], body: Data())
                return
            }
            if isDir.boolValue {
                sendResponse(on: connection, status: "200 OK", headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data())
                return
            }
            do {
                let attrs = try fm.attributesOfItem(atPath: localURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
                let contentType = "application/octet-stream"
                if upperMethod == "HEAD" {
                    sendResponse(
                        on: connection,
                        status: "200 OK",
                        headers: [
                            "Content-Type": contentType,
                            "Content-Length": "\(fileSize)",
                        ],
                        body: Data(),
                        overrideContentLength: fileSize
                    )
                } else {
                    let data = try Data(contentsOf: localURL)
                    sendResponse(
                        on: connection,
                        status: "200 OK",
                        headers: ["Content-Type": contentType],
                        body: data
                    )
                }
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "PUT":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            let existed = fm.fileExists(atPath: localURL.path)
            do {
                let parent = localURL.deletingLastPathComponent()
                if !fm.fileExists(atPath: parent.path) {
                    sendResponse(on: connection, status: "409 Conflict", headers: [:], body: Data())
                    return
                }
                try body.write(to: localURL, options: .atomic)
                sendResponse(
                    on: connection,
                    status: existed ? "204 No Content" : "201 Created",
                    headers: [:],
                    body: Data()
                )
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "MKCOL":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            if fm.fileExists(atPath: localURL.path) {
                sendResponse(on: connection, status: "405 Method Not Allowed", headers: [:], body: Data())
                return
            }
            let parent = localURL.deletingLastPathComponent()
            guard fm.fileExists(atPath: parent.path) else {
                sendResponse(on: connection, status: "409 Conflict", headers: [:], body: Data())
                return
            }
            do {
                try fm.createDirectory(at: localURL, withIntermediateDirectories: false)
                sendResponse(on: connection, status: "201 Created", headers: [:], body: Data())
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "DELETE":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            guard localURL.standardizedFileURL.path != root.standardizedFileURL.path else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            guard fm.fileExists(atPath: localURL.path) else {
                sendResponse(on: connection, status: "404 Not Found", headers: [:], body: Data())
                return
            }
            do {
                try fm.removeItem(at: localURL)
                sendResponse(on: connection, status: "204 No Content", headers: [:], body: Data())
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        default:
            sendResponse(on: connection, status: "405 Method Not Allowed", headers: [:], body: Data())
        }
    }

    private func sendResponse(
        on connection: NWConnection,
        status: String,
        headers: [String: String],
        body: Data,
        overrideContentLength: Int? = nil
    ) {
        var responseText = "HTTP/1.1 \(status)\r\n"
        var mergedHeaders = headers
        if mergedHeaders["Content-Length"] == nil {
            mergedHeaders["Content-Length"] = "\(overrideContentLength ?? body.count)"
        }
        mergedHeaders["Connection"] = "close"

        for (key, value) in mergedHeaders.sorted(by: { $0.key < $1.key }) {
            responseText += "\(key): \(value)\r\n"
        }
        responseText += "\r\n"

        var payload = Data(responseText.utf8)
        payload.append(body)

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Path, XML, and HTTP Parsing Helpers

    private struct ParsedHTTPHeaders {
        let method: String
        let target: String
        let headers: [String: String]
    }

    private static func parseHTTPHeaders(_ data: Data) -> ParsedHTTPHeaders? {
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        let lines = raw.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0])
        let target = String(parts[1])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let name = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                headers[name] = value
            }
        }
        return ParsedHTTPHeaders(method: method, target: target, headers: headers)
    }

    private static func stripQueryAndFragment(_ target: String) -> String {
        var path = target
        if let hashIndex = path.firstIndex(of: "#") {
            path = String(path[..<hashIndex])
        }
        if let queryIndex = path.firstIndex(of: "?") {
            path = String(path[..<queryIndex])
        }
        return path.isEmpty ? "/" : path
    }

    static func resolveLocalURL(requestPath: String, rootDirectory: URL) -> URL? {
        let clean = stripQueryAndFragment(requestPath)
        guard let decoded = clean.removingPercentEncoding else { return nil }
        if decoded.contains("\0") { return nil }

        let segments = decoded.split(separator: "/").map(String.init)
        var targetURL = rootDirectory.standardizedFileURL
        for segment in segments {
            if segment == ".." {
                return nil
            }
            if segment.isEmpty || segment == "." {
                continue
            }
            targetURL.appendPathComponent(segment)
        }

        let normalizedRoot = rootDirectory.standardizedFileURL.path
        let normalizedTarget = targetURL.standardizedFileURL.path
        if normalizedTarget == normalizedRoot || normalizedTarget.hasPrefix(normalizedRoot + "/") {
            return targetURL
        }
        return nil
    }

    private static func normalizeRequestPath(_ requestPath: String, isDirectory: Bool) -> String {
        let clean = stripQueryAndFragment(requestPath)
        let decoded = clean.removingPercentEncoding ?? clean
        let segments = decoded.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        if segments.isEmpty {
            return "/"
        }
        let encoded = "/" + segments.map { encodePathSegment($0) }.joined(separator: "/")
        return isDirectory ? encoded + "/" : encoded
    }

    private static func encodePathSegment(_ segment: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func formatHTTPDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    private static func propfindResponseElement(for url: URL, href: String, isDirectory: Bool) throws -> String {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let modDate = (attrs[.modificationDate] as? Date) ?? Date()
        let lastModified = formatHTTPDate(modDate)
        let displayName = escapeXML(url.lastPathComponent)
        let escapedHref = escapeXML(href)

        var element = "  <D:response>\n"
        element += "    <D:href>\(escapedHref)</D:href>\n"
        element += "    <D:propstat>\n"
        element += "      <D:prop>\n"
        element += "        <D:displayname>\(displayName)</D:displayname>\n"
        if isDirectory {
            element += "        <D:resourcetype><D:collection/></D:resourcetype>\n"
        } else {
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            element += "        <D:resourcetype/>\n"
            element += "        <D:getcontentlength>\(fileSize)</D:getcontentlength>\n"
        }
        element += "        <D:getlastmodified>\(lastModified)</D:getlastmodified>\n"
        element += "      </D:prop>\n"
        element += "      <D:status>HTTP/1.1 200 OK</D:status>\n"
        element += "    </D:propstat>\n"
        element += "  </D:response>\n"
        return element
    }
}

private final class StartStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false
    private var _error: Error?

    var error: Error? {
        lock.lock()
        defer { lock.unlock() }
        return _error
    }

    func completeIfNeeded(error: Error?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !completed else { return false }
        completed = true
        _error = error
        return true
    }
}
