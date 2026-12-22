import Darwin
import Foundation

public enum QMPClientError: Error, LocalizedError, Sendable {
    case socketCreationFailed(Int32)
    case socketPathTooLong(String)
    case connectionFailed(Int32)
    case sendFailed(Int32)
    case receiveFailed(Int32)
    case handshakeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .socketCreationFailed(let code):
            return "Falha ao criar socket QMP (errno \(code))."
        case .socketPathTooLong(let path):
            return "Caminho do socket QMP excede o limite do sistema: \(path)"
        case .connectionFailed(let code):
            return "Falha ao conectar ao socket QMP (errno \(code))."
        case .sendFailed(let code):
            return "Falha ao enviar comando QMP (errno \(code))."
        case .receiveFailed(let code):
            return "Falha ao ler resposta QMP (errno \(code))."
        case .handshakeFailed(let response):
            return "Falha no handshake QMP: \(response)"
        }
    }
}

public final class QMPClient: @unchecked Sendable {
    public let socketURL: URL

    private let lock = NSLock()
    private var fileDescriptor: Int32 = -1
    private var readBuffer = Data()

    public init(socketURL: URL) {
        self.socketURL = socketURL
    }

    deinit {
        disconnect()
    }

    public func connect() throws {
        lock.lock()
        defer { lock.unlock() }
        try connectLocked()
    }

    public func disconnect() {
        lock.lock()
        defer { lock.unlock() }
        disconnectLocked()
    }

    @discardableResult
    public func sendCommand(_ command: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }

        if fileDescriptor < 0 {
            try connectLocked()
        }

        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: String
        if trimmed.hasPrefix("{") {
            payload = trimmed + "\r\n"
        } else {
            payload = "{\"execute\":\"\(trimmed)\"}\r\n"
        }

        do {
            try writeAllLocked(payload)
            return try readCommandResponseLocked()
        } catch {
            disconnectLocked()
            throw error
        }
    }

    public func systemPowerdown() throws {
        _ = try sendCommand("system_powerdown")
    }

    public func pause() throws {
        _ = try sendCommand("stop")
    }

    public func resume() throws {
        _ = try sendCommand("cont")
    }

    public func quit() throws {
        _ = try sendCommand("quit")
    }

    public static func buildSendKeyCommand(keys: [String], holdTimeMs: Int = 100) -> String {
        let clampedHold = max(0, holdTimeMs)
        let keyEntries = keys.map { key -> String in
            let escaped = key
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "{\"type\":\"qcode\",\"data\":\"\(escaped)\"}"
        }.joined(separator: ",")
        return "{\"execute\":\"send-key\",\"arguments\":{\"keys\":[\(keyEntries)],\"hold-time\":\(clampedHold)}}"
    }

    public func sendKeyCombination(_ keys: [String], holdTimeMs: Int = 100) throws {
        guard !keys.isEmpty else { return }
        let command = Self.buildSendKeyCommand(keys: keys, holdTimeMs: holdTimeMs)
        _ = try sendCommand(command)
    }

    public func sendShiftF10() throws {
        try sendKeyCombination(["shift", "f10"])
    }

    public func sendCtrlAltDelete() throws {
        try sendKeyCombination(["ctrl", "alt", "delete"])
    }

    public func sendWinR() throws {
        try sendKeyCombination(["meta_l", "r"])
    }

    public enum KeyboardLayout: String, Sendable, CaseIterable {
        case abnt2
        case us
    }

    public static func qcodes(for character: Character, layout: KeyboardLayout = .abnt2) -> [String]? {
        switch character {
        case "a"..."z":
            return [String(character)]
        case "A"..."Z":
            return ["shift", String(character).lowercased()]
        case "0"..."9":
            return [String(character)]
        case " ":
            return ["spc"]
        case "\n", "\r":
            return ["ret"]
        case "\t":
            return ["tab"]
        case "-":
            return ["minus"]
        case "_":
            return ["shift", "minus"]
        case "=":
            return ["equal"]
        case "+":
            return ["shift", "equal"]
        case ",":
            return ["comma"]
        case "<":
            return ["shift", "comma"]
        case ".":
            return ["dot"]
        case ">":
            return ["shift", "dot"]
        case "/":
            return ["kp_divide"]
        case "*":
            return ["kp_multiply"]
        case "!":
            return ["shift", "1"]
        case "@":
            return ["shift", "2"]
        case "#":
            return ["shift", "3"]
        case "$":
            return ["shift", "4"]
        case "%":
            return ["shift", "5"]
        case "&":
            return ["shift", "7"]
        case "(":
            return ["shift", "9"]
        case ")":
            return ["shift", "0"]
        default:
            break
        }

        switch layout {
        case .abnt2:
            switch character {
            case ";":
                return ["slash"]
            case ":":
                return ["shift", "slash"]
            case "?":
                return ["alt_r", "w"]
            case "\\":
                return ["less"]
            case "|":
                return ["shift", "less"]
            case "'":
                return ["grave_accent"]
            case "\"":
                return ["shift", "grave_accent"]
            case "[":
                return ["bracket_right"]
            case "{":
                return ["shift", "bracket_right"]
            case "]":
                return ["backslash"]
            case "}":
                return ["shift", "backslash"]
            case "ç":
                return ["semicolon"]
            case "Ç":
                return ["shift", "semicolon"]
            default:
                return nil
            }
        case .us:
            switch character {
            case ";":
                return ["semicolon"]
            case ":":
                return ["shift", "semicolon"]
            case "?":
                return ["shift", "slash"]
            case "\\":
                return ["backslash"]
            case "|":
                return ["shift", "backslash"]
            case "'":
                return ["apostrophe"]
            case "\"":
                return ["shift", "apostrophe"]
            case "[":
                return ["bracket_left"]
            case "{":
                return ["shift", "bracket_left"]
            case "]":
                return ["bracket_right"]
            case "}":
                return ["shift", "bracket_right"]
            case "`":
                return ["grave_accent"]
            case "~":
                return ["shift", "grave_accent"]
            case "^":
                return ["shift", "6"]
            default:
                return nil
            }
        }
    }

    public func typeText(_ text: String, layout: KeyboardLayout = .abnt2, keyDelayMs: UInt32 = 15) throws {
        for char in text {
            guard let keys = Self.qcodes(for: char, layout: layout) else { continue }
            try sendKeyCombination(keys, holdTimeMs: 25)
            if keyDelayMs > 0 {
                usleep(keyDelayMs * 1000)
            }
        }
    }

    // MARK: - Private Socket Helpers (must hold lock)

    private func connectLocked() throws {
        disconnectLocked()

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw QMPClientError.socketCreationFailed(errno)
        }

        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = Array(socketURL.path.utf8)
        let maxPathLength = MemoryLayout.size(ofValue: addr.sun_path) - 1
        guard pathBytes.count <= maxPathLength else {
            Darwin.close(fd)
            throw QMPClientError.socketPathTooLong(socketURL.path)
        }

        withUnsafeMutablePointer(to: &addr.sun_path) { sunPathPtr in
            sunPathPtr.withMemoryRebound(to: UInt8.self, capacity: maxPathLength + 1) { ptr in
                for (idx, byte) in pathBytes.enumerated() {
                    ptr[idx] = byte
                }
                ptr[pathBytes.count] = 0
            }
        }

        let connectResult = withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddrPtr in
                Darwin.connect(fd, sockAddrPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw QMPClientError.connectionFailed(err)
        }

        fileDescriptor = fd
        readBuffer.removeAll(keepingCapacity: true)

        do {
            // 1. Read QMP greeting banner
            _ = try readLineLocked()
            // 2. Negotiate capabilities
            try writeAllLocked("{\"execute\":\"qmp_capabilities\"}\r\n")
            let response = try readCommandResponseLocked()
            if response.contains("\"error\"") {
                throw QMPClientError.handshakeFailed(response)
            }
        } catch {
            disconnectLocked()
            throw error
        }
    }

    private func disconnectLocked() {
        if fileDescriptor >= 0 {
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
        }
        readBuffer.removeAll(keepingCapacity: false)
    }

    private func writeAllLocked(_ string: String) throws {
        guard fileDescriptor >= 0 else {
            throw QMPClientError.sendFailed(EBADF)
        }
        let bytes = Array(string.utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { rawBuf in
                Darwin.send(fileDescriptor, rawBuf.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
            }
            if written <= 0 {
                throw QMPClientError.sendFailed(errno)
            }
            offset += written
        }
    }

    private func readCommandResponseLocked() throws -> String {
        // Skip asynchronous QMP event messages until a return or error response arrives
        for _ in 0..<16 {
            let line = try readLineLocked()
            if line.contains("\"return\"") || line.contains("\"error\"") {
                return line
            }
        }
        return try readLineLocked()
    }

    private func readLineLocked() throws -> String {
        guard fileDescriptor >= 0 else {
            throw QMPClientError.receiveFailed(EBADF)
        }

        var chunk = [UInt8](repeating: 0, count: 4096)

        while true {
            if let newlineIndex = readBuffer.firstIndex(of: 0x0A) {
                let lineData = readBuffer.subdata(in: 0..<newlineIndex)
                readBuffer.removeSubrange(0...newlineIndex)
                let line = String(data: lineData, encoding: .utf8) ?? ""
                return line.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let bytesRead = Darwin.recv(fileDescriptor, &chunk, chunk.count, 0)
            if bytesRead < 0 {
                throw QMPClientError.receiveFailed(errno)
            }
            if bytesRead == 0 {
                if !readBuffer.isEmpty {
                    let remaining = String(data: readBuffer, encoding: .utf8) ?? ""
                    readBuffer.removeAll(keepingCapacity: true)
                    return remaining.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                throw QMPClientError.receiveFailed(ECONNRESET)
            }

            readBuffer.append(contentsOf: chunk[0..<bytesRead])
        }
    }
}
