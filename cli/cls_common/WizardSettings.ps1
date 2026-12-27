<# UNATTENDGEN_CLS #>

# Everything the user can choose in the wizard. The defaults match those of the
# DISMTools wizard. Properties that hold other CLI classes are typed as [object]
# because class files are not loaded in any particular order.
class WizardSettings {
    # Regional configuration
    [bool]$RegionalInteractive = $false
    [object]$Language
    [object]$Locale
    [object]$Keyboard
    [object]$Location

    # Basic system configuration
    [string[]]$Architectures = @("amd64")
    [bool]$BypassRequirements = $false
    [bool]$BypassNetwork = $false
    [bool]$UseConfigSet = $false
    # Random, Fixed or Script
    [string]$ComputerNameMode = "Random"
    [string]$ComputerName = ""
    [string]$ComputerNameScript = "return 'DESKTOP-{0}' -f -join ((48..57) + (65..90) | Get-Random -Count 7 | ForEach-Object {[char]`$_})"

    # Time zone
    [bool]$TimeZoneImplicit = $true
    [object]$TimeZone

    # Disk configuration
    [bool]$DiskInteractive = $true
    [string]$PartitionStyle = "GPT"
    [int]$EspSize = 300
    [bool]$InstallRecovery = $true
    [int]$RecoverySize = 1000

    # Product key: Generic, Firmware or Custom
    [string]$KeyMode = "Generic"
    [object]$Edition
    [string]$CustomKey = ""

    # User accounts: Interactive, Microsoft or Custom
    [string]$AccountMode = "Interactive"
    [System.Collections.Generic.List[object]]$Accounts = [System.Collections.Generic.List[object]]::new()
    # None, FirstAdmin or BuiltInAdmin
    [string]$AutoLogonMode = "None"
    [string]$AutoLogonPassword = ""
    [bool]$ObscurePasswords = $true

    # Password expiration. 0 means that passwords never expire
    [int]$PasswordExpirationDays = 0

    # Account Lockout
    [bool]$LockoutEnabled = $true
    [int]$LockoutAttempts = 10
    [int]$LockoutTimeframe = 10
    [int]$LockoutAutoUnlock = 10

    # Virtual machine support: value of the --vm switch, or nothing
    [string]$VirtualMachine = ""

    # Wireless networking: Interactive, Skip or Custom
    [string]$WirelessMode = "Interactive"
    [string]$WirelessName = ""
    [string]$WirelessPassword = ""
    [string]$WirelessAuthentication = "WPA2"
    [bool]$WirelessNonBroadcast = $false

    # System telemetry: Interactive, Yes or No
    [string]$Telemetry = "No"

    # Post-installation scripts
    [System.Collections.Generic.List[object]]$Scripts = [System.Collections.Generic.List[object]]::new()
    [bool]$RestartExplorer = $false
    [bool]$HideScriptWindows = $false

    # Components
    [System.Collections.Generic.List[object]]$Components = [System.Collections.Generic.List[object]]::new()

    # The generator replaces Windows Setup with its own script when it configures
    # disk 0, and it ignores the options that only Windows Setup understands.
    [bool] UsesSetupOptions() {
        return $this.DiskInteractive
    }

    # An explicit time zone travels in the region file, which is not written if
    # regional settings are configured during setup.
    [bool] UsesImplicitTimeZone() {
        return $this.RegionalInteractive -or $this.TimeZoneImplicit
    }

    [bool] TargetsOnlyX86() {
        return ($this.Architectures.Count -eq 1) -and ($this.Architectures[0] -eq "x86")
    }
}
