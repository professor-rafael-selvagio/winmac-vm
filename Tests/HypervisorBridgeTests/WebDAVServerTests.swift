import Foundation
import Testing
@testable import HypervisorBridge

@Suite("WebDAVServer Tests")
struct WebDAVServerTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebDAVServerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }

    @Test("Binds strictly to 127.0.0.1 on ephemeral port and advertises WebDAV methods")
    func loopbackBindAndOptions() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let server = WebDAVServer()
        try server.start(rootDirectory: root, port: 0, readOnly: false)
        defer { server.stop() }

        #expect(server.isRunning)
        #expect(server.listeningPort > 0)

        let session = makeEphemeralSession()
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.listeningPort)/")!)
        request.httpMethod = "OPTIONS"

        let (_, response) = try await session.data(for: request)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)

        let allow = http.value(forHTTPHeaderField: "Allow") ?? ""
        for method in ["OPTIONS", "GET", "HEAD", "PROPFIND", "PROPPATCH", "PUT", "MKCOL", "DELETE", "MOVE", "COPY", "LOCK", "UNLOCK"] {
            #expect(allow.contains(method), "Expected Allow header to contain \(method), got: \(allow)")
        }
    }

    @Test("Rejects symlink escapes in resolveLocalURL")
    func symlinkEscapeRejection() throws {
        let root = try makeTempDirectory()
        let outside = try makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }

        let fm = FileManager.default
        let outsideFile = outside.appendingPathComponent("secret.txt")
        try Data("top-secret".utf8).write(to: outsideFile)

        // 1. Existing symlink pointing to file outside root
        let fileSymlink = root.appendingPathComponent("escape-file.txt")
        try fm.createSymbolicLink(at: fileSymlink, withDestinationURL: outsideFile)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/escape-file.txt", rootDirectory: root) == nil)

        // 2. Existing symlink pointing to directory outside root
        let dirSymlink = root.appendingPathComponent("escape-dir")
        try fm.createSymbolicLink(at: dirSymlink, withDestinationURL: outside)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/escape-dir", rootDirectory: root) == nil)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/escape-dir/secret.txt", rootDirectory: root) == nil)

        // 3. Non-existent child under a symlinked directory pointing outside root
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/escape-dir/new-file.txt", rootDirectory: root) == nil)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/escape-dir/nested/new-file.txt", rootDirectory: root) == nil)

        // 4. Broken symlink pointing outside root
        let danglingSymlink = root.appendingPathComponent("dangling-escape")
        try fm.createSymbolicLink(atPath: danglingSymlink.path, withDestinationPath: outside.appendingPathComponent("does-not-exist").path)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/dangling-escape", rootDirectory: root) == nil)

        // 5. Valid internal symlink pointing inside root is allowed
        let internalDir = root.appendingPathComponent("subdir", isDirectory: true)
        try fm.createDirectory(at: internalDir, withIntermediateDirectories: true)
        let internalSymlink = root.appendingPathComponent("internal-link")
        try fm.createSymbolicLink(at: internalSymlink, withDestinationURL: internalDir)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/internal-link/child.txt", rootDirectory: root) != nil)

        // 6. Regular non-existent path inside root is allowed
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/normal-new-file.txt", rootDirectory: root) != nil)
    }

    @Test("Streams large PUT and GET payloads (> 512 KB) without corruption")
    func streamingPutAndGet() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let server = WebDAVServer()
        try server.start(rootDirectory: root, port: 0, readOnly: false)
        defer { server.stop() }

        let session = makeEphemeralSession()
        defer { session.invalidateAndCancel() }

        // 640 KB deterministic payload (exceeds 512 KB and spans multiple 128 KB chunks)
        let payloadSize = 640 * 1024
        var payload = Data(count: payloadSize)
        payload.withUnsafeMutableBytes { rawBuffer in
            guard let ptr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            for i in 0..<payloadSize {
                ptr[i] = UInt8((i &* 31 &+ 17) & 0xFF)
            }
        }

        let fileURL = URL(string: "http://127.0.0.1:\(server.listeningPort)/large-stream.bin")!

        // PUT
        var putReq = URLRequest(url: fileURL)
        putReq.httpMethod = "PUT"
        putReq.httpBody = payload
        let (_, putResp) = try await session.data(for: putReq)
        let putHTTP = try #require(putResp as? HTTPURLResponse)
        #expect(putHTTP.statusCode == 201)

        // Verify on disk and ensure no leftover temp files
        let diskData = try Data(contentsOf: root.appendingPathComponent("large-stream.bin"))
        #expect(diskData == payload)
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(entries.filter { $0.hasPrefix(".webdav-upload-") }.isEmpty)

        // GET
        var getReq = URLRequest(url: fileURL)
        getReq.httpMethod = "GET"
        let (downloaded, getResp) = try await session.data(for: getReq)
        let getHTTP = try #require(getResp as? HTTPURLResponse)
        #expect(getHTTP.statusCode == 200)
        #expect(downloaded == payload)
    }

    @Test("Supports MOVE, COPY, PROPPATCH, LOCK, and UNLOCK")
    func webDAVExtendedMethods() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let initialContent = Data("hello-webdav-v1.2".utf8)
        try initialContent.write(to: root.appendingPathComponent("source.txt"))

        let server = WebDAVServer()
        try server.start(rootDirectory: root, port: 0, readOnly: false)
        defer { server.stop() }

        let session = makeEphemeralSession()
        defer { session.invalidateAndCancel() }

        let base = "http://127.0.0.1:\(server.listeningPort)"

        // COPY /source.txt -> /copied.txt
        var copyReq = URLRequest(url: URL(string: "\(base)/source.txt")!)
        copyReq.httpMethod = "COPY"
        copyReq.setValue("\(base)/copied.txt", forHTTPHeaderField: "Destination")
        let (_, copyResp) = try await session.data(for: copyReq)
        let copyHTTP = try #require(copyResp as? HTTPURLResponse)
        #expect(copyHTTP.statusCode == 201)
        #expect(try Data(contentsOf: root.appendingPathComponent("copied.txt")) == initialContent)

        // MOVE /copied.txt -> /source.txt with Overwrite: F should fail with 412
        var moveFailReq = URLRequest(url: URL(string: "\(base)/copied.txt")!)
        moveFailReq.httpMethod = "MOVE"
        moveFailReq.setValue("/source.txt", forHTTPHeaderField: "Destination")
        moveFailReq.setValue("F", forHTTPHeaderField: "Overwrite")
        let (_, moveFailResp) = try await session.data(for: moveFailReq)
        let moveFailHTTP = try #require(moveFailResp as? HTTPURLResponse)
        #expect(moveFailHTTP.statusCode == 412)

        // MOVE /copied.txt -> /moved.txt
        var moveReq = URLRequest(url: URL(string: "\(base)/copied.txt")!)
        moveReq.httpMethod = "MOVE"
        moveReq.setValue("\(base)/moved.txt", forHTTPHeaderField: "Destination")
        let (_, moveResp) = try await session.data(for: moveReq)
        let moveHTTP = try #require(moveResp as? HTTPURLResponse)
        #expect(moveHTTP.statusCode == 201)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("copied.txt").path))
        #expect(try Data(contentsOf: root.appendingPathComponent("moved.txt")) == initialContent)

        // PROPPATCH /moved.txt
        var proppatchReq = URLRequest(url: URL(string: "\(base)/moved.txt")!)
        proppatchReq.httpMethod = "PROPPATCH"
        proppatchReq.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <D:propertyupdate xmlns:D="DAV:"><D:set><D:prop><D:displayname>moved.txt</D:displayname></D:prop></D:set></D:propertyupdate>
        """.utf8)
        let (proppatchData, proppatchResp) = try await session.data(for: proppatchReq)
        let proppatchHTTP = try #require(proppatchResp as? HTTPURLResponse)
        #expect(proppatchHTTP.statusCode == 207)
        let proppatchXML = String(decoding: proppatchData, as: UTF8.self)
        #expect(proppatchXML.contains("<D:multistatus"))
        #expect(proppatchXML.contains("HTTP/1.1 200 OK"))

        // LOCK /moved.txt
        var lockReq = URLRequest(url: URL(string: "\(base)/moved.txt")!)
        lockReq.httpMethod = "LOCK"
        lockReq.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <D:lockinfo xmlns:D="DAV:"><D:lockscope><D:exclusive/></D:lockscope><D:locktype><D:write/></D:locktype></D:lockinfo>
        """.utf8)
        let (lockData, lockResp) = try await session.data(for: lockReq)
        let lockHTTP = try #require(lockResp as? HTTPURLResponse)
        #expect(lockHTTP.statusCode == 200)
        let lockTokenHeader = try #require(lockHTTP.value(forHTTPHeaderField: "Lock-Token"))
        #expect(lockTokenHeader.contains("opaquelocktoken:"))
        let lockXML = String(decoding: lockData, as: UTF8.self)
        #expect(lockXML.contains("<D:lockdiscovery>"))
        #expect(lockXML.contains("<D:locktoken>"))

        // UNLOCK /moved.txt
        var unlockReq = URLRequest(url: URL(string: "\(base)/moved.txt")!)
        unlockReq.httpMethod = "UNLOCK"
        unlockReq.setValue(lockTokenHeader, forHTTPHeaderField: "Lock-Token")
        let (_, unlockResp) = try await session.data(for: unlockReq)
        let unlockHTTP = try #require(unlockResp as? HTTPURLResponse)
        #expect(unlockHTTP.statusCode == 204)
    }
}
