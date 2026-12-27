# Pages: review, generation and finish

function Format-YesNo {
    param ([bool]$Value)
    if ($Value) { return "Yes" }
    return "No"
}

function Show-SettingOverview {
    param ([WizardSettings]$Settings)

    $s = $Settings
    if ($s.RegionalInteractive) {
        Write-Host "Regional settings: configured during setup"
    } else {
        Write-Host "Regional settings:"
        Write-Host "  - System language: $($s.Language.DisplayName)"
        Write-Host "  - System locale: $($s.Locale.DisplayName)"
        Write-Host "  - Keyboard/IME: $($s.Keyboard.DisplayName)"
        Write-Host "  - Home location: $($s.Location.DisplayName)"
    }

    Write-Host "Basic system configuration:"
    Write-Host "  - Processor architectures: $($s.Architectures -join ', ')"
    Write-Host "  - Bypass network connection of Windows 11? $(Format-YesNo $s.BypassNetwork)"
    if ($s.UsesSetupOptions()) {
        Write-Host "  - Bypass system requirements of Windows 11? $(Format-YesNo $s.BypassRequirements)"
        Write-Host "  - Configuration set or distribution share? $(Format-YesNo $s.UseConfigSet)"
    }
    switch ($s.ComputerNameMode) {
        "Random" { Write-Host "  - Computer name: random, chosen by Windows" }
        "Fixed" { Write-Host "  - Computer name: $($s.ComputerName)" }
        "Script" { Write-Host "  - Computer name: determined by a script" }
    }

    if ($s.UsesImplicitTimeZone()) {
        Write-Host "Time zone: based on regional settings"
    } else {
        Write-Host "Time zone: $($s.TimeZone.DisplayName)"
    }

    if ($s.UsesSetupOptions()) {
        Write-Host "Disk configuration: configured during setup"
        switch ($s.KeyMode) {
            "Generic" { Write-Host "Product key: generic key of the $($s.Edition.DisplayName) edition" }
            "Firmware" { Write-Host "Product key: from the firmware" }
            "Custom" { Write-Host "Product key: $($s.CustomKey)" }
        }
    } else {
        Write-Host "Disk configuration: DISK 0 WILL BE ERASED and configured automatically" -ForegroundColor Yellow
        Write-Host "  - Partition table: $($s.PartitionStyle)"
        if ($s.PartitionStyle -eq "GPT") { Write-Host "  - EFI System Partition: $($s.EspSize) MB" }
        if ($s.InstallRecovery) {
            Write-Host "  - Recovery partition: $($s.RecoverySize) MB"
        } else {
            Write-Host "  - Recovery Environment: not installed"
        }
        Write-Host "Product key and edition: chosen during setup"
    }

    switch ($s.AccountMode) {
        "Interactive" { Write-Host "User accounts: created during setup" }
        "Microsoft" { Write-Host "User accounts: a Microsoft account, during setup" }
        "Custom" {
            Write-Host "User accounts:"
            foreach ($account in $s.Accounts) { Write-Host "  - $($account.Name) ($($account.Role))" }
            $logon = @{ "None" = "No"; "FirstAdmin" = "first administrator"; "BuiltInAdmin" = "built-in Administrator account" }
            Write-Host "  - Automatic logon: $($logon[$s.AutoLogonMode])"
            Write-Host "  - Obscure passwords with Base64? $(Format-YesNo $s.ObscurePasswords)"
        }
    }
    if ($s.PasswordExpirationDays -eq 0) {
        Write-Host "Password expiration: never"
    } else {
        Write-Host "Password expiration: after $($s.PasswordExpirationDays) day(s)"
    }
    if ($s.LockoutEnabled) {
        Write-Host "Account Lockout: $($s.LockoutAttempts) failed attempt(s) in $($s.LockoutTimeframe) minute(s) lock an account for $($s.LockoutAutoUnlock) minute(s)"
    } else {
        Write-Host "Account Lockout: disabled"
    }

    $tools = @{ "" = "none"; "vbox_gas" = "VirtualBox Guest Additions"; "vmware" = "VMware Tools"; "virtio" = "VirtIO Guest Tools"; "parallels" = "Parallels Tools" }
    Write-Host "Virtual machine support: $($tools[$s.VirtualMachine])"
    switch ($s.WirelessMode) {
        "Interactive" { Write-Host "Wireless network: configured during setup" }
        "Skip" { Write-Host "Wireless network: skipped" }
        "Custom" { Write-Host "Wireless network: $($s.WirelessName) ($($s.WirelessAuthentication))" }
    }
    $telemetry = @{ "Interactive" = "configured during setup"; "Yes" = "enabled"; "No" = "disabled" }
    Write-Host "System telemetry: $($telemetry[$s.Telemetry])"
    Write-Host "Post-installation scripts: $($s.Scripts.Count)"
    foreach ($script in $s.Scripts) { Write-Host "  - $($script.Name): $($stageNames[$script.Stage])" }
    Write-Host "Additional components: $($s.Components.Count)"
    foreach ($component in $s.Components) { Write-Host "  - $($component.Id) ($($component.Pass))" }
}

function Show-ReviewPage {
    <#
        Returns the number of the page that the user wants to change, or 0 to go on
    #>
    param (
        [WizardSettings]$Settings,
        [object[]]$Pages
    )

    while ($true) {
        Show-SectionMessage -sectionTitle "Review your settings"
        Show-SettingOverview -Settings $Settings

        $problems = @(Get-SettingProblems -Settings $Settings)
        if ($problems.Count -gt 0) {
            Write-Host ""
            foreach ($problem in $problems) { Write-Problem $problem }
        }

        Write-Host "`nTo change something, type the number of its page:`n"
        for ($i = 0; $i -lt $Pages.Count; $i++) {
            if (& $Pages[$i].IsAvailable $Settings) { Write-Host ("  {0,2}. {1}" -f ($i + 1), $Pages[$i].Title) }
        }
        Write-Host ""
        while ($true) {
            $answer = Read-Line -Prompt "Page to change, or ENTER to create the answer file"
            $number = 0
            if ($answer -eq "") {
                if ($problems.Count -eq 0) { return 0 }
                Write-Problem "Fix the problems above first."
            } elseif ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Pages.Count -and
                (& $Pages[$number - 1].IsAvailable $Settings)) {
                return $number
            } else {
                Write-Problem "'$answer' is not one of the pages."
            }
        }
    }
}

function Read-TargetPath {
    param ([string]$Default)

    $prompt = "Save the answer file to"
    if (Test-WindowsPlatform) { $prompt += " (? to browse)" }
    while ($true) {
        $answer = Read-Text -Prompt $prompt -Default $Default
        if ($answer -eq "?" -and (Test-WindowsPlatform)) {
            $answer = Show-SaveWindow -FileName (Split-Path -Path $Default -Leaf)
            if (-not $answer) { continue }
        }
        try { $path = Resolve-UserPath -Path $answer } catch { $path = "" }
        if ($path -eq "" -or -not (Test-Path -LiteralPath (Split-Path -Path $path -Parent) -PathType Container)) {
            Write-Problem "The folder does not exist."
        } elseif (Test-Path -LiteralPath $path -PathType Container) {
            Write-Problem "That is a folder. Add the name of the file."
        } elseif (-not (Test-Path -LiteralPath $path) -or (Read-YesNo -Prompt "The file exists. Overwrite it?" -Default $false)) {
            return $path
        }
    }
}

function Show-GenerationPage {
    <#
        Returns the path of the answer file, or nothing if it could not be created
    #>
    param (
        [WizardSettings]$Settings,
        [string]$Generator,
        [string]$Target
    )

    Show-SectionMessage -sectionTitle "Create the answer file"
    if ($Target -eq "") {
        $Target = Read-TargetPath -Default (Join-Path (Get-Location).ProviderPath "autounattend_$([DateTime]::Now.ToString('yyyy-MM-dd_HH-mm-ss')).xml")
    }

    Write-Host "`nCreating the answer file. This can take a few seconds . . .`n"
    try {
        $result = Invoke-Generator -Settings $Settings -Generator $Generator -Target $Target
    } catch {
        $result = [PSCustomObject]@{ Success = $false; Output = $_.Exception.GetBaseException().Message }
    }

    if (-not $result.Success) {
        Write-Host "The answer file could not be created. This is what UnattendGen reported:`n" -ForegroundColor Red
        Write-Host $result.Output
        return
    }
    # "No ... have been specified" is about things that the user left for setup
    foreach ($line in ($result.Output -split "`r?`n" | Where-Object { $_ -like "WARNING:*" -and $_ -notlike "WARNING: No * specified.*" })) { Write-Problem $line }
    return $Target
}

function Show-FinishPage {
    param (
        [WizardSettings]$Settings,
        [string]$Target
    )

    Write-Host "The answer file is ready:" -ForegroundColor Green
    Write-Host "  $Target`n"
    Write-Host "To use it, copy it to the root of your installation media with the name autounattend.xml"

    $hasDomainPassword = @($Settings.Components | Where-Object { $_.Id -eq "Microsoft-Windows-UnattendedJoin" }).Count -gt 0
    if ($Settings.AccountMode -eq "Custom" -or $Settings.WirelessMode -eq "Custom" -or $hasDomainPassword) {
        Write-Problem "The file has passwords that anyone can read. Keep it in a safe place."
    }
    if (-not (Test-WindowsPlatform)) { return }

    $options = [ordered]@{
        "None" = "Finish"
        "Folder" = "Show the file in File Explorer"
        "Editor" = "Open the file in Notepad"
    }
    $windowsSim = Get-WindowsSimPath
    if ($null -ne $windowsSim) { $options["WindowsSim"] = "Open the file in Windows System Image Manager" }
    while ($true) {
        $choice = Read-Choice -Prompt "What do you want to do next?" -Default "None" -Options $options
        try {
            switch ($choice) {
                "None" { return }
                "Folder" { Start-Process -FilePath "explorer.exe" -ArgumentList "/select,`"$Target`"" }
                "Editor" { Start-Process -FilePath "notepad.exe" -ArgumentList "`"$Target`"" }
                "WindowsSim" { Start-Process -FilePath $windowsSim -ArgumentList "`"$Target`"" }
            }
        } catch {
            Write-Problem "Could not open the file: $($_.Exception.Message)"
        }
    }
}
