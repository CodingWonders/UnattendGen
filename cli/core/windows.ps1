# Extras that need Windows. Callers check Test-WindowsPlatform first. Everything
# here is optional, so problems end in "nothing found" and the wizard goes on.

function Show-ListWindow {
    param (
        [string]$Title,
        [object[]]$Items
    )

    try {
        return $Items | Select-Object -Property DisplayName, Id |
            Out-GridView -Title $Title -OutputMode Single |
            ForEach-Object { $id = $_.Id; $Items | Where-Object { $_.Id -eq $id } | Select-Object -First 1 }
    } catch {
        Write-Problem "The window could not be shown. Search here instead."
    }
}

function Show-DialogOnTop {
    # Without an owner, the dialog can open behind the terminal
    param ([object]$Dialog)

    $owner = [System.Windows.Forms.Form]::new()
    try {
        $owner.TopMost = $true
        if ($Dialog.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { return $Dialog.FileName }
    } finally {
        $owner.Dispose()
        $Dialog.Dispose()
    }
}

function Show-FileWindow {
    param ([string]$Title, [string]$Filter)

    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = [System.Windows.Forms.OpenFileDialog]::new()
        $dialog.Title = $Title
        $dialog.Filter = $Filter
        return Show-DialogOnTop -Dialog $dialog
    } catch {
        Write-Problem "The window could not be shown. Type the path instead."
    }
}

function Show-SaveWindow {
    param ([string]$FileName)

    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = [System.Windows.Forms.SaveFileDialog]::new()
        $dialog.Title = "Save the answer file"
        $dialog.Filter = "Answer files|*.xml"
        $dialog.FileName = $FileName
        # The wizard asks before overwriting files
        $dialog.OverwritePrompt = $false
        return Show-DialogOnTop -Dialog $dialog
    } catch {
        Write-Problem "The window could not be shown. Type the path instead."
    }
}

function Get-RegistryValue {
    param ([string]$Path, [string]$Name)

    return (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue).$Name
}

function Get-ThisPCRegion {
    <#
        Returns the Ids of the regional settings of this computer. Some can be empty.
    #>
    $keyboard = "$(Get-RegistryValue -Path 'HKCU:\Keyboard Layout\Preload' -Name '1')"
    if ($keyboard -ne "") {
        # Layouts that are not the default one of their language have a substitute
        $substitute = "$(Get-RegistryValue -Path 'HKCU:\Keyboard Layout\Substitutes' -Name $keyboard)"
        if ($substitute -ne "") { $keyboard = $substitute }
    }
    return [PSCustomObject]@{
        Language = [Globalization.CultureInfo]::CurrentUICulture.Name
        Locale   = [Globalization.CultureInfo]::CurrentCulture.Name
        Keyboard = $keyboard
        Location = "$(Get-RegistryValue -Path 'HKCU:\Control Panel\International\Geo' -Name 'Nation')"
        TimeZone = [TimeZoneInfo]::Local.Id
    }
}

function Get-ThisPCEditionName {
    # Returns the display name of the edition, as shown in the list of editions
    $names = @{
        "Core" = "Home"; "CoreN" = "Home N"; "CoreSingleLanguage" = "Home Single Language"
        "Education" = "Education"; "EducationN" = "Education N"
        "Professional" = "Pro"; "ProfessionalN" = "Pro N"
        "ProfessionalEducation" = "Pro Education"; "ProfessionalEducationN" = "Pro Education N"
        "ProfessionalWorkstation" = "Pro for Workstations"; "ProfessionalWorkstationN" = "Pro N for Workstations"
        "Enterprise" = "Enterprise"; "EnterpriseN" = "Enterprise N"
    }
    return $names["$(Get-RegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID')"]
}

function Get-LocalizedBuiltInAccounts {
    # The names of the Administrator and Guest accounts depend on the language of
    # Windows, but the last part of their SIDs is always 500 and 501
    try {
        return @(Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount = TRUE" -ErrorAction Stop |
            Where-Object { $_.SID -match "-50[01]$" } | Select-Object -ExpandProperty Name)
    } catch {
        return @()
    }
}

function Get-ThisPCNetwork {
    <#
        Returns the adapter that connects to other networks, with its gateway, its DNS
        servers and the domain of the computer. Returns nothing if there is no connection.
    #>
    try {
        $route = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction Stop |
            Sort-Object -Property { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
        $servers = @(Get-DnsClientServerAddress -InterfaceIndex $route.InterfaceIndex -ErrorAction Stop |
            ForEach-Object { $_.ServerAddresses } | Select-Object -Unique)
        $domain = ""
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        if ($computer.PartOfDomain) { $domain = $computer.Domain }
        return [PSCustomObject]@{
            Alias = $route.InterfaceAlias
            Gateway = $route.NextHop
            DnsServers = $servers
            Domain = $domain
        }
    } catch {
        return $null
    }
}

function Get-DismToolsFolders {
    foreach ($edition in @("Stable", "Preview")) {
        $folder = [IO.Path]::Combine([Environment]::GetFolderPath("ProgramFiles"), "DISMTools", $edition)
        if (Test-Path -LiteralPath $folder -PathType Container) { $folder }
    }
}

function Find-DismToolsGenerator {
    $relativePaths = @("Tools\UnattendGen\win-x64", "Tools\UnattendGen\SelfContained\amd64")
    if (-not [Environment]::Is64BitOperatingSystem) {
        $relativePaths = @("Tools\UnattendGen\win-x86", "Tools\UnattendGen\SelfContained\x86")
    }
    foreach ($folder in Get-DismToolsFolders) {
        foreach ($relativePath in $relativePaths) {
            $candidate = [IO.Path]::Combine($folder, $relativePath, "UnattendGen.exe")
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
}

function Get-StarterScriptFiles {
    # Returns the starter scripts of DISMTools that are meant for a stage
    param ([string]$Stage)

    $folderNames = @{
        "System" = "DuringSystemConfiguration"
        "FirstLogon" = "WhenFirstUserLogsOn"
        "FirstTimeUserLogon" = "WhenUsersLogOnForFirstTime"
    }
    if (-not $folderNames.ContainsKey($Stage)) { return }
    foreach ($folder in Get-DismToolsFolders) {
        $library = [IO.Path]::Combine($folder, "AutoUnattend", "StarterScripts")
        $files = @(foreach ($name in @($folderNames[$Stage], "UserScripts")) {
            Get-ChildItem -Path ([IO.Path]::Combine($library, $name)) -Filter "*.dtss" -File -ErrorAction SilentlyContinue
        })
        # Stable and Preview have mostly the same scripts
        if ($files.Count -gt 0) { return $files }
    }
}

function Get-WindowsSimPath {
    $programFiles = [Environment]::GetFolderPath("ProgramFilesX86")
    if ($programFiles -eq "") { $programFiles = [Environment]::GetFolderPath("ProgramFiles") }
    $path = [IO.Path]::Combine($programFiles, "Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\WSIM\x86\imgmgr.exe")
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
}
