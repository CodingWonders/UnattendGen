# Pages: regional configuration, basic system configuration, time zone, disk
# configuration, product key, virtual machines, wireless networking and telemetry.
#
# Pages change the settings they receive. Current values are the defaults, so
# pressing ENTER everywhere keeps what was there before.

function Find-ListItem {
    param ([object[]]$Items, [string]$Id)
    return $Items | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
}

function Set-ThisPCRegion {
    # Settings of this computer that are not in the lists are left as they were
    param ([WizardSettings]$Settings)

    $region = Get-ThisPCRegion
    $language = Find-ListItem -Items $imgLangs -Id $region.Language
    if ($null -eq $language) {
        # es-MX has no image language of its own, but es-ES can be used
        $prefix = ($region.Language -split "-")[0]
        $language = $imgLangs | Where-Object { ($_.Id -split "-")[0] -eq $prefix } | Select-Object -First 1
    }
    if ($null -ne $language) { $Settings.Language = $language }
    $locale = Find-ListItem -Items $usrLocales -Id $region.Locale
    if ($null -ne $locale) { $Settings.Locale = $locale }
    $keyboard = Find-ListItem -Items $keybIds -Id $region.Keyboard
    if ($null -ne $keyboard) { $Settings.Keyboard = $keyboard }
    $location = Find-ListItem -Items $geoIds -Id $region.Location
    if ($null -ne $location) { $Settings.Location = $location }
}

function Show-RegionalPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure your language, keyboard layout, and other regional settings"

    Write-Host "Would you like to configure these settings now, or during operating system setup?`n"
    Write-Host "    - Y -- configure these settings now"
    Write-Host "    - N -- configure these settings during operating system configuration`n"
    $Settings.RegionalInteractive = -not (Read-YesNo -Prompt "Configure regional settings?" -Default (-not $Settings.RegionalInteractive))
    if ($Settings.RegionalInteractive) {
        Write-Note "The time zone will also be determined during setup."
        return
    }

    if ((Test-WindowsPlatform) -and (Read-YesNo -Prompt "Start with the settings of this computer?" -Default $false)) {
        Set-ThisPCRegion -Settings $Settings
    }

    $Settings.Language = Select-ListItem -Title "System language" -Items $imgLangs -Default $Settings.Language
    $locale = Select-ListItem -Title "System locale" -Items $usrLocales -Default $Settings.Locale
    if ($locale.Id -ne $Settings.Locale.Id) {
        # Not all locales specify a keyboard layout and a home location
        $keyboard = Find-ListItem -Items $keybIds -Id $locale.KeyboardLayout
        if ($null -ne $keyboard) { $Settings.Keyboard = $keyboard }
        $location = Find-ListItem -Items $geoIds -Id $locale.GeoLocation
        if ($null -ne $location) { $Settings.Location = $location }
    }
    $Settings.Locale = $locale
    $Settings.Keyboard = Select-ListItem -Title "Keyboard layout or input method" -Items $keybIds -Default $Settings.Keyboard

    Write-Host ""
    Write-Note "Choose a country of the European Economic Area, such as Ireland, to get the options that the Digital Markets Act requires."
    $Settings.Location = Select-ListItem -Title "Home location" -Items $geoIds -Default $Settings.Location
}

function Show-SystemPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure basic system settings"

    Write-Host "Processor architectures: x86, amd64 and arm64. Separate them with commas."
    $answer = Read-Text -Prompt "Architectures" -Default ($Settings.Architectures -join ",") -Validator {
        param ($text)
        foreach ($name in ($text -split ",")) {
            if (@("x86", "i386", "amd64", "x64", "arm64", "aarch64") -notcontains $name.Trim()) {
                return "'$($name.Trim())' is not one of the architectures."
            }
        }
    }
    $Settings.Architectures = @($answer -split "," | ForEach-Object {
        switch ($_.Trim().ToLowerInvariant()) {
            "i386" { "x86" }
            "x64" { "amd64" }
            "aarch64" { "arm64" }
            default { $_ }
        }
    } | Select-Object -Unique)

    if ($Settings.TargetsOnlyX86()) {
        Write-Note "Windows 11 settings are skipped because there is no 32-bit version of Windows 11."
        $Settings.BypassRequirements = $false
        $Settings.BypassNetwork = $false
    } else {
        Write-Host "`nWindows 11 settings"
        $Settings.BypassRequirements = Read-YesNo -Prompt "Bypass the system requirements?" -Default $Settings.BypassRequirements
        $Settings.BypassNetwork = Read-YesNo -Prompt "Bypass the mandatory network connection?" -Default $Settings.BypassNetwork
    }

    Write-Host "`nComputer name"
    $Settings.ComputerNameMode = Read-Choice -Default $Settings.ComputerNameMode -Options ([ordered]@{
        "Random" = "Let Windows choose a random name"
        "Fixed" = "Type a name"
        "Script" = "Use a PowerShell script that returns the name (for files used on many computers)"
    })
    switch ($Settings.ComputerNameMode) {
        "Fixed" {
            $default = $Settings.ComputerName
            if ($default -eq "" -and (Test-WindowsPlatform)) {
                Write-Note "Press ENTER to use the name of this computer."
                $default = [Environment]::MachineName
            }
            $Settings.ComputerName = Read-Text -Prompt "Computer name" -Default $default -Validator { param ($text) Get-ComputerNameProblem -Name $text }
        }
        "Script" {
            Write-Host "`n  Current script:"
            Write-Note $Settings.ComputerNameScript
            if (-not (Read-YesNo -Prompt "Use this script?" -Default $true)) {
                $path = Read-ExistingFile -Prompt "Script file" -Filter "PowerShell scripts|*.ps1"
                if ($null -ne $path) {
                    $contents = [IO.File]::ReadAllText($path).Trim()
                    if ($contents -eq "") {
                        Write-Problem "The file is empty. The current script is kept."
                    } else {
                        $Settings.ComputerNameScript = $contents
                    }
                }
            }
        }
    }

    Write-Host ""
    $Settings.UseConfigSet = Read-YesNo -Prompt "Will you use a configuration set or distribution share?" -Default $Settings.UseConfigSet
}

function Show-TimeZonePage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure the time zone"

    $mode = "Explicit"
    if ($Settings.TimeZoneImplicit) { $mode = "Implicit" }
    $mode = Read-Choice -Default $mode -Options ([ordered]@{
        "Implicit" = "Determine the time zone from the regional settings"
        "Explicit" = "Choose a time zone"
    })
    $Settings.TimeZoneImplicit = ($mode -eq "Implicit")
    if ($Settings.TimeZoneImplicit) { return }

    if ((Test-WindowsPlatform) -and (Read-YesNo -Prompt "Start with the time zone of this computer?" -Default $false)) {
        $current = Find-ListItem -Items $offsets -Id ([TimeZoneInfo]::Local.Id)
        if ($null -ne $current) { $Settings.TimeZone = $current }
    }
    $Settings.TimeZone = Select-ListItem -Title "Time zone" -Items $offsets -Default $Settings.TimeZone
    try {
        $utc = [DateTime]::UtcNow
        $local = [TimeZoneInfo]::ConvertTimeFromUtc($utc, [TimeZoneInfo]::FindSystemTimeZoneById($Settings.TimeZone.Id))
        Write-Note "It is now $($local.ToString('g')) in this time zone ($($utc.ToString('g')) UTC)."
    } catch {
        # Systems without ICU do not know the time zones of Windows. The file does not need this.
        Write-Verbose "No local time for $($Settings.TimeZone.Id)"
    }
}

function Show-DiskPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure the disk" -sectionDescription "Disks can be configured during setup, or the answer file can prepare disk 0."

    $mode = "Automatic"
    if ($Settings.DiskInteractive) { $mode = "Interactive" }
    $mode = Read-Choice -Default $mode -Options ([ordered]@{
        "Interactive" = "Configure disks during setup"
        "Automatic" = "Configure disk 0 automatically. THIS ERASES THE DISK"
    })
    $Settings.DiskInteractive = ($mode -eq "Interactive")
    if ($Settings.DiskInteractive) { return }

    Write-Host ""
    Write-Problem "UnattendGen does not use these settings in this mode: product key and edition,"
    Write-Problem "bypass of the system requirements, and configuration set. You will choose the edition during setup."

    Write-Host "`nPartition table"
    $Settings.PartitionStyle = Read-Choice -Default $Settings.PartitionStyle -Options ([ordered]@{
        "GPT" = "GPT, for UEFI systems"
        "MBR" = "MBR, for BIOS systems or UEFI systems with CSM"
    })
    $sizesChanged = $false
    if ($Settings.PartitionStyle -eq "GPT") {
        $Settings.EspSize = Read-Number -Prompt "Size of the EFI System Partition, in MB" -Default $Settings.EspSize -Minimum 100 -Maximum 10240
        $sizesChanged = $Settings.EspSize -ne 300
    }
    $Settings.InstallRecovery = Read-YesNo -Prompt "Install a Recovery Environment, in its own partition?" -Default $Settings.InstallRecovery
    if ($Settings.InstallRecovery) {
        $Settings.RecoverySize = Read-Number -Prompt "Size of the recovery partition, in MB" -Default $Settings.RecoverySize -Minimum 300 -Maximum 10240
        $sizesChanged = $sizesChanged -or ($Settings.RecoverySize -ne 1000)
    }
    if ($sizesChanged) {
        Write-Problem "UnattendGen can ignore custom sizes. Check them in the answer file (300 MB and 1000 MB are the defaults)."
        [void](Read-Line -Prompt "Press ENTER to continue")
    }
}

function Show-ProductKeyPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure the product key" -sectionDescription "Generic keys choose the edition to install. They do not activate Windows."

    $Settings.KeyMode = Read-Choice -Default $Settings.KeyMode -Options ([ordered]@{
        "Generic" = "Use the generic key of an edition"
        "Firmware" = "Use the product key in the firmware of the computer"
        "Custom" = "Type a product key"
    })
    switch ($Settings.KeyMode) {
        "Generic" {
            if (Test-WindowsPlatform) {
                $current = Get-ThisPCEditionName
                if ($current -and $current -ne $Settings.Edition.DisplayName -and
                    (Read-YesNo -Prompt "This computer has the $current edition. Use it?" -Default $false)) {
                    $Settings.Edition = $editions | Where-Object { $_.DisplayName -eq $current }
                    return
                }
            }
            $options = [ordered]@{}
            foreach ($edition in $editions) { $options[$edition.Id] = "$($edition.DisplayName) ($($edition.Key))" }
            $id = Read-Choice -Prompt "Edition" -Default $Settings.Edition.Id -Options $options
            $Settings.Edition = Find-ListItem -Items $editions -Id $id
        }
        "Custom" {
            $Settings.CustomKey = (Read-Text -Prompt "Product key" -Default $Settings.CustomKey -Validator { param ($text) Get-ProductKeyProblem -Key $text }).ToUpperInvariant()
        }
    }
}

function Show-VirtualMachinePage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure virtual machine support" -sectionDescription "The answer file can install the guest tools of your virtualization software."

    $current = $Settings.VirtualMachine
    if ($current -eq "") { $current = "none" }
    $choice = Read-Choice -Default $current -Options ([ordered]@{
        "none" = "Do not install guest tools"
        "vbox_gas" = "VirtualBox Guest Additions"
        "vmware" = "VMware Tools"
        "virtio" = "VirtIO Guest Tools (QEMU, Proxmox VE...)"
        "parallels" = "Parallels Tools"
    })
    $Settings.VirtualMachine = $choice
    if ($choice -eq "none") { $Settings.VirtualMachine = "" }
}

function Show-WirelessPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure wireless networking"

    $Settings.WirelessMode = Read-Choice -Default $Settings.WirelessMode -Options ([ordered]@{
        "Interactive" = "Configure the network during setup"
        "Skip" = "Skip the configuration, for example if you use Ethernet"
        "Custom" = "Connect to a wireless network"
    })
    if ($Settings.WirelessMode -ne "Custom") { return }

    Write-Host ""
    $Settings.WirelessName = Read-Text -Prompt "Network name (SSID)" -Default $Settings.WirelessName -Validator {
        param ($text)
        if ($text -eq "") { "Type the name of the network." }
    }
    $Settings.WirelessNonBroadcast = Read-YesNo -Prompt "Connect even if the network does not broadcast its name?" -Default $Settings.WirelessNonBroadcast

    if (Test-WindowsPlatform) {
        $network = Get-ThisPCNetwork
        if ($null -ne $network -and $network.Gateway -and
            (Read-YesNo -Prompt "Open the page of your router ($($network.Gateway)) to check the security type?" -Default $false)) {
            try { Start-Process -FilePath "http://$($network.Gateway)" } catch { Write-Problem "The page could not be opened." }
        }
    }

    $Settings.WirelessAuthentication = Read-Choice -Prompt "Security type" -Default $Settings.WirelessAuthentication -Options ([ordered]@{
        "Open" = "Open (not secure)"
        "WPA2" = "WPA2-PSK"
        "WPA3" = "WPA3-SAE (check that your devices support it)"
    })
    if ($Settings.WirelessAuthentication -eq "Open") {
        $Settings.WirelessPassword = ""
        return
    }
    $hasPassword = -not (Get-WirelessPasswordProblem -Password $Settings.WirelessPassword -Authentication $Settings.WirelessAuthentication)
    if ($hasPassword -and (Read-YesNo -Prompt "Keep the current password?" -Default $true)) { return }
    while ($true) {
        $password = Read-Secret -Prompt "Password of the network"
        $problem = Get-WirelessPasswordProblem -Password $password -Authentication $Settings.WirelessAuthentication
        if (-not $problem) { break }
        Write-Problem $problem
    }
    $Settings.WirelessPassword = $password
}

function Show-TelemetryPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure system telemetry"

    $Settings.Telemetry = Read-Choice -Default $Settings.Telemetry -Options ([ordered]@{
        "Interactive" = "Choose during setup"
        "No" = "Disable telemetry, as far as Windows allows"
        "Yes" = "Enable telemetry"
    })
}
