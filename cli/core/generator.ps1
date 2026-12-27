# Finds UnattendGen, writes the configuration files it needs and runs it

function Find-Generator {
    <#
        Returns the path of the UnattendGen program, or nothing if it is not found.
        A path given by the user is the only one considered.
    #>
    param ([string]$Path = "")

    $isWindowsHost = Test-WindowsPlatform
    $names = @("UnattendGen", "UnattendGen.dll")
    if ($isWindowsHost) { $names = @("UnattendGen.exe", "UnattendGen.dll") }

    if ($Path -ne "") {
        $Path = Resolve-UserPath -Path $Path
        if (Test-Path -LiteralPath $Path -PathType Leaf) { return $Path }
        $folders = @($Path)
    } else {
        $root = Split-Path -Path $PSScriptRoot -Parent
        $parent = Split-Path -Path $root -Parent
        # Next to the CLI, as in a release, and then where the project is built
        $folders = @($root, $parent)
        foreach ($configuration in @("Release", "Debug")) {
            $folders += [IO.Path]::Combine($parent, "bin", $configuration, "net10.0")
        }
    }

    foreach ($folder in $folders) {
        foreach ($name in $names) {
            $candidate = [IO.Path]::Combine($folder, $name)
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
    if ($Path -ne "") { return $null }

    $command = Get-Command -Name "UnattendGen" -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command) { return $command.Source }

    if ($isWindowsHost) { return Find-DismToolsGenerator }
}

function Write-ConfigFile {
    <#
        Writes a configuration file. Entries are hash tables with the name of the
        element and its attributes. XmlWriter escapes the values.
    #>
    param (
        [string]$Path,
        [object[]]$Entries
    )

    $options = [System.Xml.XmlWriterSettings]::new()
    $options.Indent = $true
    $options.Encoding = [System.Text.UTF8Encoding]::new($false)
    $writer = [System.Xml.XmlWriter]::Create($Path, $options)
    try {
        $writer.WriteStartElement("root")
        foreach ($entry in $Entries) {
            $writer.WriteStartElement($entry.Name)
            foreach ($attribute in $entry.Attributes.GetEnumerator()) {
                $writer.WriteAttributeString($attribute.Key, "$($attribute.Value)")
            }
            $writer.WriteEndElement()
        }
        $writer.WriteEndElement()
    } finally {
        $writer.Dispose()
    }
}

function Export-WizardSettings {
    <#
        Writes the configuration files to the folder of the generator, and returns
        the switches that make the generator use them.
    #>
    param (
        [WizardSettings]$Settings,
        [string]$Folder
    )

    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $switches = [System.Collections.Generic.List[string]]::new()

    # Regional configuration and time zone
    if (-not $Settings.RegionalInteractive) {
        $regionFile = Join-Path $Folder "region.xml"
        Write-ConfigFile -Path $regionFile -Entries @(
            @{ Name = "ImageLanguage"; Attributes = [ordered]@{ Id = $Settings.Language.Id; DisplayName = $Settings.Language.DisplayName } }
            @{ Name = "UserLocale"; Attributes = [ordered]@{ Id = $Settings.Locale.Id; DisplayName = $Settings.Locale.DisplayName; LCID = $Settings.Locale.LCID; KeyboardLayout = $Settings.Locale.KeyboardLayout; GeoLocation = $Settings.Locale.GeoLocation } }
            @{ Name = "KeyboardIdentifier"; Attributes = [ordered]@{ Id = $Settings.Keyboard.Id; DisplayName = $Settings.Keyboard.DisplayName; Type = $Settings.Keyboard.Type } }
            @{ Name = "GeoId"; Attributes = [ordered]@{ Id = $Settings.Location.Id; DisplayName = $Settings.Location.DisplayName } }
            @{ Name = "TimeOffset"; Attributes = [ordered]@{ Id = $Settings.TimeZone.Id; DisplayName = $Settings.TimeZone.DisplayName } }
        )
        $switches.Add("--regionfile=$regionFile")
    }
    if ($Settings.UsesImplicitTimeZone()) { $switches.Add("--tzImplicit") }

    # Basic system configuration
    $switches.Add("--architecture=$($Settings.Architectures -join ',')")
    if ($Settings.BypassNetwork -and -not $Settings.TargetsOnlyX86()) { $switches.Add("--BypassNRO") }
    switch ($Settings.ComputerNameMode) {
        "Fixed" { $switches.Add("--computername=$($Settings.ComputerName)") }
        "Script" { $switches.Add("--computername=script:$($Settings.ComputerNameScript)") }
    }

    # Disk configuration, and the options that depend on it
    if ($Settings.UsesSetupOptions()) {
        $switches.Add("--partmode=interactive")
        if ($Settings.BypassRequirements -and -not $Settings.TargetsOnlyX86()) { $switches.Add("--LabConfig") }
        if ($Settings.UseConfigSet) { $switches.Add("--ConfigSet") }
        switch ($Settings.KeyMode) {
            "Generic" {
                Write-ConfigFile -Path (Join-Path $Folder "edition.xml") -Entries @(
                    @{ Name = "Edition"; Attributes = [ordered]@{ Id = $Settings.Edition.Id; DisplayName = $Settings.Edition.DisplayName; Key = $Settings.Edition.Key } }
                )
                $switches.Add("--generic")
            }
            "Firmware" { $switches.Add("--firmware") }
            "Custom" { $switches.Add("--customkey=$($Settings.CustomKey)") }
        }
    } else {
        $recovery = "No"
        if ($Settings.InstallRecovery) { $recovery = "WinRE" }
        Write-ConfigFile -Path (Join-Path $Folder "unattPartSettings.xml") -Entries @(
            @{ Name = "DiskZero"; Attributes = [ordered]@{ PartitionStyle = $Settings.PartitionStyle; RecoveryEnvironment = $recovery; ESPSize = $Settings.EspSize; RESize = $Settings.RecoverySize } }
        )
        $switches.Add("--partmode=unattended")
    }

    # User accounts. The generator needs --customusers before --autologon
    switch ($Settings.AccountMode) {
        "Microsoft" { $switches.Add("--msa") }
        "Custom" {
            $entries = foreach ($account in $Settings.Accounts) {
                $group = "Users"
                if ($account.Role -eq [AccountRole]::Administrators) { $group = "Admins" }
                $displayName = $account.DisplayName
                if ($displayName -eq "") { $displayName = $account.Name }
                @{ Name = "UserAccount"; Attributes = [ordered]@{ Enabled = "1"; Name = $account.Name; DisplayName = $displayName; Password = $account.Password; Group = $group } }
            }
            Write-ConfigFile -Path (Join-Path $Folder "userAccounts.xml") -Entries @($entries)
            $switches.Add("--customusers")
            switch ($Settings.AutoLogonMode) {
                "FirstAdmin" { $switches.Add("--autologon=firstadmin") }
                "BuiltInAdmin" {
                    Write-ConfigFile -Path (Join-Path $Folder "autoLogon.xml") -Entries @(
                        @{ Name = "BuiltInAdmin"; Attributes = [ordered]@{ Password = $Settings.AutoLogonPassword } }
                    )
                    $switches.Add("--autologon=builtinadmin")
                }
            }
            if ($Settings.ObscurePasswords) { $switches.Add("--b64obscure") }
        }
    }
    if ($Settings.PasswordExpirationDays -gt 0) { $switches.Add("--pwExpire=$($Settings.PasswordExpirationDays)") }

    # Account Lockout
    if ($Settings.LockoutEnabled) {
        Write-ConfigFile -Path (Join-Path $Folder "lockout.xml") -Entries @(
            @{ Name = "AccountLockout"; Attributes = [ordered]@{ FailedAttempts = $Settings.LockoutAttempts; Timeframe = $Settings.LockoutTimeframe; AutoUnlock = $Settings.LockoutAutoUnlock } }
        )
        $switches.Add("--lockout=yes")
    } else {
        $switches.Add("--lockout=no")
    }

    if ($Settings.VirtualMachine -ne "") { $switches.Add("--vm=$($Settings.VirtualMachine)") }

    # Wireless networking
    switch ($Settings.WirelessMode) {
        "Skip" { $switches.Add("--wifi=no") }
        "Custom" {
            $nonBroadcast = "0"
            if ($Settings.WirelessNonBroadcast) { $nonBroadcast = "1" }
            Write-ConfigFile -Path (Join-Path $Folder "wireless.xml") -Entries @(
                @{ Name = "WirelessNetwork"; Attributes = [ordered]@{ Name = $Settings.WirelessName; Password = $Settings.WirelessPassword; AuthMode = $Settings.WirelessAuthentication; NonBroadcast = $nonBroadcast } }
            )
            $switches.Add("--wifi=yes")
        }
    }

    # System telemetry
    if ($Settings.Telemetry -ne "Interactive") { $switches.Add("--telem=$($Settings.Telemetry.ToLowerInvariant())") }

    # Post-installation scripts
    if ($Settings.Scripts.Count -gt 0) {
        $number = 0
        $entries = foreach ($script in $Settings.Scripts) {
            $number++
            $scriptFolder = [IO.Path]::Combine($Folder, "Scripts", $script.Stage)
            [void][IO.Directory]::CreateDirectory($scriptFolder)
            $scriptFile = [IO.Path]::Combine($scriptFolder, ("Script{0:d4}.{1}" -f $number, $script.Extension))
            [IO.File]::WriteAllText($scriptFile, $script.Contents, $utf8)
            @{ Name = "PostInstallScript"; Attributes = [ordered]@{ ScriptContent = "file:$scriptFile"; Stage = $script.Stage } }
        }
        Write-ConfigFile -Path (Join-Path $Folder "scripts.xml") -Entries @($entries)
        $switches.Add("--customscripts")
    }
    if ($Settings.HideScriptWindows) { $switches.Add("--hidewindows") }
    if ($Settings.RestartExplorer) { $switches.Add("--restartexplorer") }

    # Components
    if ($Settings.Components.Count -gt 0) {
        $componentFolder = Join-Path $Folder "Components"
        [void][IO.Directory]::CreateDirectory($componentFolder)
        foreach ($component in $Settings.Components) {
            $componentFile = Join-Path $componentFolder "$($component.Id)_$($component.Pass).xml"
            [IO.File]::WriteAllText($componentFile, $component.Data, $utf8)
        }
        $switches.Add("--customcomponents")
    }

    # Lists are unrolled when functions return them
    return $switches.ToArray()
}

function New-PrivateFolder {
    # Configuration files have passwords, so other users must not be able to read them
    $path = [IO.Path]::Combine([IO.Path]::GetTempPath(), "UnattendGenCLI-$([Guid]::NewGuid().ToString('N'))")
    [void][IO.Directory]::CreateDirectory($path)
    if (-not (Test-WindowsPlatform)) {
        & chmod 700 $path
        if ($LASTEXITCODE -ne 0) {
            [IO.Directory]::Delete($path)
            throw "Could not protect the temporary folder."
        }
    }
    return $path
}

function Copy-Generator {
    <#
        The generator reads its configuration files from its own folder. Using a copy
        works if that folder is read-only, and keeps the files that the user has there.
    #>
    param (
        [string]$Generator,
        [string]$Folder
    )

    $source = Split-Path -Path $Generator -Parent
    foreach ($file in [IO.Directory]::GetFiles($source)) {
        if (@(".xml", ".zip", ".pdb") -contains [IO.Path]::GetExtension($file).ToLowerInvariant()) { continue }
        [IO.File]::Copy($file, [IO.Path]::Combine($Folder, [IO.Path]::GetFileName($file)))
    }
    $runtimes = Join-Path $source "runtimes"
    if (Test-Path -LiteralPath $runtimes -PathType Container) {
        Copy-Item -LiteralPath $runtimes -Destination $Folder -Recurse
    }

    $copy = Join-Path $Folder (Split-Path -Path $Generator -Leaf)
    # Archives made in Windows do not mark the program as executable
    if (-not (Test-WindowsPlatform) -and [IO.Path]::GetExtension($copy) -ne ".dll") { & chmod u+x $copy }
    return $copy
}

function ConvertTo-NativeArgument {
    # Quotes an argument for programs that use the parsing rules of the C runtime
    param ([string]$Argument)

    $escaped = [regex]::Replace($Argument, '(\\*)"', '$1$1\"')
    return '"' + [regex]::Replace($escaped, '(\\+)$', '$1$1') + '"'
}

function Invoke-Generator {
    <#
        Generates the answer file and returns an object with the result:
        Success, and Output with what the generator said
    #>
    param (
        [WizardSettings]$Settings,
        [string]$Generator,
        [string]$Target
    )

    $folder = New-PrivateFolder
    try {
        $program = Copy-Generator -Generator $Generator -Folder $folder
        $result = Join-Path $folder "result.xml"
        [string[]]$arguments = @("--target=$result")
        $arguments += Export-WizardSettings -Settings $Settings -Folder $folder
        if ([IO.Path]::GetExtension($program) -eq ".dll") {
            $arguments = @($program) + $arguments
            $program = "dotnet"
        }

        $start = [System.Diagnostics.ProcessStartInfo]::new()
        $start.FileName = $program
        $start.WorkingDirectory = $folder
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        if ($null -ne $start.PSObject.Properties["ArgumentList"]) {
            foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
        } else {
            # Windows PowerShell
            $start.Arguments = @($arguments | ForEach-Object { ConvertTo-NativeArgument -Argument $_ }) -join " "
        }

        $process = [System.Diagnostics.Process]::Start($start)
        $errors = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()
        $output = ($output + $errors.Result).Trim()

        # Do not trust the exit code alone. The generator exits with an HRESULT, and
        # UNIX systems only keep its last byte, which is 0 for the most common errors.
        $success = ($process.ExitCode -eq 0) -and (Test-Path -LiteralPath $result -PathType Leaf)
        if ($success) { [IO.File]::Copy($result, $Target, $true) }
        return [PSCustomObject]@{ Success = $success; Output = $output }
    } finally {
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $folder) {
            Write-Problem "Could not delete the temporary folder, which can have passwords: $folder"
        }
    }
}
