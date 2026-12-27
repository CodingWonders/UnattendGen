# Checks of the wizard. The functions return what is wrong, or nothing if the
# value is valid. The rules come from DISMTools and from the generator library.

function Get-ComputerNameProblem {
    param ([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return "Type a computer name." }
    if ($Name.Length -gt 15) { return "Computer names cannot have more than 15 characters." }
    if ($Name -match "\s") { return "Computer names cannot have spaces." }
    if ($Name -match "^[0-9]+$") { return "Computer names cannot have only digits." }
    if ($Name.IndexOfAny('{|}~[\]^'':;<=>?@!"#$%`()+/.,*&'.ToCharArray()) -ge 0) {
        return "Computer names cannot have special characters."
    }
}

function Get-ProductKeyProblem {
    param ([string]$Key)

    if ($Key -notmatch "^([A-Z0-9]{5}-){4}[A-Z0-9]{5}$") {
        return "Type the 25 characters of the product key, like this: XXXXX-XXXXX-XXXXX-XXXXX-XXXXX"
    }
}

function Get-ReservedAccountNames {
    $names = @("administrator", "guest", "defaultaccount", "system", "network service",
        "local service", "none", "wdagutilityaccount")
    if (Test-WindowsPlatform) { $names += Get-LocalizedBuiltInAccounts }
    return $names
}

function Get-AccountNameProblem {
    param ([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) { return "Type an account name." }
    if ($Name.Length -gt 20) { return "Account names cannot have more than 20 characters." }
    if ($Name.IndexOfAny('/\[]:;|=,+*?<>"%'.ToCharArray()) -ge 0) {
        return 'Account names cannot have any of these characters: / \ [ ] : ; | = , + * ? < > " %'
    }
    if ($Name.EndsWith(".")) { return "Account names cannot end with a dot." }
    if ($global:reservedAccountNames -contains $Name) { return "Windows reserves the name '$Name'." }
}

function Get-ComponentDataProblem {
    param ([string]$Data)

    if ([string]::IsNullOrWhiteSpace($Data)) { return "The component has no settings." }
    $document = [System.Xml.XmlDocument]::new()
    try {
        $document.LoadXml("<root xmlns='urn:schemas-microsoft-com:unattend' xmlns:wcm='http://schemas.microsoft.com/WMIConfig/2002/State'>$Data</root>")
    } catch {
        return "The XML is not well-formed: $($_.Exception.GetBaseException().Message)"
    }
    if ($document.SelectNodes("//*[local-name()='settings' or local-name()='component']").Count -gt 0) {
        return "Type only what goes inside the component, without the 'settings' and 'component' elements."
    }
}

function Get-WirelessPasswordProblem {
    param ([string]$Password, [string]$Authentication)

    if ($Authentication -eq "Open") { return }
    if ($Password -eq "") { return "This type of network needs a password." }
    if ($Authentication -eq "WPA2" -and ($Password.Length -lt 8 -or $Password.Length -gt 63)) {
        return "WPA2 passwords have from 8 to 63 characters."
    }
}

function Get-SettingProblems {
    <#
        Checks that depend on more than one setting, or on lists that must not be
        empty. Pages can be visited in any order, so this runs before generation.
    #>
    param ([WizardSettings]$Settings)

    if ($Settings.AccountMode -eq "Custom") {
        if ($Settings.Accounts.Count -eq 0) {
            "User Accounts: add at least one account."
        } elseif (@($Settings.Accounts | Where-Object { $_.Role -eq [AccountRole]::Administrators }).Count -eq 0) {
            "User Accounts: at least one account must be an administrator."
        }
        foreach ($account in $Settings.Accounts) {
            $problem = Get-AccountNameProblem -Name $account.Name
            if ($problem) { "User Accounts: '$($account.Name)' is not valid. $problem" }
            if ($Settings.ComputerNameMode -eq "Fixed" -and $account.Name -eq $Settings.ComputerName) {
                "User Accounts: '$($account.Name)' is also the computer name."
            }
        }
        foreach ($group in ($Settings.Accounts | Group-Object -Property Name | Where-Object { $_.Count -gt 1 })) {
            "User Accounts: '$($group.Name)' is repeated."
        }
    }

    if (-not $Settings.UsesSetupOptions()) {
        foreach ($component in ($Settings.Components | Where-Object { $_.Pass -eq "windowsPE" })) {
            "Components: '$($component.Id)' uses the windowsPE pass, which is not available if disk 0 is configured automatically."
        }
    }
}
