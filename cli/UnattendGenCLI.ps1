<#
.SYNOPSIS
    Creates unattended answer files step by step.
.DESCRIPTION
    Command-line version of the unattended answer file wizard of DISMTools. It works
    in Windows, Linux and macOS, and needs UnattendGen.
.PARAMETER Target
    Path of the answer file. If it is not specified, the wizard asks for it.
.PARAMETER Generator
    Path of the UnattendGen program, or of its folder. If it is not specified, the
    wizard looks for it next to this folder, in the build folders of the project, in
    the PATH and, in Windows, in DISMTools.
.EXAMPLE
    ./UnattendGenCLI.ps1 -Target ./autounattend.xml
#>
using namespace System.Collections.Generic

param (
    [string]$Target = "",
    [string]$Generator = ""
)

$ErrorActionPreference = "Stop"

. "$PSScriptRoot/ui_common/cli_gui_common.ps1"
. "$PSScriptRoot/ui_common/prompts.ps1"
foreach ($classFile in (Get-ChildItem -Path "$PSScriptRoot/cls_common" -Filter "*.ps1" -Recurse | Select-Object -ExpandProperty FullName)) {
    # Don't load bogus classes
    $scriptContents = Get-Content -Path "$classFile" -Raw
    if (-not ($scriptContents.StartsWith("<# UNATTENDGEN_CLS #>"))) {
        continue
    }

    . "$classFile"
}
foreach ($scriptFolder in @("core", "pages")) {
    foreach ($scriptFile in (Get-ChildItem -Path "$PSScriptRoot/$scriptFolder" -Filter "*.ps1" | Select-Object -ExpandProperty FullName)) {
        . "$scriptFile"
    }
}

$global:product = "UnattendGen CLI"

function Set-WindowStageTitle {
    param (
        [string]$stage
    )

    # Not all terminals have a title
    try { $host.UI.RawUI.WindowTitle = "UnattendGen CLI -- $stage" } catch { Write-Verbose "No window title" }
}

function Stop-WithMessage {
    param ([string]$Message)

    Show-CenteredTextBox -Text "$Message Press ENTER to exit . . ." -MaxWidth 80 -CenterOfAll -ForegroundColor Red
    try { [void](Read-RawLine) } catch { Write-Verbose "No input" }
    exit 1
}

function Import-Resource {
    param ([string]$Name)

    # Windows PowerShell needs the encoding, and returns the array as a single object
    $items = Get-Content -Path "$PSScriptRoot/res/$Name.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    return $items | ForEach-Object { $_ }
}

# Set our awesome window title
Set-WindowStageTitle -stage "Welcome"

# Load data from json resources
if (-not (Test-Path -Path "$PSScriptRoot/res")) {
    Stop-WithMessage "Resources folder cannot be found. Internal data cannot be loaded."
}

Show-CenteredTextBox -Text "Loading internal data . . ." -MaxWidth 80 -CenterOfAll
try {
    $geoIds = [GeoId[]](Import-Resource "GeoId")
    $imgLangs = [ImageLanguage[]](Import-Resource "ImageLanguage")
    $keybIds = [KeyboardIdentifier[]](Import-Resource "KeyboardIdentifier")
    $offsets = [TimeOffset[]](Import-Resource "TimeOffset")
    $usrLocales = [UserLocale[]](Import-Resource "UserLocale")
    $componentList = Import-Resource "Component" | Select-Object -Property Id, @{ Name = "DisplayName"; Expression = { $_.Id } }, Passes
    $editions = Import-Resource "Edition"
} catch {
    Stop-WithMessage "Internal data cannot be loaded: $($_.Exception.Message)"
}

$generatorPath = Find-Generator -Path $Generator
if (-not $generatorPath) {
    Stop-WithMessage "UnattendGen cannot be found. Build the project, put this folder next to the program, or use the -Generator parameter."
}
$global:reservedAccountNames = Get-ReservedAccountNames

# Default settings
$settings = [WizardSettings]::new()
$settings.Language = Find-ListItem -Items $imgLangs -Id "en-US"
$settings.Locale = Find-ListItem -Items $usrLocales -Id "en-US"
$settings.Keyboard = Find-ListItem -Items $keybIds -Id "00000409"
$settings.Location = Find-ListItem -Items $geoIds -Id "244"
$settings.TimeZone = Find-ListItem -Items $offsets -Id "UTC"
$settings.Edition = Find-ListItem -Items $editions -Id "pro"
$firstUser = [User]::new()
$firstUser.Name = "admin"
$firstUser.DisplayName = "Admin"
$firstUser.Password = ""
$firstUser.Role = [AccountRole]::Administrators
$settings.Accounts.Add($firstUser)

# Pages of the wizard, in the order of DISMTools. Pages whose settings would not be
# used are not available.
$always = { $true }
$pages = @(
    @{ Title = "Regional Configuration"; IsAvailable = $always; Show = ${function:Show-RegionalPage} }
    @{ Title = "Basic System Configuration"; IsAvailable = $always; Show = ${function:Show-SystemPage} }
    @{ Title = "Time Zone"; IsAvailable = { param ($s) -not $s.RegionalInteractive }; Show = ${function:Show-TimeZonePage} }
    @{ Title = "Disk Configuration"; IsAvailable = $always; Show = ${function:Show-DiskPage} }
    @{ Title = "Product Key"; IsAvailable = { param ($s) $s.UsesSetupOptions() }; Show = ${function:Show-ProductKeyPage} }
    @{ Title = "User Accounts"; IsAvailable = $always; Show = ${function:Show-AccountsPage} }
    @{ Title = "Password Expiration"; IsAvailable = $always; Show = ${function:Show-PasswordExpirationPage} }
    @{ Title = "Account Lockout"; IsAvailable = $always; Show = ${function:Show-LockoutPage} }
    @{ Title = "Virtual Machine Support"; IsAvailable = $always; Show = ${function:Show-VirtualMachinePage} }
    @{ Title = "Wireless Networking"; IsAvailable = $always; Show = ${function:Show-WirelessPage} }
    @{ Title = "System Telemetry"; IsAvailable = $always; Show = ${function:Show-TelemetryPage} }
    @{ Title = "Post-installation Scripts"; IsAvailable = $always; Show = ${function:Show-ScriptsPage} }
    @{ Title = "Component Settings"; IsAvailable = $always; Show = ${function:Show-ComponentsPage} }
)

$targetPath = ""
if ($Target -ne "") {
    $targetPath = Resolve-UserPath -Path $Target
    if (-not (Test-Path -LiteralPath (Split-Path -Path $targetPath -Parent) -PathType Container)) {
        Stop-WithMessage "The folder of the answer file does not exist."
    }
}

Show-SectionMessage -sectionTitle "Welcome to the UnattendGen command-line interface (CLI)" -sectionDescription "This wizard will help you create your unattended answer file in a couple of steps."
Write-Host "  Press ENTER to accept the value in brackets. At any question, type :back to return"
Write-Host "  to the previous page, or :quit to leave.`n"
Write-Note "Using $generatorPath"
Write-Host ""

$exitCode = 1
$page = -1              # -1 is the welcome page, and the one after the last is the review
$step = 1               # Direction in which unavailable pages are skipped
$isReviewing = $false   # The user came from the review page to change something
while ($true) {
    try {
        if ($page -lt 0) {
            Show-CenteredTextBox -Text "Press ENTER to begin answer file creation . . ." -MaxWidth 60
            [void](Read-Line)
            if ($targetPath -ne "" -and (Test-Path -LiteralPath $targetPath) -and
                -not (Read-YesNo -Prompt "$targetPath exists. Overwrite it when the wizard finishes?" -Default $false)) {
                break
            }
            $page = 0
            $step = 1
        } elseif ($page -lt $pages.Count) {
            if (& $pages[$page].IsAvailable $settings) {
                Set-WindowStageTitle -stage $pages[$page].Title
                & $pages[$page].Show $settings
                $step = 1
                if ($isReviewing) { $page = $pages.Count - 1 }
            }
            $page += $step
        } else {
            Set-WindowStageTitle -stage "Finish"
            $isReviewing = $true
            $choice = Show-ReviewPage -Settings $settings -Pages $pages
            if ($choice -gt 0) {
                $page = $choice - 1
                continue
            }
            $file = Show-GenerationPage -Settings $settings -Generator $generatorPath -Target $targetPath
            if ($file) {
                $exitCode = 0
                Show-FinishPage -Settings $settings -Target $file
                break
            }
            Write-Host ""
            if (-not (Read-YesNo -Prompt "Go back to the review page?" -Default $true)) { break }
        }
    } catch {
        $message = "$($_.Exception.Message)"
        if ($message -eq $global:navBack) {
            if ($isReviewing -and $page -lt $pages.Count) {
                # Cancel the change and return to the review page
                $page = $pages.Count
            } else {
                $isReviewing = $false
                $step = -1
                $page = [Math]::Max(-1, $page - 1)
            }
        } elseif ($message -eq $global:navQuit) {
            break
        } elseif ($message -eq $global:navEndOfInput) {
            Write-Host "The input ended before the wizard did." -ForegroundColor Red
            break
        } else {
            throw
        }
    }
}

if ($exitCode -ne 0) { Write-Host "`nNo answer file was created." }
exit $exitCode
