# Pages: post-installation scripts and components

$stageNames = [ordered]@{
    "System" = "During system configuration"
    "FirstLogon" = "When the first user logs on"
    "FirstTimeUserLogon" = "When each user logs on for the first time"
    "NTUserHiveModify" = "During system configuration, on the registry of new users (REG files only)"
}

function Read-StarterScript {
    <#
        Reads a starter script of DISMTools. It begins with lines such as
        "Language: PowerShell", and everything after them is the script.
    #>
    param ([string]$Path)

    $lines = @([IO.File]::ReadAllLines($Path))
    $header = @{}
    $first = 0
    while ($first -lt $lines.Count -and $lines[$first] -match "^(Language|Name|Description|Customizable):\s*(.*)$") {
        $header[$Matches[1]] = $Matches[2].Trim()
        $first++
    }
    $extensions = @{ "PowerShell" = "ps1"; "Batch" = "bat"; "VBScript" = "vbs" }
    if (-not $header.ContainsKey("Language") -or -not $extensions.ContainsKey($header["Language"])) {
        throw "It is not a starter script."
    }

    $script = [PostInstallScript]::new()
    $script.Name = $header["Name"]
    if (-not $script.Name) { $script.Name = [IO.Path]::GetFileNameWithoutExtension($Path) }
    $script.Extension = $extensions[$header["Language"]]
    $script.Contents = (@($lines | Select-Object -Skip $first) -join "`r`n").Trim()
    return [PSCustomObject]@{
        Id = [IO.Path]::GetFileNameWithoutExtension($Path)
        DisplayName = $script.Name
        Description = $header["Description"]
        Customizable = ($header["Customizable"] -eq "Yes")
        Script = $script
    }
}

function Read-ScriptFile {
    param ([string]$Path)

    $extension = [IO.Path]::GetExtension($Path).TrimStart(".").ToLowerInvariant()
    if ($extension -eq "dtss") { return (Read-StarterScript -Path $Path).Script }
    if ($extension -eq "cmd") { $extension = "bat" }
    if (@("ps1", "bat", "vbs", "reg") -notcontains $extension) {
        throw "Scripts of type '$extension' are not supported."
    }
    $script = [PostInstallScript]::new()
    $script.Name = [IO.Path]::GetFileName($Path)
    $script.Extension = $extension
    $script.Contents = [IO.File]::ReadAllText($Path)
    return $script
}

function Select-StarterScript {
    param ([string]$Stage)

    $starters = @(foreach ($file in Get-StarterScriptFiles -Stage $Stage) {
        try { Read-StarterScript -Path $file.FullName } catch { Write-Problem "Could not read $($file.Name)." }
    })
    if ($starters.Count -eq 0) {
        Write-Problem "There are no starter scripts for this moment."
        return
    }
    $starter = Select-ListItem -Title "Starter scripts of DISMTools" -Items $starters
    if ($starter.Description) { Write-Note $starter.Description }
    if ($starter.Customizable) {
        Write-Problem "This script has options at the beginning. To change them, save the script as a file, edit it, and add the file."
    }
    if (Read-YesNo -Prompt "Add this script?" -Default $true) { return $starter.Script }
}

function Add-Script {
    param ([WizardSettings]$Settings)

    Write-Host "`nWhen will the script run?"
    $stage = Read-Choice -Default "System" -Options $stageNames

    $sources = [ordered]@{ "File" = "Load it from a file (PS1, BAT, CMD, VBS, REG or DTSS)" }
    if ($stage -ne "NTUserHiveModify") {
        $sources["Type"] = "Type it here"
        if ((Test-WindowsPlatform) -and @(Get-StarterScriptFiles -Stage $stage).Count -gt 0) {
            $sources["Starter"] = "Choose a starter script of DISMTools"
        }
    }
    Write-Host "`nWhere is the script?"
    $script = $null
    switch (Read-Choice -Default "File" -Options $sources) {
        "File" {
            $path = Read-ExistingFile -Prompt "Script file" -Filter "Scripts|*.ps1;*.bat;*.cmd;*.vbs;*.reg;*.dtss|All files|*.*"
            if ($null -eq $path) { return }
            try { $script = Read-ScriptFile -Path $path } catch { Write-Problem "Could not add the script: $($_.Exception.GetBaseException().Message)" }
        }
        "Type" {
            $script = [PostInstallScript]::new()
            $script.Extension = Read-Choice -Prompt "Language" -Default "ps1" -Options ([ordered]@{ "ps1" = "PowerShell"; "bat" = "Batch"; "vbs" = "VBScript" })
            $script.Name = "Typed script"
            $script.Contents = Read-TextBlock -Prompt "Type or paste the script."
        }
        "Starter" { $script = Select-StarterScript -Stage $stage }
    }
    if ($null -eq $script) { return }

    if ([string]::IsNullOrWhiteSpace($script.Contents)) {
        Write-Problem "The script is empty, so it was not added."
        return
    }
    if ($stage -eq "NTUserHiveModify" -and
        ($script.Extension -ne "reg" -or -not $script.Contents.StartsWith("Windows Registry Editor Version 5.00"))) {
        Write-Problem "Only REG files that begin with 'Windows Registry Editor Version 5.00' can be used at this moment."
        return
    }
    $script.Stage = $stage
    $Settings.Scripts.Add($script)
    Write-Host "  Added: $($script.Name)" -ForegroundColor Green
}

function Show-ScriptsPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure post-installation scripts" -sectionDescription "Scripts of the same moment run in the order of the list."

    while ($true) {
        Write-Host "`n  Scripts:" -ForegroundColor White
        for ($i = 0; $i -lt $Settings.Scripts.Count; $i++) {
            $script = $Settings.Scripts[$i]
            Write-Host ("  {0,3}. {1} ({2}) - {3}" -f ($i + 1), $script.Name, $script.Extension, $stageNames[$script.Stage])
        }
        if ($Settings.Scripts.Count -eq 0) { Write-Note "(none)" }
        Write-Host "`n  A = add, V and a number = view, U and a number = move up, D and a number = delete, ENTER = continue"

        $answer = Read-Line -Prompt "Scripts"
        if ($answer -eq "") { break }
        $number = 0
        if ($answer -eq "A") {
            Add-Script -Settings $Settings
        } elseif ($answer -match "^([vud])\s*(\d+)$" -and [int]::TryParse($Matches[2], [ref]$number) -and $number -ge 1 -and $number -le $Settings.Scripts.Count) {
            $script = $Settings.Scripts[$number - 1]
            switch ($answer.Substring(0, 1)) {
                "v" { Write-Host "`n$($script.Contents)" }
                "u" {
                    if ($number -gt 1) {
                        $Settings.Scripts.RemoveAt($number - 1)
                        $Settings.Scripts.Insert($number - 2, $script)
                    }
                }
                "d" { $Settings.Scripts.RemoveAt($number - 1) }
            }
        } else {
            Write-Problem "'$answer' is not one of the options."
        }
    }

    if ($Settings.Scripts.Count -eq 0) {
        $Settings.RestartExplorer = $false
        $Settings.HideScriptWindows = $false
        return
    }
    $Settings.RestartExplorer = Read-YesNo -Prompt "Restart Windows Explorer after running the scripts?" -Default $Settings.RestartExplorer
    $Settings.HideScriptWindows = Read-YesNo -Prompt "Hide the windows of the scripts?" -Default $Settings.HideScriptWindows
}

# Components that the generator configures. Changing them removes its settings.
$reservedComponents = @(
    "Microsoft-Windows-Deployment/specialize"
    "Microsoft-Windows-International-Core/oobeSystem"
    "Microsoft-Windows-International-Core-WinPE/windowsPE"
    "Microsoft-Windows-Setup/windowsPE"
    "Microsoft-Windows-Shell-Setup/specialize"
    "Microsoft-Windows-Shell-Setup/oobeSystem"
)

function Set-Component {
    # Adds a component, or replaces the one with the same name and pass
    param ([WizardSettings]$Settings, [string]$Id, [string]$Pass, [string]$Data)

    $component = $Settings.Components | Where-Object { $_.Id -eq $Id -and $_.Pass -eq $Pass } | Select-Object -First 1
    if ($null -eq $component) {
        $component = [SystemComponent]::new()
        $component.Id = $Id
        $component.Pass = $Pass
        $Settings.Components.Add($component)
    }
    $component.Data = $Data
    Write-Host "  Saved: $Id ($Pass)" -ForegroundColor Green
}

function Add-Component {
    param ([WizardSettings]$Settings)

    $chosen = Select-ListItem -Title "Component" -Items $componentList
    $passes = [ordered]@{}
    foreach ($pass in $chosen.Passes) {
        if ($pass -eq "windowsPE" -and -not $Settings.UsesSetupOptions()) { continue }
        $passes[$pass] = $pass
    }
    if ($passes.Count -eq 0) {
        Write-Problem "This component only has the windowsPE pass, which is not available if disk 0 is configured automatically."
        return
    }
    $pass = @($passes.Keys)[0]
    if ($passes.Count -gt 1) { $pass = Read-Choice -Prompt "Pass" -Default $pass -Options $passes }

    if ($reservedComponents -contains "$($chosen.Id)/$pass") {
        Write-Problem "UnattendGen already uses this component. Your settings will replace all of its settings,"
        Write-Problem "which can make the answer file stop working."
        if (-not (Read-YesNo -Prompt "Continue?" -Default $false)) { return }
    }
    if (@($Settings.Components | Where-Object { $_.Id -eq $chosen.Id -and $_.Pass -eq $pass }).Count -gt 0 -and
        -not (Read-YesNo -Prompt "This component is already in the list. Replace it?" -Default $false)) { return }

    Write-Note "Help: https://learn.microsoft.com/windows-hardware/customize/desktop/unattend/components-b-unattend"
    Write-Host "`nWhere is the XML code of the component?"
    $source = Read-Choice -Default "Type" -Options ([ordered]@{ "Type" = "Type it here"; "File" = "Load it from a file" })
    if ($source -eq "File") {
        $path = Read-ExistingFile -Prompt "XML file" -Filter "XML files|*.xml|All files|*.*"
        if ($null -eq $path) { return }
        $data = [IO.File]::ReadAllText($path)
    } else {
        $data = Read-TextBlock -Prompt "Type or paste what goes inside the component."
    }
    $problem = Get-ComponentDataProblem -Data $data
    if ($problem) {
        Write-Problem "The component was not added. $problem"
        return
    }
    Set-Component -Settings $Settings -Id $chosen.Id -Pass $pass -Data $data
}

function Add-DomainJoin {
    # Creates the same components as the domain assistant of DISMTools
    param ([WizardSettings]$Settings)

    $network = $null
    if (Test-WindowsPlatform) { $network = Get-ThisPCNetwork }
    $defaultDomain = ""
    $defaultServers = ""
    $defaultAlias = "Ethernet"
    if ($null -ne $network) {
        Write-Note "The suggestions come from the network connection of this computer."
        $defaultDomain = $network.Domain
        $defaultServers = $network.DnsServers -join ","
        $defaultAlias = $network.Alias
    }
    $required = { param ($text) if ($text -eq "") { "This is required." } }

    Write-Host ""
    $domain = Read-Text -Prompt "Domain, such as corp.contoso.com" -Default $defaultDomain -Validator $required
    $user = Read-Text -Prompt "Account that can join computers to the domain" -Validator $required
    $password = Read-NewPassword -Prompt "Password"
    $servers = Read-Text -Prompt "DNS servers of the domain, separated with commas" -Default $defaultServers -Validator {
        param ($text)
        foreach ($server in ($text -split ",")) {
            $address = $null
            if (-not [Net.IPAddress]::TryParse($server.Trim(), [ref]$address)) { return "'$($server.Trim())' is not an IP address." }
        }
    }
    $alias = Read-Text -Prompt "Name of the network adapter in the new system" -Default $defaultAlias -Validator $required

    $escape = { param ($text) [Security.SecurityElement]::Escape($text) }
    $domainXml = & $escape $domain
    $position = 0
    $serverXml = @(foreach ($server in ($servers -split ",")) {
        $position++
        "            <IpAddress wcm:action=`"add`" wcm:keyValue=`"$position`">$($server.Trim())</IpAddress>"
    }) -join "`r`n"

    Set-Component -Settings $Settings -Id "Microsoft-Windows-DNS-Client" -Pass "specialize" -Data @"
<DNSDomain>$domainXml</DNSDomain>
<DNSSuffixSearchOrder>
    <DomainName wcm:action="add" wcm:keyValue="1">$domainXml</DomainName>
</DNSSuffixSearchOrder>
<UseDomainNameDevolution>true</UseDomainNameDevolution>
<Interfaces>
    <Interface wcm:action="add">
        <Identifier>$(& $escape $alias)</Identifier>
        <DNSDomain>$domainXml</DNSDomain>
        <DNSServerSearchOrder>
$serverXml
        </DNSServerSearchOrder>
        <EnableAdapterDomainNameRegistration>true</EnableAdapterDomainNameRegistration>
        <DisableDynamicUpdate>false</DisableDynamicUpdate>
    </Interface>
</Interfaces>
"@
    Set-Component -Settings $Settings -Id "Microsoft-Windows-UnattendedJoin" -Pass "specialize" -Data @"
<Identification>
    <JoinDomain>$domainXml</JoinDomain>
    <Credentials>
        <Domain>$domainXml</Domain>
        <Username>$(& $escape $user)</Username>
        <Password>$(& $escape $password)</Password>
    </Credentials>
</Identification>
"@
    Write-Problem "The password of the domain account is saved in the answer file without encryption."
}

function Show-ComponentsPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure additional components" -sectionDescription "This page is for advanced users. Press ENTER to continue without changes."

    while ($true) {
        Write-Host "`n  Components:" -ForegroundColor White
        for ($i = 0; $i -lt $Settings.Components.Count; $i++) {
            Write-Host ("  {0,3}. {1} ({2})" -f ($i + 1), $Settings.Components[$i].Id, $Settings.Components[$i].Pass)
        }
        if ($Settings.Components.Count -eq 0) { Write-Note "(none)" }
        Write-Host "`n  A = add, J = join a domain, V and a number = view, D and a number = delete, ENTER = continue"

        $answer = Read-Line -Prompt "Components"
        if ($answer -eq "") { return }
        $number = 0
        if ($answer -eq "A") {
            Add-Component -Settings $Settings
        } elseif ($answer -eq "J") {
            Add-DomainJoin -Settings $Settings
        } elseif ($answer -match "^([vd])\s*(\d+)$" -and [int]::TryParse($Matches[2], [ref]$number) -and $number -ge 1 -and $number -le $Settings.Components.Count) {
            if ($answer -match "^v") {
                Write-Host "`n$($Settings.Components[$number - 1].Data)"
            } else {
                $Settings.Components.RemoveAt($number - 1)
            }
        } else {
            Write-Problem "'$answer' is not one of the options."
        }
    }
}
