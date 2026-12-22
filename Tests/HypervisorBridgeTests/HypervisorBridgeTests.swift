import Foundation
import Testing
@testable import HypervisorBridge
import VMCore

@Suite("HypervisorBridge Tests")
struct HypervisorBridgeTests {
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

    @Test("QEMURunPaths stores all path properties")
    func qemuRunPathsProperties() {
        let provURL = URL(fileURLWithPath: "/tmp/vm/provisioning.img")
        let paths = QEMURunPaths(
            diskURL: URL(fileURLWithPath: "/tmp/vm/disk.qcow2"),
            efiCodePath: "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
            efiVarsURL: URL(fileURLWithPath: "/tmp/vm/efivars.fd"),
            tpmSocketURL: URL(fileURLWithPath: "/tmp/vm/swtpm.sock"),
            qmpSocketURL: URL(fileURLWithPath: "/tmp/vm/qmp.sock"),
            provisioningImageURL: provURL
        )

        #expect(paths.diskURL.path == "/tmp/vm/disk.qcow2")
        #expect(paths.efiCodePath == "/opt/homebrew/share/qemu/edk2-aarch64-code.fd")
        #expect(paths.efiVarsURL.path == "/tmp/vm/efivars.fd")
        #expect(paths.tpmSocketURL.path == "/tmp/vm/swtpm.sock")
        #expect(paths.qmpSocketURL.path == "/tmp/vm/qmp.sock")
        #expect(paths.provisioningImageURL == provURL)
    }

    @Test("QEMUArgumentBuilder builds HVF, UEFI, TPM, Cocoa, Audio, and QMP arguments")
    func buildArgumentsCoreHVFAndUEFIAndTPM() {
        let config = VMConfig(
            name: "Win11 ARM64",
            cpuCores: 6,
            memoryGB: 8,
            diskSizeGB: 80,
            displayMode: .cocoa,
            enableAudio: true,
            enableTPM: true
        )
        let paths = makeDefaultPaths()

        let args = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            allowHVFTPM: true
        )

        let argsDefaultHVF = QEMUArgumentBuilder.buildArguments(config: config, paths: paths)
        #expect(!argsDefaultHVF.contains("-tpmdev"))

        #expect(containsPair(args, "-name", "Win11 ARM64"))
        #expect(QEMUArgumentBuilder.sanitizeWindowTitle("Windows 11 — Área de Trabalho") == "Windows 11 - Area de Trabalho")
        #expect(containsPair(args, "-M", "virt,highmem=on"))
        #expect(containsPair(args, "-accel", "hvf"))
        #expect(containsPair(args, "-cpu", "host"))
        #expect(containsPair(args, "-smp", "cpus=6"))
        #expect(containsPair(args, "-m", "8G"))

        #expect(containsPair(args, "-drive", "if=pflash,format=raw,readonly=on,file=/opt/homebrew/share/qemu/edk2-aarch64-code.fd"))
        #expect(containsPair(args, "-drive", "if=pflash,format=raw,file=/tmp/vm/efivars.fd"))

        #expect(containsPair(args, "-drive", "if=none,id=hd0,file=/tmp/vm/disk.qcow2,format=qcow2,cache=writethrough"))
        #expect(containsPair(args, "-device", "nvme,drive=hd0,serial=wfm0,bootindex=1"))

        #expect(containsPair(args, "-chardev", "socket,id=chrtpm,path=/tmp/vm/swtpm.sock"))
        #expect(containsPair(args, "-tpmdev", "emulator,id=tpm0,chardev=chrtpm"))
        #expect(containsPair(args, "-device", "tpm-tis-device,tpmdev=tpm0"))

        #expect(containsPair(args, "-device", "ramfb"))
        #expect(containsPair(args, "-display", "cocoa,show-cursor=on,zoom-to-fit=on"))

        #expect(containsPair(args, "-device", "qemu-xhci"))
        #expect(containsPair(args, "-device", "usb-kbd"))
        #expect(containsPair(args, "-device", "usb-tablet"))

        #expect(containsPair(args, "-audiodev", "coreaudio,id=audio0"))
        #expect(containsPair(args, "-device", "intel-hda"))
        #expect(containsPair(args, "-device", "hda-duplex,audiodev=audio0"))

        #expect(containsPair(args, "-qmp", "unix:/tmp/vm/qmp.sock,server=on,wait=off"))
    }

    @Test("QEMUArgumentBuilder attaches ISOs and provisioning image and honors disabled TPM/Audio")
    func buildArgumentsISOsAndProvisioningImage() {
        let config = VMConfig(
            name: "Win11 Install",
            windowsISOPath: "/Users/test/Win11_ARM64.iso",
            virtioISOPath: "/Users/test/virtio-win.iso",
            enableAudio: false,
            enableTPM: false
        )
        let paths = QEMURunPaths(
            diskURL: URL(fileURLWithPath: "/tmp/vm/disk.qcow2"),
            efiCodePath: "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
            efiVarsURL: URL(fileURLWithPath: "/tmp/vm/efivars.fd"),
            tpmSocketURL: URL(fileURLWithPath: "/tmp/vm/swtpm.sock"),
            qmpSocketURL: URL(fileURLWithPath: "/tmp/vm/qmp.sock"),
            provisioningImageURL: URL(fileURLWithPath: "/tmp/vm/provisioning.img")
        )

        let args = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            allowHVFTPM: true
        )

        let argsDefaultHVF = QEMUArgumentBuilder.buildArguments(config: config, paths: paths)
        #expect(!argsDefaultHVF.contains("-tpmdev"))

        #expect(containsPair(args, "-drive", "if=none,id=cd0,media=cdrom,readonly=on,file=/Users/test/Win11_ARM64.iso"))
        #expect(containsPair(args, "-device", "usb-storage,drive=cd0,bootindex=2"))
        #expect(containsPair(args, "-drive", "if=none,id=cd1,media=cdrom,readonly=on,file=/Users/test/virtio-win.iso"))
        #expect(containsPair(args, "-device", "usb-storage,drive=cd1"))

        #expect(containsPair(args, "-drive", "if=none,id=prov0,media=cdrom,readonly=on,file=/tmp/vm/provisioning.img"))
        #expect(containsPair(args, "-device", "usb-storage,drive=prov0"))

        #expect(!args.contains("-tpmdev"))
        #expect(!args.contains("-audiodev"))
    }

    @Test("QEMUArgumentBuilder configures SPICE display and shared folders")
    func buildArgumentsSPICEDisplayAndSharedFolders() {
        let config = VMConfig(
            name: "Win11 SPICE",
            sharedFolders: [
                SharedFolder(name: "Reports & Data", hostPath: "/Users/test/Reports", readOnly: false),
                SharedFolder(name: "ReadOnlyArchive", hostPath: "/Users/test/Archive", readOnly: true),
            ],
            displayMode: .spice,
            enableAudio: true,
            enableTPM: true
        )
        let paths = makeDefaultPaths()

        let args = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            smbServerPath: "/opt/homebrew/sbin/samba-dot-org-smbd"
        )

        #expect(!args.contains("cocoa,show-cursor=on,zoom-to-fit=on"))
        #expect(containsPair(args, "-device", "virtio-gpu-pci,edid=on,xres=1440,yres=900"))
        #expect(containsPair(args, "-spice", "port=5930,addr=127.0.0.1,disable-ticketing=on"))
        #expect(containsPair(args, "-device", "virtio-serial-pci"))
        #expect(containsPair(args, "-chardev", "spicevmc,id=vdagent,name=vdagent"))
        #expect(containsPair(args, "-device", "virtserialport,chardev=vdagent,name=com.redhat.spice.0"))

        #expect(containsPair(args, "-netdev", "user,id=net0,smb=/Users/test/Reports"))
        #expect(containsPair(args, "-device", "virtio-net-pci,netdev=net0"))
        #expect(containsPair(args, "-netdev", "user,id=net1"))
        #expect(containsPair(args, "-device", "usb-net,netdev=net1"))

        let argsWithoutSMB = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            smbServerPath: nil
        )
        #expect(containsPair(argsWithoutSMB, "-netdev", "user,id=net0"))

        #expect(containsPair(args, "-virtfs", "local,path=/Users/test/Reports,mount_tag=Reports___Data,security_model=mapped-xattr"))
        #expect(containsPair(args, "-virtfs", "local,path=/Users/test/Archive,mount_tag=ReadOnlyArchive,security_model=mapped-xattr,readonly=on"))
    }

    @Test("DiskManager parses standard qemu-img snapshot output")
    func parseSnapshotListStandardOutput() {
        let sampleOutput = """
        Snapshot list:
        ID        TAG               VM SIZE                DATE     VM CLOCK     ICOUNT
        1         clean-install         0 B 2026-04-12 10:15:23 00:00:00.000          0
        2         after-setup      12.4 MiB 2026-04-12 11:30:05 00:12:45.123          0
        3         release candidate 1.25 GiB 2026-04-13 09:00:00 01:02:03.456          0
        """

        let snapshots = DiskManager.parseSnapshotList(sampleOutput)
        #expect(snapshots.count == 3)

        #expect(snapshots[0].name == "clean-install")
        #expect(snapshots[0].sizeDescription == "0 B")
        #expect(snapshots[0].dateDescription == "2026-04-12 10:15:23")

        #expect(snapshots[1].name == "after-setup")
        #expect(snapshots[1].sizeDescription == "12.4 MiB")
        #expect(snapshots[1].dateDescription == "2026-04-12 11:30:05")

        #expect(snapshots[2].name == "release candidate")
        #expect(snapshots[2].sizeDescription == "1.25 GiB")
        #expect(snapshots[2].dateDescription == "2026-04-13 09:00:00")
    }

    @Test("DiskManager handles empty snapshot output")
    func parseSnapshotListEmptyOrHeaderOnly() {
        #expect(DiskManager.parseSnapshotList("").isEmpty)
        #expect(DiskManager.parseSnapshotList("Snapshot list:\nID TAG VM SIZE DATE VM CLOCK\n").isEmpty)
    }

    @Test("prepareEFIVars creates 64MB zero-filled NVRAM file when no template exists")
    func prepareEFIVarsCreatesZeroFilled64MBFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HypervisorBridgeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let varsURL = tempDir.appendingPathComponent("efivars.fd")
        let manager = DiskManager(qemuImgPath: "/usr/bin/true")

        try manager.prepareEFIVars(at: varsURL, templatePath: nil)

        let attrs = try FileManager.default.attributesOfItem(atPath: varsURL.path)
        let fileSize = attrs[.size] as? UInt64
        #expect(fileSize == DiskManager.defaultEFIVarsSizeBytes)
    }

    @Test("prepareEFIVars copies template file when present")
    func prepareEFIVarsCopiesTemplateWhenPresent() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HypervisorBridgeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let templateURL = tempDir.appendingPathComponent("template.fd")
        let payload = Data([0xDE, 0xAD, 0xBE, 0xEF])
        try payload.write(to: templateURL)

        let varsURL = tempDir.appendingPathComponent("efivars.fd")
        let manager = DiskManager(qemuImgPath: "/usr/bin/true")

        try manager.prepareEFIVars(at: varsURL, templatePath: templateURL.path)

        let copied = try Data(contentsOf: varsURL)
        #expect(copied == payload)
    }

    @Test("QMPClient builds valid send-key JSON for shift+f10 and ctrl+alt+delete")
    func buildSendKeyCommandFormatsValidJSON() throws {
        let shiftF10 = QMPClient.buildSendKeyCommand(keys: ["shift", "f10"], holdTimeMs: 100)
        #expect(shiftF10 == "{\"execute\":\"send-key\",\"arguments\":{\"keys\":[{\"type\":\"qcode\",\"data\":\"shift\"},{\"type\":\"qcode\",\"data\":\"f10\"}],\"hold-time\":100}}")

        let ctrlAltDel = QMPClient.buildSendKeyCommand(keys: ["ctrl", "alt", "delete"], holdTimeMs: 150)
        let data = try #require(ctrlAltDel.data(using: .utf8))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["execute"] as? String == "send-key")

        let args = try #require(json["arguments"] as? [String: Any])
        #expect(args["hold-time"] as? Int == 150)

        let keys = try #require(args["keys"] as? [[String: String]])
        #expect(keys.count == 3)
        #expect(keys[0] == ["type": "qcode", "data": "ctrl"])
        #expect(keys[1] == ["type": "qcode", "data": "alt"])
        #expect(keys[2] == ["type": "qcode", "data": "delete"])

        // ABNT2 punctuation mapping (for URLs like http://10.0.2.2:9843)
        #expect(QMPClient.qcodes(for: ":", layout: .abnt2) == ["shift", "slash"])
        #expect(QMPClient.qcodes(for: "/", layout: .abnt2) == ["kp_divide"])
        #expect(QMPClient.qcodes(for: ";", layout: .abnt2) == ["slash"])
        #expect(QMPClient.qcodes(for: "\\", layout: .abnt2) == ["less"])
        #expect(QMPClient.qcodes(for: "ç", layout: .abnt2) == ["semicolon"])
    }

    @Test("DiskManager parses qemu-img info JSON output")
    func parseDiskInfoJSONValidAndInvalid() throws {
        let jsonOutput = """
        {
            "virtual-size": 68719476736,
            "filename": "/tmp/vm/disk.qcow2",
            "format": "qcow2",
            "actual-size": 12884901888,
            "dirty-flag": false
        }
        """

        let usage = try DiskManager.parseDiskInfoJSON(jsonOutput)
        #expect(usage.actualBytes == 12_884_901_888)
        #expect(usage.virtualBytes == 68_719_476_736)

        #expect(throws: DiskManagerError.self) {
            _ = try DiskManager.parseDiskInfoJSON("not valid json")
        }
        #expect(throws: DiskManagerError.self) {
            _ = try DiskManager.parseDiskInfoJSON("{\"format\":\"qcow2\"}")
        }
    }

    @Test("QEMUArgumentBuilder honors bootFromISOFirst and omits usb-net for Linux guests")
    func buildArgumentsBootFromISOFirstAndLinuxGuest() {
        let config = VMConfig(
            name: "Ubuntu ARM64",
            guestOS: .ubuntu,
            cpuCores: 4,
            memoryGB: 4,
            diskSizeGB: 32,
            windowsISOPath: "/Users/test/ubuntu-24.04-arm64.iso",
            bootFromISOFirst: true
        )
        let paths = makeDefaultPaths()

        let args = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            smbServerPath: nil
        )

        #expect(containsPair(args, "-device", "usb-storage,drive=cd0,bootindex=1"))
        #expect(containsPair(args, "-device", "nvme,drive=hd0,serial=wfm0,bootindex=2"))
        #expect(containsPair(args, "-device", "virtio-net-pci,netdev=net0"))
        #expect(!args.contains("usb-net,netdev=net1"))
        #expect(!containsPair(args, "-netdev", "user,id=net1"))

        var dualGPUConfig = VMConfig(name: "DualGPU", displayResolution: .fhd1920x1080, gpuDevice: .ramfbAndVirtioGPU)
        let dualGPUArgs = QEMUArgumentBuilder.buildArguments(config: dualGPUConfig, paths: paths, smbServerPath: nil)
        #expect(containsPair(dualGPUArgs, "-device", "ramfb"))
        #expect(containsPair(dualGPUArgs, "-device", "virtio-gpu-pci,edid=on,xres=1920,yres=1080"))

        dualGPUConfig.gpuDevice = .virtioGPU
        let virtioOnlyArgs = QEMUArgumentBuilder.buildArguments(config: dualGPUConfig, paths: paths, smbServerPath: nil)
        #expect(!virtioOnlyArgs.contains("ramfb"))
        #expect(containsPair(virtioOnlyArgs, "-device", "virtio-gpu-pci,edid=on,xres=1920,yres=1080"))
        #expect(containsPair(virtioOnlyArgs, "-display", "cocoa,show-cursor=on"))
    }

    @Test("WebDAVServer.buildPropfindXML lists files and subfolders and prevents traversal")
    func webDAVBuildPropfindXML() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebDAVTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("Docs Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let fileURL = tempDir.appendingPathComponent("hello world.txt")
        let content = Data("Hello WebDAV!".utf8)
        try content.write(to: fileURL)

        let depth1XML = try WebDAVServer.buildPropfindXML(for: tempDir, requestPath: "/", depth: 1)
        #expect(depth1XML.contains("<D:multistatus xmlns:D=\"DAV:\">"))
        #expect(depth1XML.contains("<D:href>/</D:href>"))
        #expect(depth1XML.contains("<D:href>/Docs%20Folder/</D:href>"))
        #expect(depth1XML.contains("<D:resourcetype><D:collection/></D:resourcetype>"))
        #expect(depth1XML.contains("<D:href>/hello%20world.txt</D:href>"))
        #expect(depth1XML.contains("<D:getcontentlength>\(content.count)</D:getcontentlength>"))
        #expect(depth1XML.contains("<D:getlastmodified>"))

        let depth0XML = try WebDAVServer.buildPropfindXML(for: tempDir, requestPath: "/", depth: 0)
        #expect(depth0XML.contains("<D:href>/</D:href>"))
        #expect(!depth0XML.contains("hello%20world.txt"))
        #expect(!depth0XML.contains("Docs%20Folder"))

        #expect(WebDAVServer.resolveLocalURL(requestPath: "/../etc/passwd", rootDirectory: tempDir) == nil)
        #expect(WebDAVServer.resolveLocalURL(requestPath: "/Docs%20Folder", rootDirectory: tempDir)?.lastPathComponent == "Docs Folder")
    }

    private func containsPair(_ args: [String], _ flag: String, _ value: String) -> Bool {
        guard args.count >= 2 else { return false }
        for index in 0..<(args.count - 1) {
            if args[index] == flag && args[index + 1] == value {
                return true
            }
        }
        return false
    }
}
