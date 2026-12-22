import Foundation
import Testing
@testable import VMCore
@testable import WindowsProvisioner

@Suite("WindowsProvisioner Tests")
struct WindowsProvisionerTests {
    private func makeEnvironment(cpuCores: Int, memoryGB: Int, isAppleSilicon: Bool = true) -> EnvironmentStatus {
        EnvironmentStatus(
            isAppleSilicon: isAppleSilicon,
            hostCPUCores: cpuCores,
            hostMemoryGB: memoryGB,
            qemuSystemPath: "/opt/homebrew/bin/qemu-system-aarch64",
            qemuImgPath: "/opt/homebrew/bin/qemu-img",
            swtpmPath: "/opt/homebrew/bin/swtpm",
            uefiFirmwarePath: "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
            hdiutilPath: "/usr/bin/hdiutil"
        )
    }

    @Test("WindowsPreset recommends 4 GB RAM with warning on 8 GB Mac")
    func windowsPresetRecommendFor8GBMac() {
        let env = makeEnvironment(cpuCores: 8, memoryGB: 8)
        let rec = WindowsPreset.recommend(for: env)

        #expect(rec.cpuCores == 4)
        #expect(rec.memoryGB == 4)
        #expect(rec.diskSizeGB == 64)
        #expect(!rec.warnings.isEmpty)
        #expect(rec.warnings.joined(separator: " ").contains("4 GB"))
    }

    @Test("WindowsPreset recommends 8 GB RAM on 16 GB Mac")
    func windowsPresetRecommendFor16GBMac() {
        let env = makeEnvironment(cpuCores: 10, memoryGB: 16)
        let rec = WindowsPreset.recommend(for: env)

        #expect(rec.cpuCores == 5)
        #expect(rec.memoryGB == 8)
        #expect(rec.diskSizeGB == 64)
        #expect(rec.warnings.isEmpty)
    }

    @Test("WindowsPreset recommends 12 GB RAM on 32 GB Mac")
    func windowsPresetRecommendFor32GBMac() {
        let env = makeEnvironment(cpuCores: 14, memoryGB: 32)
        let rec = WindowsPreset.recommend(for: env)

        #expect(rec.cpuCores == 6)
        #expect(rec.memoryGB == 12)
        #expect(rec.diskSizeGB == 64)
        #expect(rec.warnings.isEmpty)
    }

    @Test("WindowsPreset.makeConfig constructs Windows 11 ARM64 VMConfig")
    func windowsPresetMakeConfig() {
        let env = makeEnvironment(cpuCores: 8, memoryGB: 16)
        let config = WindowsPreset.makeConfig(
            env: env,
            windowsISOPath: "/tmp/win11.iso",
            virtioISOPath: "/tmp/virtio.iso",
            sharedFolderPath: "/Users/test/Documentos"
        )

        #expect(config.name == "Windows 11 ARM64")
        #expect(config.cpuCores == 4)
        #expect(config.memoryGB == 8)
        #expect(config.diskSizeGB == 64)
        #expect(config.windowsISOPath == "/tmp/win11.iso")
        #expect(config.virtioISOPath == "/tmp/virtio.iso")
        #expect(config.sharedFolders.count == 1)
        #expect(config.sharedFolders.first?.hostPath == "/Users/test/Documentos")
        #expect(config.enableAutoProvisioning)
    }

    @Test("UnattendGenerator produces valid ARM64 XML with post-install script")
    func unattendGeneratorProducesValidXMLWithPostInstallScript() throws {
        let options = UnattendOptions(
            computerName: "MAC-WIN11",
            username: "Rafael",
            runPostInstallScript: true,
            mountSharedFolder: true
        )
        let xml = UnattendGenerator.generateXML(options: options)

        let document = try XMLDocument(xmlString: xml, options: [])
        #expect(document.rootElement()?.name == "unattend")

        #expect(xml.contains("processorArchitecture=\"arm64\""))
        #expect(xml.contains("BypassNRO"))
        #expect(xml.contains("BypassTPMCheck"))
        #expect(xml.contains("BypassSecureBootCheck"))
        #expect(xml.contains("BypassRAMCheck"))
        #expect(xml.contains("setup-windows.ps1"))
        #expect(xml.contains("<Name>Rafael</Name>"))
        #expect(xml.contains("<ComputerName>MAC-WIN11</ComputerName>"))
    }

    @Test("UnattendGenerator omits post-install command when disabled")
    func unattendGeneratorOmitsPostInstallCommandWhenDisabled() throws {
        let options = UnattendOptions(runPostInstallScript: false, mountSharedFolder: false)
        let xml = UnattendGenerator.generateXML(options: options)

        _ = try XMLDocument(xmlString: xml, options: [])
        #expect(!xml.contains("setup-windows.ps1"))
    }

    @Test("UnattendGenerator generates PowerShell setup script for logging and SMB share")
    func generatePostInstallScript() {
        let scriptWithShare = UnattendGenerator.generatePostInstallScript(mountSharedFolder: true)
        #expect(scriptWithShare.contains(#"C:\WindowsForMac-Setup.log"#))
        #expect(scriptWithShare.contains(#"\\10.0.2.4\qemu"#))
        #expect(scriptWithShare.contains("net use Z:"))
        #expect(scriptWithShare.contains("Arquivos do Mac (Z).lnk"))

        let scriptWithoutShare = UnattendGenerator.generatePostInstallScript(mountSharedFolder: false)
        #expect(scriptWithoutShare.contains(#"C:\WindowsForMac-Setup.log"#))
        #expect(!scriptWithoutShare.contains(#"\\10.0.2.4\qemu"#))
    }

    @Test("ProvisioningDiskBuilder creates real ISO via hdiutil")
    func provisioningDiskBuilderCreatesRealISO() throws {
        let builder = ProvisioningDiskBuilder()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wfm-iso-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let isoURL = tempDir.appendingPathComponent("provisioning.iso")
        let options = UnattendOptions(
            computerName: "TEST-WIN11",
            username: "Tester",
            runPostInstallScript: true,
            mountSharedFolder: true
        )

        try builder.buildProvisioningImage(at: isoURL, options: options)

        #expect(FileManager.default.fileExists(atPath: isoURL.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: isoURL.path)
        let fileSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
        #expect(fileSize > 0)
    }

    @Test("WindowsPreset recommends lighter RAM and 32 GB disk for Linux ARM64 guests")
    func linuxPresetRecommendations() {
        let env8 = makeEnvironment(cpuCores: 8, memoryGB: 8)
        let env16 = makeEnvironment(cpuCores: 10, memoryGB: 16)
        let env32 = makeEnvironment(cpuCores: 14, memoryGB: 32)

        for guest in [VMGuestOS.ubuntu, .debian, .fedora] {
            let rec8 = WindowsPreset.recommend(for: env8, guestOS: guest)
            #expect(rec8.memoryGB == 2)
            #expect(rec8.diskSizeGB == 32)
            #expect(rec8.warnings.isEmpty)

            let rec16 = WindowsPreset.recommend(for: env16, guestOS: guest)
            #expect(rec16.memoryGB == 4)
            #expect(rec16.diskSizeGB == 32)
            #expect(rec16.warnings.isEmpty)

            let rec32 = WindowsPreset.recommend(for: env32, guestOS: guest)
            #expect(rec32.memoryGB == 8)
            #expect(rec32.diskSizeGB == 32)
            #expect(rec32.warnings.isEmpty)
        }
    }

    @Test("WindowsPreset.makeConfig builds Linux ARM64 configs with auto-provisioning disabled")
    func linuxPresetMakeConfig() {
        let env = makeEnvironment(cpuCores: 8, memoryGB: 16)

        for guest in [VMGuestOS.ubuntu, .debian, .fedora] {
            let config = WindowsPreset.makeConfig(
                guestOS: guest,
                env: env,
                windowsISOPath: "/tmp/\(guest.rawValue).iso",
                sharedFolderPath: "/Users/test/Shared"
            )

            #expect(config.guestOS == guest)
            #expect(config.name == guest.displayName)
            #expect(config.memoryGB == 4)
            #expect(config.diskSizeGB == 32)
            #expect(config.enableAutoProvisioning == false)
            #expect(config.bootFromISOFirst == true)
            #expect(config.enableWebDAVSharing == true)
            #expect(config.virtioISOPath == nil)
        }
    }

    @Test("setup-windows.ps1 installs VirtIO ARM64 drivers and mounts WebDAV before SMB fallback")
    func postInstallScriptIncludesVirtIODriversAndWebDAV() {
        let script = UnattendGenerator.generatePostInstallScript(mountSharedFolder: true, webDAVPort: 9843)
        #expect(script.contains("pnputil"))
        #expect(script.contains(#"NetKVM\w11\ARM64"#))
        #expect(script.contains(#"viogpudo\w11\ARM64"#))
        #expect(script.contains("http://10.0.2.2:9843"))
        #expect(script.contains(#"\\10.0.2.4\qemu"#))

        let customPortScript = UnattendGenerator.generatePostInstallScript(mountSharedFolder: true, webDAVPort: 9999)
        #expect(customPortScript.contains("http://10.0.2.2:9999"))
    }

    @Test("VirtIODownloader.defaultDestinationURL resolves inside Application Support downloads")
    func virtioDownloaderDefaultDestinationURL() {
        let url = VirtIODownloader.defaultDestinationURL()
        #expect(url.path.hasSuffix("Library/Application Support/WindowsForMac/downloads/virtio-win.iso"))
        #expect(url.lastPathComponent == "virtio-win.iso")
        #expect(VirtIODownloader.stableISOURL.absoluteString.contains("virtio-win.iso"))
    }
}
