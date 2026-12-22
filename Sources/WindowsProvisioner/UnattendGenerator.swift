import Foundation

public struct UnattendOptions: Sendable, Equatable {
    public var computerName: String
    public var username: String
    public var locale: String
    public var keyboardLayout: String
    public var runPostInstallScript: Bool
    public var mountSharedFolder: Bool
    public var webDAVPort: Int

    public init(
        computerName: String = "WIN11-MAC",
        username: String = "Usuario",
        locale: String = "pt-BR",
        keyboardLayout: String = "0416:00000416",
        runPostInstallScript: Bool = true,
        mountSharedFolder: Bool = true,
        webDAVPort: Int = 9843
    ) {
        self.computerName = computerName
        self.username = username
        self.locale = locale
        self.keyboardLayout = keyboardLayout
        self.runPostInstallScript = runPostInstallScript
        self.mountSharedFolder = mountSharedFolder
        self.webDAVPort = webDAVPort
    }
}

public struct UnattendGenerator: Sendable {
    public init() {}

    public static func generateXML(options: UnattendOptions) -> String {
        let computerName = escapeXML(options.computerName)
        let username = escapeXML(options.username)
        let locale = escapeXML(options.locale)
        let keyboardLayout = escapeXML(options.keyboardLayout)

        let firstLogonSection: String
        if options.runPostInstallScript {
            let psCommand = escapeXML(
                #"powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-PSDrive -PSProvider FileSystem | ForEach-Object { $p = Join-Path $_.Root 'setup-windows.ps1'; if (Test-Path $p) { & $p } }""#
            )
            firstLogonSection = """
                        <FirstLogonCommands>
                            <SynchronousCommand wcm:action="add">
                                <Order>1</Order>
                                <Description>Configurar ambiente WindowsForMac</Description>
                                <CommandLine>\(psCommand)</CommandLine>
                                <RequiresUserInput>false</RequiresUserInput>
                            </SynchronousCommand>
                        </FirstLogonCommands>
            """
        } else {
            firstLogonSection = ""
        }

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
            <settings pass="windowsPE">
                <component name="Microsoft-Windows-International-Core-WinPE" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <SetupUILanguage>
                        <UILanguage>\(locale)</UILanguage>
                    </SetupUILanguage>
                    <InputLocale>\(keyboardLayout)</InputLocale>
                    <SystemLocale>\(locale)</SystemLocale>
                    <UILanguage>\(locale)</UILanguage>
                    <UserLocale>\(locale)</UserLocale>
                </component>
                <component name="Microsoft-Windows-Setup" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <RunSynchronous>
                        <RunSynchronousCommand wcm:action="add">
                            <Order>1</Order>
                            <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassTPMCheck /t REG_DWORD /d 1 /f</Path>
                            <Description>Bypass TPM Check</Description>
                        </RunSynchronousCommand>
                        <RunSynchronousCommand wcm:action="add">
                            <Order>2</Order>
                            <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassSecureBootCheck /t REG_DWORD /d 1 /f</Path>
                            <Description>Bypass Secure Boot Check</Description>
                        </RunSynchronousCommand>
                        <RunSynchronousCommand wcm:action="add">
                            <Order>3</Order>
                            <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassRAMCheck /t REG_DWORD /d 1 /f</Path>
                            <Description>Bypass RAM Check</Description>
                        </RunSynchronousCommand>
                    </RunSynchronous>
                    <UserData>
                        <AcceptEula>true</AcceptEula>
                        <ProductKey>
                            <WillShowUI>OnError</WillShowUI>
                        </ProductKey>
                    </UserData>
                </component>
            </settings>
            <settings pass="specialize">
                <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <ComputerName>\(computerName)</ComputerName>
                </component>
                <component name="Microsoft-Windows-Deployment" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <RunSynchronous>
                        <RunSynchronousCommand wcm:action="add">
                            <Order>1</Order>
                            <Path>reg add HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\OOBE /v BypassNRO /t REG_DWORD /d 1 /f</Path>
                            <Description>Allow offline local account without Microsoft Account (BypassNRO)</Description>
                        </RunSynchronousCommand>
                    </RunSynchronous>
                </component>
            </settings>
            <settings pass="oobeSystem">
                <component name="Microsoft-Windows-International-Core" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <InputLocale>\(keyboardLayout)</InputLocale>
                    <SystemLocale>\(locale)</SystemLocale>
                    <UILanguage>\(locale)</UILanguage>
                    <UserLocale>\(locale)</UserLocale>
                </component>
                <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                    <OOBE>
                        <HideEULAPage>true</HideEULAPage>
                        <HideLocalAccountScreen>true</HideLocalAccountScreen>
                        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
                        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
                        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
                        <ProtectYourPC>3</ProtectYourPC>
                    </OOBE>
                    <UserAccounts>
                        <LocalAccounts>
                            <LocalAccount wcm:action="add">
                                <Name>\(username)</Name>
                                <DisplayName>\(username)</DisplayName>
                                <Group>Administrators</Group>
                                <Password>
                                    <Value></Value>
                                    <PlainText>true</PlainText>
                                </Password>
                            </LocalAccount>
                        </LocalAccounts>
                    </UserAccounts>
                    <AutoLogon>
                        <Enabled>true</Enabled>
                        <Username>\(username)</Username>
                        <LogonCount>1</LogonCount>
                        <Password>
                            <Value></Value>
                            <PlainText>true</PlainText>
                        </Password>
                    </AutoLogon>
        \(firstLogonSection)
                </component>
            </settings>
        </unattend>
        """
    }

    public static func generatePostInstallScript(
        mountSharedFolder: Bool,
        webDAVPort: Int = 9843
    ) -> String {
        var lines: [String] = [
            "# WindowsForMac — Script de Provisionamento Automatico do Windows 11",
            "$ErrorActionPreference = 'Continue'",
            "$LogPath = 'C:\\WindowsForMac-Setup.log'",
            "",
            "function Write-Log {",
            "    param([string]$Message)",
            "    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'",
            "    \"[$timestamp] $Message\" | Out-File -FilePath $LogPath -Append -Encoding utf8",
            "}",
            "",
            "Write-Log '=== Inicio do provisionamento WindowsForMac ==='",
            "",
            "# 1. Instalar automaticamente drivers VirtIO ARM64 (Rede e Video)",
            "Write-Log 'Procurando drivers VirtIO ARM64 (NetKVM e viogpudo) nos discos anexados...'",
            "$virtioDriverDirs = @('NetKVM\\w11\\ARM64', 'viogpudo\\w11\\ARM64')",
            "$driversInstalled = 0",
            "foreach ($drive in (Get-PSDrive -PSProvider FileSystem)) {",
            "    foreach ($relDir in $virtioDriverDirs) {",
            "        $driverPath = Join-Path $drive.Root $relDir",
            "        if (Test-Path $driverPath) {",
            "            $infFiles = Get-ChildItem -Path $driverPath -Filter '*.inf' -ErrorAction SilentlyContinue",
            "            foreach ($inf in $infFiles) {",
            "                Write-Log \"Instalando driver VirtIO: $($inf.FullName)\"",
            "                & pnputil /add-driver $inf.FullName /install *>> $LogPath",
            "                $driversInstalled++",
            "            }",
            "        }",
            "    }",
            "}",
            "if ($driversInstalled -gt 0) {",
            "    Write-Log \"Drivers VirtIO ARM64 processados com sucesso ($driversInstalled arquivo(s) .inf).\"",
            "} else {",
            "    Write-Log 'Nenhum driver VirtIO ARM64 encontrado nos discos anexados.'",
            "}",
        ]

        if mountSharedFolder {
            lines.append(contentsOf: [
                "",
                "# 2. Mapear pasta compartilhada do Mac como unidade Z: (WebDAV primeiro, fallback SMB)",
                "Write-Log 'Mapeando pasta compartilhada do Mac via WebDAV (http://10.0.2.2:\(webDAVPort)) na unidade Z:...'",
                "& net use Z: http://10.0.2.2:\(webDAVPort) /persistent:yes *>> $LogPath",
                "if ($LASTEXITCODE -eq 0) {",
                "    Write-Log 'Unidade Z: mapeada com sucesso via WebDAV.'",
                "} else {",
                "    Write-Log \"WebDAV retornou codigo $LASTEXITCODE. Tentando fallback SMB (\\\\10.0.2.4\\qemu)...\"",
                "    & net use Z: \\\\10.0.2.4\\qemu /persistent:yes *>> $LogPath",
                "    if ($LASTEXITCODE -eq 0) {",
                "        Write-Log 'Unidade Z: mapeada com sucesso via SMB.'",
                "    } else {",
                "        Write-Log \"Nao foi possivel mapear Z: agora (codigo $LASTEXITCODE). Tente novamente apos a rede estabilizar.\"",
                "    }",
                "}",
                "",
                "# 3. Criar atalho na Area de Trabalho para a unidade Z:",
                "try {",
                "    $desktopPath = [Environment]::GetFolderPath('Desktop')",
                "    $shortcutPath = Join-Path $desktopPath 'Arquivos do Mac (Z).lnk'",
                "    $wshShell = New-Object -ComObject WScript.Shell",
                "    $shortcut = $wshShell.CreateShortcut($shortcutPath)",
                "    $shortcut.TargetPath = 'Z:\\'",
                "    $shortcut.Description = 'Pasta compartilhada do macOS'",
                "    $shortcut.Save()",
                "    Write-Log \"Atalho criado em: $shortcutPath\"",
                "} catch {",
                "    Write-Log \"Erro ao criar atalho na Area de Trabalho: $_\"",
                "}",
            ])
        }

        lines.append(contentsOf: [
            "",
            "Write-Log '=== Provisionamento WindowsForMac finalizado ==='",
        ])

        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
