<# UNATTENDGEN_CLS #>

class PostInstallScript {
    [string]$Name
    # Stage names of the generator: System, FirstLogon, FirstTimeUserLogon or NTUserHiveModify
    [string]$Stage
    # File extension without the dot: ps1, bat, vbs or reg
    [string]$Extension
    [string]$Contents
}
