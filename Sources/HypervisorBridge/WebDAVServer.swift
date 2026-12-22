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
    private var activeLocks: [String: String] = [:]

    private static let streamChunkSize = 128 * 1024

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

        let nwPort: NWEndpoint.Port
        if port == 0 {
            nwPort = .any
        } else if let parsedPort = NWEndpoint.Port(rawValue: port) {
            nwPort = parsedPort
        } else {
            throw WebDAVServerError.invalidPort(port)
        }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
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
        activeLocks.removeAll()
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
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.streamChunkSize) { [weak self] data, _, isComplete, error in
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

                if parsed.method.uppercased() == "PUT" {
                    let initialBody = accumulated.subdata(in: bodyStart..<accumulated.count)
                    self.beginStreamingPut(
                        target: parsed.target,
                        headers: parsed.headers,
                        initialBody: initialBody,
                        isComplete: isComplete,
                        connection: connection
                    )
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

    private func beginStreamingPut(
        target: String,
        headers: [String: String],
        initialBody: Data,
        isComplete: Bool,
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

        guard !isReadOnly else {
            sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
            return
        }

        guard let localURL = Self.resolveLocalURL(requestPath: target, rootDirectory: root) else {
            sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
            return
        }

        let fm = FileManager.default
        let parent = localURL.deletingLastPathComponent()
        guard fm.fileExists(atPath: parent.path) else {
            sendResponse(on: connection, status: "409 Conflict", headers: [:], body: Data())
            return
        }

        var isDir: ObjCBool = false
        let existed = fm.fileExists(atPath: localURL.path, isDirectory: &isDir)
        if existed && isDir.boolValue {
            sendResponse(on: connection, status: "405 Method Not Allowed", headers: [:], body: Data())
            return
        }

        let contentLength = max(0, Int64(headers["content-length"] ?? "0") ?? 0)
        let tempURL = parent.appendingPathComponent(".webdav-upload-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tempURL.path, contents: nil) else {
            sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            return
        }

        let fileHandle: FileHandle
        do {
            fileHandle = try FileHandle(forWritingTo: tempURL)
        } catch {
            try? fm.removeItem(at: tempURL)
            sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            return
        }

        var bytesWritten: Int64 = 0
        if !initialBody.isEmpty && contentLength > 0 {
            let toWriteCount = Int(min(Int64(initialBody.count), contentLength))
            let slice = toWriteCount == initialBody.count ? initialBody : initialBody.prefix(toWriteCount)
            do {
                try fileHandle.write(contentsOf: slice)
                bytesWritten += Int64(slice.count)
            } catch {
                try? fileHandle.close()
                try? fm.removeItem(at: tempURL)
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
                return
            }
        }

        if bytesWritten >= contentLength || isComplete {
            finalizePut(
                fileHandle: fileHandle,
                tempURL: tempURL,
                localURL: localURL,
                existed: existed,
                connection: connection
            )
            return
        }

        if headers["expect"]?.lowercased() == "100-continue" {
            let continuePayload = Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)
            connection.send(content: continuePayload, completion: .contentProcessed { [weak self] sendError in
                guard let self else {
                    try? fileHandle.close()
                    try? FileManager.default.removeItem(at: tempURL)
                    connection.cancel()
                    return
                }
                if sendError != nil {
                    try? fileHandle.close()
                    try? FileManager.default.removeItem(at: tempURL)
                    connection.cancel()
                    return
                }
                self.receivePutBody(
                    on: connection,
                    fileHandle: fileHandle,
                    tempURL: tempURL,
                    localURL: localURL,
                    existed: existed,
                    contentLength: contentLength,
                    bytesWritten: bytesWritten
                )
            })
        } else {
            receivePutBody(
                on: connection,
                fileHandle: fileHandle,
                tempURL: tempURL,
                localURL: localURL,
                existed: existed,
                contentLength: contentLength,
                bytesWritten: bytesWritten
            )
        }
    }

    private func receivePutBody(
        on connection: NWConnection,
        fileHandle: FileHandle,
        tempURL: URL,
        localURL: URL,
        existed: Bool,
        contentLength: Int64,
        bytesWritten: Int64
    ) {
        let remaining = max(0, contentLength - bytesWritten)
        let readLimit = Int(min(Int64(Self.streamChunkSize), max(1, remaining)))

        connection.receive(minimumIncompleteLength: 1, maximumLength: readLimit) { [weak self] data, _, isComplete, error in
            guard let self else {
                try? fileHandle.close()
                try? FileManager.default.removeItem(at: tempURL)
                connection.cancel()
                return
            }

            if error != nil {
                try? fileHandle.close()
                try? FileManager.default.removeItem(at: tempURL)
                connection.cancel()
                return
            }

            var updatedWritten = bytesWritten
            if let data, !data.isEmpty {
                let allowed = Int(min(Int64(data.count), max(0, contentLength - updatedWritten)))
                if allowed > 0 {
                    let slice = allowed == data.count ? data : data.prefix(allowed)
                    do {
                        try fileHandle.write(contentsOf: slice)
                        updatedWritten += Int64(slice.count)
                    } catch {
                        try? fileHandle.close()
                        try? FileManager.default.removeItem(at: tempURL)
                        self.sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
                        return
                    }
                }
            }

            if updatedWritten >= contentLength || isComplete {
                self.finalizePut(
                    fileHandle: fileHandle,
                    tempURL: tempURL,
                    localURL: localURL,
                    existed: existed,
                    connection: connection
                )
                return
            }

            self.receivePutBody(
                on: connection,
                fileHandle: fileHandle,
                tempURL: tempURL,
                localURL: localURL,
                existed: existed,
                contentLength: contentLength,
                bytesWritten: updatedWritten
            )
        }
    }

    private func finalizePut(
        fileHandle: FileHandle,
        tempURL: URL,
        localURL: URL,
        existed: Bool,
        connection: NWConnection
    ) {
        let fm = FileManager.default
        do {
            try fileHandle.close()
            if fm.fileExists(atPath: localURL.path) {
                _ = try fm.replaceItemAt(localURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: localURL)
            }
            sendResponse(
                on: connection,
                status: existed ? "204 No Content" : "201 Created",
                headers: [:],
                body: Data()
            )
        } catch {
            try? fileHandle.close()
            try? fm.removeItem(at: tempURL)
            sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
        }
    }

    private func streamFileResponse(
        on connection: NWConnection,
        fileURL: URL,
        fileSize: Int64,
        contentType: String
    ) {
        let fileHandle: FileHandle
        do {
            fileHandle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            return
        }

        var responseText = "HTTP/1.1 200 OK\r\n"
        responseText += "Connection: close\r\n"
        responseText += "Content-Length: \(fileSize)\r\n"
        responseText += "Content-Type: \(contentType)\r\n"
        responseText += "\r\n"

        let headerPayload = Data(responseText.utf8)
        connection.send(content: headerPayload, completion: .contentProcessed { [weak self] error in
            guard let self else {
                try? fileHandle.close()
                connection.cancel()
                return
            }
            if error != nil {
                try? fileHandle.close()
                connection.cancel()
                return
            }
            self.streamNextFileChunk(fileHandle: fileHandle, connection: connection)
        })
    }

    private func streamNextFileChunk(fileHandle: FileHandle, connection: NWConnection) {
        do {
            guard let chunk = try fileHandle.read(upToCount: Self.streamChunkSize), !chunk.isEmpty else {
                try? fileHandle.close()
                connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
                guard let self else {
                    try? fileHandle.close()
                    connection.cancel()
                    return
                }
                if error != nil {
                    try? fileHandle.close()
                    connection.cancel()
                    return
                }
                self.streamNextFileChunk(fileHandle: fileHandle, connection: connection)
            })
        } catch {
            try? fileHandle.close()
            connection.cancel()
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
                : "OPTIONS, GET, HEAD, PROPFIND, PROPPATCH, PUT, MKCOL, DELETE, MOVE, COPY, LOCK, UNLOCK"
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
                let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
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
                        overrideContentLength: Int(fileSize)
                    )
                } else {
                    streamFileResponse(
                        on: connection,
                        fileURL: localURL,
                        fileSize: fileSize,
                        contentType: contentType
                    )
                }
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

        case "MOVE":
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
            guard let destinationHeader = headers["destination"],
                  let destinationPath = Self.extractDestinationPath(destinationHeader) else {
                sendResponse(on: connection, status: "400 Bad Request", headers: [:], body: Data())
                return
            }
            guard let destURL = Self.resolveLocalURL(requestPath: destinationPath, rootDirectory: root) else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            guard destURL.standardizedFileURL.path != localURL.standardizedFileURL.path else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            let destParent = destURL.deletingLastPathComponent()
            guard fm.fileExists(atPath: destParent.path) else {
                sendResponse(on: connection, status: "409 Conflict", headers: [:], body: Data())
                return
            }
            let overwrite = (headers["overwrite"]?.uppercased() ?? "T") != "F"
            let destExisted = fm.fileExists(atPath: destURL.path)
            if destExisted && !overwrite {
                sendResponse(on: connection, status: "412 Precondition Failed", headers: [:], body: Data())
                return
            }
            do {
                if destExisted {
                    try fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: localURL, to: destURL)
                sendResponse(
                    on: connection,
                    status: destExisted ? "204 No Content" : "201 Created",
                    headers: [:],
                    body: Data()
                )
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "COPY":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            guard fm.fileExists(atPath: localURL.path) else {
                sendResponse(on: connection, status: "404 Not Found", headers: [:], body: Data())
                return
            }
            guard let destinationHeader = headers["destination"],
                  let destinationPath = Self.extractDestinationPath(destinationHeader) else {
                sendResponse(on: connection, status: "400 Bad Request", headers: [:], body: Data())
                return
            }
            guard let destURL = Self.resolveLocalURL(requestPath: destinationPath, rootDirectory: root) else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            guard destURL.standardizedFileURL.path != localURL.standardizedFileURL.path else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            let destParent = destURL.deletingLastPathComponent()
            guard fm.fileExists(atPath: destParent.path) else {
                sendResponse(on: connection, status: "409 Conflict", headers: [:], body: Data())
                return
            }
            let overwrite = (headers["overwrite"]?.uppercased() ?? "T") != "F"
            let destExisted = fm.fileExists(atPath: destURL.path)
            if destExisted && !overwrite {
                sendResponse(on: connection, status: "412 Precondition Failed", headers: [:], body: Data())
                return
            }
            do {
                if destExisted {
                    try fm.removeItem(at: destURL)
                }
                try fm.copyItem(at: localURL, to: destURL)
                sendResponse(
                    on: connection,
                    status: destExisted ? "204 No Content" : "201 Created",
                    headers: [:],
                    body: Data()
                )
            } catch {
                sendResponse(on: connection, status: "500 Internal Server Error", headers: [:], body: Data())
            }

        case "PROPPATCH":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: localURL.path, isDirectory: &isDir) else {
                sendResponse(on: connection, status: "404 Not Found", headers: [:], body: Data())
                return
            }
            let cleanTarget = Self.stripQueryAndFragment(target)
            let href = Self.normalizeRequestPath(cleanTarget, isDirectory: isDir.boolValue)
            let escapedHref = Self.escapeXML(href)
            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response>
                <D:href>\(escapedHref)</D:href>
                <D:propstat>
                  <D:prop/>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
            </D:multistatus>
            """
            sendResponse(
                on: connection,
                status: "207 Multi-Status",
                headers: ["Content-Type": "application/xml; charset=utf-8"],
                body: Data(xml.utf8)
            )

        case "LOCK":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            let token = "opaquelocktoken:\(UUID().uuidString.lowercased())"
            let resourcePath = localURL.standardizedFileURL.path
            lock.lock()
            activeLocks[token] = resourcePath
            lock.unlock()

            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:prop xmlns:D="DAV:">
              <D:lockdiscovery>
                <D:activelock>
                  <D:locktype><D:write/></D:locktype>
                  <D:lockscope><D:exclusive/></D:lockscope>
                  <D:depth>0</D:depth>
                  <D:timeout>Second-3600</D:timeout>
                  <D:locktoken>
                    <D:href>\(token)</D:href>
                  </D:locktoken>
                </D:activelock>
              </D:lockdiscovery>
            </D:prop>
            """
            sendResponse(
                on: connection,
                status: "200 OK",
                headers: [
                    "Content-Type": "application/xml; charset=utf-8",
                    "Lock-Token": "<\(token)>",
                ],
                body: Data(xml.utf8)
            )

        case "UNLOCK":
            guard !isReadOnly else {
                sendResponse(on: connection, status: "403 Forbidden", headers: [:], body: Data())
                return
            }
            if let rawToken = headers["lock-token"] {
                let cleaned = rawToken
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
                if !cleaned.isEmpty {
                    lock.lock()
                    activeLocks.removeValue(forKey: cleaned)
                    lock.unlock()
                }
            }
            sendResponse(on: connection, status: "204 No Content", headers: [:], body: Data())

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

        connection.send(content: payload, isComplete: true, completion: .contentProcessed { _ in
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

    private static func extractDestinationPath(_ headerValue: String) -> String? {
        let trimmed = headerValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let components = URLComponents(string: trimmed) else { return nil }
            let path = components.percentEncodedPath
            return path.isEmpty ? "/" : path
        }
        return trimmed
    }

    static func resolveLocalURL(requestPath: String, rootDirectory: URL) -> URL? {
        let clean = stripQueryAndFragment(requestPath)
        guard let decoded = clean.removingPercentEncoding else { return nil }
        if decoded.contains("\0") { return nil }

        let resolvedRoot = rootDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let normalizedRoot = resolvedRoot.path

        let segments = decoded.split(separator: "/").map(String.init)
        var targetURL = resolvedRoot
        for segment in segments {
            if segment == ".." {
                return nil
            }
            if segment.isEmpty || segment == "." {
                continue
            }
            targetURL.appendPathComponent(segment)
        }

        let normalizedTarget = targetURL.standardizedFileURL.path
        guard normalizedTarget == normalizedRoot || normalizedTarget.hasPrefix(normalizedRoot + "/") else {
            return nil
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: targetURL.path) {
            let resolvedTarget = targetURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolvedTarget == normalizedRoot || resolvedTarget.hasPrefix(normalizedRoot + "/") else {
                return nil
            }
            return targetURL
        }

        // Walk up to the nearest existing ancestor (also catching broken symlinks along the path)
        var candidate = targetURL
        while candidate.path != normalizedRoot && candidate.path != "/" {
            if let symlinkDest = try? fm.destinationOfSymbolicLink(atPath: candidate.path) {
                let baseDir = candidate.deletingLastPathComponent()
                let resolvedDestURL: URL
                if symlinkDest.hasPrefix("/") {
                    resolvedDestURL = URL(fileURLWithPath: symlinkDest).standardizedFileURL.resolvingSymlinksInPath()
                } else {
                    resolvedDestURL = baseDir.appendingPathComponent(symlinkDest).standardizedFileURL.resolvingSymlinksInPath()
                }
                let resolvedDestPath = resolvedDestURL.path
                guard resolvedDestPath == normalizedRoot || resolvedDestPath.hasPrefix(normalizedRoot + "/") else {
                    return nil
                }
            }
            if fm.fileExists(atPath: candidate.path) {
                let resolvedAncestor = candidate.resolvingSymlinksInPath().standardizedFileURL.path
                guard resolvedAncestor == normalizedRoot || resolvedAncestor.hasPrefix(normalizedRoot + "/") else {
                    return nil
                }
                return targetURL
            }
            candidate = candidate.deletingLastPathComponent()
        }

        let resolvedAncestor = candidate.resolvingSymlinksInPath().standardizedFileURL.path
        guard resolvedAncestor == normalizedRoot || resolvedAncestor.hasPrefix(normalizedRoot + "/") else {
            return nil
        }
        return targetURL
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
