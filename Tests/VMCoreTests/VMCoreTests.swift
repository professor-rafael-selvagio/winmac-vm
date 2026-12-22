import Foundation
import Testing
@testable import VMCore

@Suite("VMCore Tests")
struct VMCoreTests {
    private func makeTempStore() -> (URL, VMStore) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WindowsForMacTests-\(UUID().uuidString)", isDirectory: true)
        return (dir, VMStore(baseDirectory: dir))
    }

    @Test("loadAll returns empty when directory does not exist")
    func loadAllReturnsEmptyWhenDirectoryDoesNotExist() throws {
        let (dir, store) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let configs = try store.loadAll()
        #expect(configs.isEmpty)
    }

    @Test("save and loadAll persist config with ISO8601 and pretty JSON")
    func saveAndLoadAllPersistsConfigWithISO8601AndPrettyJSON() throws {
        let (dir, store) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let folder = SharedFolder(name: "Projetos", hostPath: "/Users/test/Projetos", readOnly: true)
        let config = VMConfig(
            name: "Windows 11 ARM64",
            cpuCores: 6,
            memoryGB: 8,
            diskSizeGB: 80,
            windowsISOPath: "/tmp/win11.iso",
            virtioISOPath: "/tmp/virtio.iso",
            provisioningImagePath: "/tmp/provision.dmg",
            sharedFolders: [folder],
            displayMode: .spice,
            enableAudio: true,
            enableTPM: true,
            enableAutoProvisioning: true,
            enableRetinaScaling: false,
            createdAt: fixedDate
        )

        try store.save(config)

        let configFileURL = store.vmDirectory(for: config.id)
            .appendingPathComponent("config.json", isDirectory: false)
        #expect(FileManager.default.fileExists(atPath: configFileURL.path))

        let rawJSON = try String(contentsOf: configFileURL, encoding: .utf8)
        #expect(rawJSON.contains("\n"))
        #expect(rawJSON.contains("2023-11-14T22:13:20Z"))

        let loaded = try store.loadAll()
        #expect(loaded.count == 1)
        #expect(loaded.first == config)
    }

    @Test("VMConfig decodes cleanly when optional fields are omitted from legacy config.json")
    func vmConfigDecodesLegacyJSONWithDefaults() throws {
        let id = UUID()
        let legacyJSON = """
        {
          "id": "\(id.uuidString)",
          "name": "Legacy VM",
          "cpuCores": 4,
          "memoryGB": 8,
          "diskSizeGB": 64
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(VMConfig.self, from: Data(legacyJSON.utf8))

        #expect(decoded.id == id)
        #expect(decoded.name == "Legacy VM")
        #expect(decoded.enableAutoProvisioning == true)
        #expect(decoded.enableTPM == false)
        #expect(decoded.enableRetinaScaling == true)
        #expect(decoded.enableAudio == true)
        #expect(decoded.displayMode == .cocoa)
        #expect(decoded.sharedFolders.isEmpty)
    }

    @Test("update overwrites existing config without duplicating")
    func updateOverwritesExistingConfigWithoutDuplicating() throws {
        let (dir, store) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_100)
        var config = VMConfig(name: "Initial Name", cpuCores: 4, memoryGB: 4, createdAt: fixedDate)
        try store.save(config)

        config.name = "Updated Name"
        config.cpuCores = 8
        config.memoryGB = 16
        try store.save(config)

        let loaded = try store.loadAll()
        #expect(loaded.count == 1)
        #expect(loaded.first?.name == "Updated Name")
        #expect(loaded.first?.cpuCores == 8)
        #expect(loaded.first?.memoryGB == 16)
    }

    @Test("delete removes VM directory and is idempotent")
    func deleteRemovesVMDirectoryAndIsIdempotent() throws {
        let (dir, store) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = VMConfig(name: "VM 1", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let second = VMConfig(name: "VM 2", createdAt: Date(timeIntervalSince1970: 1_700_000_200))

        try store.save(first)
        try store.save(second)
        #expect(try store.loadAll().count == 2)

        try store.delete(id: first.id)

        #expect(!FileManager.default.fileExists(atPath: store.vmDirectory(for: first.id).path))
        let remaining = try store.loadAll()
        #expect(remaining.count == 1)
        #expect(remaining.first?.id == second.id)

        try store.delete(id: UUID())
    }

    @Test("path helpers return expected VM artifact paths")
    func pathHelpers() {
        let (dir, store) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let id = UUID()
        let expectedVMDir = dir
            .appendingPathComponent("vms", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)

        #expect(store.vmDirectory(for: id).standardizedFileURL == expectedVMDir.standardizedFileURL)
        #expect(store.diskImageURL(for: id).lastPathComponent == "disk.qcow2")
        #expect(store.diskImageURL(for: id).deletingLastPathComponent().standardizedFileURL == expectedVMDir.standardizedFileURL)
        #expect(store.efiVarsURL(for: id).lastPathComponent == "efivars.fd")
        #expect(store.tpmDirectory(for: id).lastPathComponent == "tpm")
        #expect(store.tpmSocketURL(for: id).lastPathComponent.hasSuffix("-tpm.sock"))
        #expect(store.tpmSocketURL(for: id).path.utf8.count < 104)
        #expect(store.qmpSocketURL(for: id).lastPathComponent.hasSuffix("-qmp.sock"))
        #expect(store.qmpSocketURL(for: id).path.utf8.count < 104)
        #expect(store.provisioningImageURL(for: id).lastPathComponent == "provision.dmg")
    }

    @Test("EnvironmentChecker.inspect returns host metrics")
    func environmentCheckerInspectReturnsHostMetrics() {
        let status = EnvironmentChecker.inspect()

        #expect(status.hostCPUCores > 0)
        #expect(status.hostMemoryGB > 0)
        #expect(status.hdiutilPath != nil)

        #if arch(arm64)
        #expect(status.isAppleSilicon)
        #else
        #expect(!status.isAppleSilicon)
        #endif
    }

    @Test("EnvironmentStatus computed properties when ready")
    func environmentStatusComputedPropertiesWhenReady() {
        let status = EnvironmentStatus(
            isAppleSilicon: true,
            hostCPUCores: 10,
            hostMemoryGB: 16,
            qemuSystemPath: "/opt/homebrew/bin/qemu-system-aarch64",
            qemuImgPath: "/opt/homebrew/bin/qemu-img",
            swtpmPath: "/opt/homebrew/bin/swtpm",
            uefiFirmwarePath: "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
            hdiutilPath: "/usr/bin/hdiutil"
        )

        #expect(status.isReadyToRun)
        #expect(status.missingDependencies.isEmpty)
        #expect(status.recommendedBrewCommand == "brew install qemu swtpm")
    }

    @Test("EnvironmentStatus computed properties when dependencies are missing")
    func environmentStatusComputedPropertiesWhenMissingDependencies() {
        let missingAll = EnvironmentStatus(
            isAppleSilicon: true,
            hostCPUCores: 8,
            hostMemoryGB: 16,
            qemuSystemPath: nil,
            qemuImgPath: nil,
            swtpmPath: nil,
            uefiFirmwarePath: nil,
            hdiutilPath: "/usr/bin/hdiutil"
        )
        #expect(!missingAll.isReadyToRun)
        #expect(missingAll.missingDependencies == ["qemu", "swtpm"])

        let missingFirmwareOnly = EnvironmentStatus(
            isAppleSilicon: true,
            hostCPUCores: 8,
            hostMemoryGB: 16,
            qemuSystemPath: "/opt/homebrew/bin/qemu-system-aarch64",
            qemuImgPath: "/opt/homebrew/bin/qemu-img",
            swtpmPath: "/opt/homebrew/bin/swtpm",
            uefiFirmwarePath: nil,
            hdiutilPath: "/usr/bin/hdiutil"
        )
        #expect(!missingFirmwareOnly.isReadyToRun)
        #expect(missingFirmwareOnly.missingDependencies == ["edk2-aarch64-code.fd"])

        let intelHost = EnvironmentStatus(
            isAppleSilicon: false,
            hostCPUCores: 8,
            hostMemoryGB: 16,
            qemuSystemPath: "/usr/local/bin/qemu-system-aarch64",
            qemuImgPath: "/usr/local/bin/qemu-img",
            swtpmPath: "/usr/local/bin/swtpm",
            uefiFirmwarePath: "/usr/local/share/qemu/edk2-aarch64-code.fd",
            hdiutilPath: "/usr/bin/hdiutil"
        )
        #expect(!intelHost.isReadyToRun)
        #expect(intelHost.missingDependencies.isEmpty)
    }

    @Test("UpdateChecker compares semantic versions accurately")
    func updateCheckerComparesSemVer() {
        #expect(UpdateChecker.isVersion("1.1.1", newerThan: "1.1.0"))
        #expect(UpdateChecker.isVersion("v1.2.0", newerThan: "1.1.9"))
        #expect(UpdateChecker.isVersion("2.0.0", newerThan: "1.9.9"))
        #expect(!UpdateChecker.isVersion("1.1.1", newerThan: "1.1.1"))
        #expect(!UpdateChecker.isVersion("1.0.9", newerThan: "1.1.0"))
    }

    @Test("UpdateChecker parses GitHub latest release JSON with DMG asset")
    func updateCheckerParsesGitHubReleaseJSON() throws {
        let json = """
        {
          "tag_name": "v1.1.1",
          "name": "WinMac VM v1.1.1 (Apple Silicon)",
          "body": "Correções ABNT2 e verificador de atualizações.",
          "html_url": "https://github.com/professor-rafael-selvagio/winmac-vm/releases/tag/v1.1.1",
          "assets": [
            {
              "name": "WinMacVM-1.1.1-arm64.dmg.sha256",
              "browser_download_url": "https://example.com/WinMacVM-1.1.1-arm64.dmg.sha256"
            },
            {
              "name": "WinMacVM-1.1.1-arm64.dmg",
              "browser_download_url": "https://example.com/WinMacVM-1.1.1-arm64.dmg"
            }
          ]
        }
        """

        let info = try UpdateChecker.parseLatestReleaseJSON(Data(json.utf8))
        #expect(info.version == "1.1.1")
        #expect(info.tagName == "v1.1.1")
        #expect(info.title == "WinMac VM v1.1.1 (Apple Silicon)")
        #expect(info.dmgDownloadURL?.absoluteString == "https://example.com/WinMacVM-1.1.1-arm64.dmg")
        #expect(info.sha256DownloadURL?.absoluteString == "https://example.com/WinMacVM-1.1.1-arm64.dmg.sha256")
    }

    @Test("UpdateChecker computes, parses, and verifies SHA-256 checksums")
    func updateCheckerSHA256Verification() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SHA256Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("sample.bin")
        let payload = Data("winmac-vm-v1.2.0-sha256-test".utf8)
        try payload.write(to: fileURL)

        let computed = try UpdateChecker.computeSHA256(for: fileURL)
        #expect(computed.count == 64)
        #expect(computed == computed.lowercased())

        let shasumOutput = "\(computed.uppercased())  WinMacVM-1.2.0-arm64.dmg\n"
        let parsed = UpdateChecker.parseSHA256Checksum(shasumOutput)
        #expect(parsed == computed)
        #expect(UpdateChecker.parseSHA256Checksum("invalid-checksum") == nil)

        #expect(try UpdateChecker.verifySHA256(of: fileURL, expectedHex: computed.uppercased()))
        let wrongHex = String(repeating: "0", count: 64)
        #expect(try !UpdateChecker.verifySHA256(of: fileURL, expectedHex: wrongHex))
    }
}
