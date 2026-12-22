import Foundation
import VMCore

public struct QEMURunPaths: Sendable, Equatable {
    public let diskURL: URL
    public let efiCodePath: String
    public let efiVarsURL: URL
    public let tpmSocketURL: URL
    public let qmpSocketURL: URL
    public let provisioningImageURL: URL?

    public init(
        diskURL: URL,
        efiCodePath: String,
        efiVarsURL: URL,
        tpmSocketURL: URL,
        qmpSocketURL: URL,
        provisioningImageURL: URL? = nil
    ) {
        self.diskURL = diskURL
        self.efiCodePath = efiCodePath
        self.efiVarsURL = efiVarsURL
        self.tpmSocketURL = tpmSocketURL
        self.qmpSocketURL = qmpSocketURL
        self.provisioningImageURL = provisioningImageURL
    }
}

public struct QEMUArgumentBuilder: Sendable {
    public init() {}

    public static func detectSMBServerPath() -> String? {
        let candidates = [
            "/opt/homebrew/sbin/samba-dot-org-smbd",
            "/usr/local/sbin/samba-dot-org-smbd",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func buildArguments(
        config: VMConfig,
        paths: QEMURunPaths,
        smbServerPath: String? = QEMUArgumentBuilder.detectSMBServerPath(),
        allowHVFTPM: Bool = false,
        spicePort: UInt16 = 5930
    ) -> [String] {
        var args: [String] = []

        // Identity & Machine (Apple Silicon HVF)
        args.append(contentsOf: ["-name", sanitizeWindowTitle(config.name)])
        args.append(contentsOf: ["-M", "virt,highmem=on"])
        args.append(contentsOf: ["-accel", "hvf"])
        args.append(contentsOf: ["-cpu", "host"])
        args.append(contentsOf: ["-smp", "cpus=\(max(1, config.cpuCores))"])
        args.append(contentsOf: ["-m", "\(max(1, config.memoryGB))G"])

        // UEFI Firmware (Code + NVRAM Vars)
        args.append(contentsOf: [
            "-drive", "if=pflash,format=raw,readonly=on,file=\(paths.efiCodePath)",
            "-drive", "if=pflash,format=raw,file=\(paths.efiVarsURL.path)",
        ])

        // USB 3.0 Controller & Input Devices (declared before USB storage drives)
        args.append(contentsOf: [
            "-device", "qemu-xhci",
            "-device", "usb-kbd",
            "-device", "usb-tablet",
        ])

        let hasBootISO = !(config.windowsISOPath ?? "").isEmpty
        let hdBootIndex = (config.bootFromISOFirst && hasBootISO) ? 2 : 1
        let cdBootIndex = (config.bootFromISOFirst && hasBootISO) ? 1 : 2

        // Primary Disk (NVMe — native inbox driver in Windows 11 ARM64)
        args.append(contentsOf: [
            "-drive", "if=none,id=hd0,file=\(paths.diskURL.path),format=qcow2,cache=writethrough",
            "-device", "nvme,drive=hd0,serial=wfm0,bootindex=\(hdBootIndex)",
        ])

        // Optional Windows/Guest ISO (USB storage — native inbox driver in Windows 11 ARM64 Setup)
        if let windowsISO = config.windowsISOPath, !windowsISO.isEmpty {
            args.append(contentsOf: [
                "-drive", "if=none,id=cd0,media=cdrom,readonly=on,file=\(windowsISO)",
                "-device", "usb-storage,drive=cd0,bootindex=\(cdBootIndex)",
            ])
        }

        // Optional VirtIO Drivers ISO (USB storage)
        if let virtioISO = config.virtioISOPath, !virtioISO.isEmpty {
            args.append(contentsOf: [
                "-drive", "if=none,id=cd1,media=cdrom,readonly=on,file=\(virtioISO)",
                "-device", "usb-storage,drive=cd1",
            ])
        }

        // Optional Provisioning Image (USB CD-ROM so Windows Setup auto-reads autounattend.xml)
        let provisioningPath = paths.provisioningImageURL?.path ?? config.provisioningImagePath
        if let provisioningPath, !provisioningPath.isEmpty {
            args.append(contentsOf: [
                "-drive", "if=none,id=prov0,media=cdrom,readonly=on,file=\(provisioningPath)",
                "-device", "usb-storage,drive=prov0",
            ])
        }

        // Optional TPM 2.0 (swtpm) — skipped on Apple Silicon HVF by default because
        // QEMU's tpm-tis-device maps a 20 KB MMIO region that fails HVF's 16 KB alignment check (HV_BAD_ARGUMENT).
        if config.enableTPM && allowHVFTPM {
            args.append(contentsOf: [
                "-chardev", "socket,id=chrtpm,path=\(paths.tpmSocketURL.path)",
                "-tpmdev", "emulator,id=tpm0,chardev=chrtpm",
                "-device", "tpm-tis-device,tpmdev=tpm0",
            ])
        }

        // Network NAT (VirtIO) + optional SMB share for first shared folder when Samba (smbd) is installed
        let validSharedFolders = config.sharedFolders.filter { !$0.hostPath.isEmpty }
        if let firstFolder = validSharedFolders.first, smbServerPath != nil {
            args.append(contentsOf: [
                "-netdev", "user,id=net0,smb=\(firstFolder.hostPath)",
            ])
        } else {
            args.append(contentsOf: [
                "-netdev", "user,id=net0",
            ])
        }
        args.append(contentsOf: [
            "-device", "virtio-net-pci,netdev=net0",
        ])
        if config.guestOS.isWindows {
            args.append(contentsOf: [
                "-netdev", "user,id=net1",
                "-device", "usb-net,netdev=net1",
            ])
        }

        // Shared Folders (VirtFS 9p)
        for (index, folder) in validSharedFolders.enumerated() {
            let tag = sanitizeMountTag(folder.name, fallbackIndex: index)
            let readOnlySuffix = folder.readOnly ? ",readonly=on" : ""
            args.append(contentsOf: [
                "-virtfs",
                "local,path=\(folder.hostPath),mount_tag=\(tag),security_model=mapped-xattr\(readOnlySuffix)",
            ])
        }

        // Display & GPU
        let res = config.displayResolution
        switch config.displayMode {
        case .cocoa:
            switch config.gpuDevice {
            case .ramfb:
                args.append(contentsOf: [
                    "-device", "ramfb",
                    "-display", "cocoa,show-cursor=on,zoom-to-fit=on",
                ])
            case .ramfbAndVirtioGPU:
                args.append(contentsOf: [
                    "-device", "ramfb",
                    "-device", "virtio-gpu-pci,edid=on,xres=\(res.width),yres=\(res.height)",
                    "-display", "cocoa,show-cursor=on",
                ])
            case .virtioGPU:
                // Omit zoom-to-fit=on so Cocoa does not send arbitrary shrunk window dimensions (e.g. 1003x564)
                // into virtio-gpu's EDID, preserving the exact xres x yres (e.g. 1440x900) on every boot.
                args.append(contentsOf: [
                    "-device", "virtio-gpu-pci,edid=on,xres=\(res.width),yres=\(res.height)",
                    "-display", "cocoa,show-cursor=on",
                ])
            }
        case .spice:
            args.append(contentsOf: [
                "-device", "virtio-gpu-pci,edid=on,xres=\(res.width),yres=\(res.height)",
                "-spice", "port=\(spicePort),addr=127.0.0.1,disable-ticketing=on",
                "-device", "virtio-serial-pci",
                "-chardev", "spicevmc,id=vdagent,name=vdagent",
                "-device", "virtserialport,chardev=vdagent,name=com.redhat.spice.0",
            ])
        }

        // Optional Audio (CoreAudio)
        if config.enableAudio {
            args.append(contentsOf: [
                "-audiodev", "coreaudio,id=audio0",
                "-device", "intel-hda",
                "-device", "hda-duplex,audiodev=audio0",
            ])
        }

        // QMP Control Socket
        args.append(contentsOf: [
            "-qmp", "unix:\(paths.qmpSocketURL.path),server=on,wait=off",
        ])

        return args
    }

    public static func sanitizeMountTag(_ name: String, fallbackIndex: Int = 0) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let sanitized = name.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        return sanitized.isEmpty ? "share\(fallbackIndex)" : sanitized
    }

    public static func sanitizeWindowTitle(_ name: String) -> String {
        let normalizedDashes = name
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
        let folded = normalizedDashes.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let asciiOnly = folded.unicodeScalars
            .filter { $0.isASCII && $0.value >= 32 && $0.value < 127 }
            .map { Character($0) }
        let trimmed = String(asciiOnly).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "WinMac VM" : trimmed
    }
}
