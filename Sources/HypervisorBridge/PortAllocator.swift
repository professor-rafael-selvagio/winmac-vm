import Darwin
import Foundation

public enum PortAllocatorError: Error, LocalizedError, Sendable, Equatable {
    case noAvailablePort(ClosedRange<UInt16>)

    public var errorDescription: String? {
        switch self {
        case .noAvailablePort(let range):
            return "No available TCP port found in range \(range.lowerBound)...\(range.upperBound)."
        }
    }
}

public final class PortAllocator: @unchecked Sendable {
    public static let shared = PortAllocator()

    private let lock = NSLock()
    private var allocatedPorts: Set<UInt16> = []

    public init() {}

    public func allocatePort(preferred: UInt16, range: ClosedRange<UInt16> = 9843...9943) throws -> UInt16 {
        lock.lock()
        defer { lock.unlock() }

        if !allocatedPorts.contains(preferred), Self.isPortAvailable(preferred) {
            allocatedPorts.insert(preferred)
            return preferred
        }

        for port in range {
            if !allocatedPorts.contains(port), Self.isPortAvailable(port) {
                allocatedPorts.insert(port)
                return port
            }
        }

        throw PortAllocatorError.noAvailablePort(range)
    }

    public func releasePort(_ port: UInt16) {
        lock.lock()
        defer { lock.unlock() }
        allocatedPorts.remove(port)
    }

    public static func isPortAvailable(_ port: UInt16) -> Bool {
        guard port > 0 else { return false }

        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                Darwin.bind(sock, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        return bindResult == 0
    }
}
