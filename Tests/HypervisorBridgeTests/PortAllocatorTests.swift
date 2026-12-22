import Foundation
import Testing
@testable import HypervisorBridge
import VMCore

@Suite("PortAllocator Tests")
struct PortAllocatorTests {
    private func makeDefaultPaths() -> QEMURunPaths {
        QEMURunPaths(
            diskURL: URL(fileURLWithPath: "/tmp/vm/disk.qcow2"),
            efiCodePath: "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
            efiVarsURL: URL(fileURLWithPath: "/tmp/vm/efivars.fd"),
            tpmSocketURL: URL(fileURLWithPath: "/tmp/vm/swtpm.sock"),
            qmpSocketURL: URL(fileURLWithPath: "/tmp/vm/qmp.sock"),
            provisioningImageURL: nil
        )
    }

    @Test("Sequential allocations do not collide within dedicated range")
    func sequentialAllocationsDoNotCollide() throws {
        let allocator = PortAllocator()
        let range: ClosedRange<UInt16> = 19843...19850
        let preferred: UInt16 = 19843

        let first = try allocator.allocatePort(preferred: preferred, range: range)
        let second = try allocator.allocatePort(preferred: preferred, range: range)
        let third = try allocator.allocatePort(preferred: preferred, range: range)

        #expect(first != second)
        #expect(second != third)
        #expect(first != third)
        #expect(range.contains(first))
        #expect(range.contains(second))
        #expect(range.contains(third))
    }

    @Test("Releasing preferred port allows it to be re-allocated")
    func releaseAndReallocatePreferredPort() throws {
        let allocator = PortAllocator()
        let range: ClosedRange<UInt16> = 19860...19865
        let preferred: UInt16 = 19860

        let first = try allocator.allocatePort(preferred: preferred, range: range)
        #expect(first == preferred)

        let second = try allocator.allocatePort(preferred: preferred, range: range)
        #expect(second != preferred)

        allocator.releasePort(first)

        let reallocated = try allocator.allocatePort(preferred: preferred, range: range)
        #expect(reallocated == preferred)
    }

    @Test("Exhausting port range throws PortAllocatorError.noAvailablePort")
    func exhaustingRangeThrows() throws {
        let allocator = PortAllocator()
        let range: ClosedRange<UInt16> = 19870...19871

        _ = try allocator.allocatePort(preferred: 19870, range: range)
        _ = try allocator.allocatePort(preferred: 19870, range: range)

        #expect(throws: PortAllocatorError.noAvailablePort(range)) {
            _ = try allocator.allocatePort(preferred: 19870, range: range)
        }
    }

    @Test("QEMUArgumentBuilder uses custom spicePort when provided")
    func qemuArgumentBuilderCustomSpicePort() {
        let config = VMConfig(
            name: "Win11 Spice",
            cpuCores: 4,
            memoryGB: 8,
            diskSizeGB: 64,
            displayMode: .spice
        )
        let paths = makeDefaultPaths()

        let defaultArgs = QEMUArgumentBuilder.buildArguments(config: config, paths: paths)
        if let spiceIdx = defaultArgs.firstIndex(of: "-spice"), spiceIdx + 1 < defaultArgs.count {
            #expect(defaultArgs[spiceIdx + 1] == "port=5930,addr=127.0.0.1,disable-ticketing=on")
        } else {
            Issue.record("Expected -spice argument in defaultArgs")
        }

        let customArgs = QEMUArgumentBuilder.buildArguments(config: config, paths: paths, spicePort: 5935)
        if let spiceIdx = customArgs.firstIndex(of: "-spice"), spiceIdx + 1 < customArgs.count {
            #expect(customArgs[spiceIdx + 1] == "port=5935,addr=127.0.0.1,disable-ticketing=on")
        } else {
            Issue.record("Expected -spice argument in customArgs")
        }
    }
}
