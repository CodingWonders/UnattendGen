# Pages: user accounts, password expiration and Account Lockout

function Get-NameSuggestion {
    # Windows names the folder of Microsoft accounts with their first 5 letters
    param ([string]$DisplayName)

    $word = ($DisplayName.Trim() -split "\s+")[0].ToLowerInvariant()
    $word = [regex]::Replace($word, '[/\\\[\]:;|=,+*?<>"%.]', "")
    return $word.Substring(0, [Math]::Min(5, $word.Length))
}

function Edit-Account {
    param (
        [WizardSettings]$Settings,
        [User]$Account
    )

    $isNew = $null -eq $Account
    if ($isNew) {
        $Account = [User]::new()
        $Account.DisplayName = ""
        $Account.Name = ""
        $Account.Password = ""
        $Account.Role = [AccountRole]::Users
        if ($Settings.Accounts.Count -eq 0) { $Account.Role = [AccountRole]::Administrators }
    }

    Write-Host ""
    $displayName = Read-Text -Prompt "Display name" -Default $Account.DisplayName -Validator {
        param ($text)
        if ($text.Length -gt 256) { "Display names cannot have more than 256 characters." }
    }
    $suggestion = $Account.Name
    if ($suggestion -eq "" -and $displayName -ne "") { $suggestion = Get-NameSuggestion -DisplayName $displayName }

    while ($true) {
        $name = Read-Text -Prompt "Account name" -Default $suggestion -Validator { param ($text) Get-AccountNameProblem -Name $text }
        $repeated = @($Settings.Accounts | Where-Object { $_.Name -eq $name -and -not [object]::ReferenceEquals($_, $Account) })
        if ($repeated.Count -gt 0) {
            Write-Problem "There is already an account with the name '$name'."
        } elseif ($Settings.ComputerNameMode -eq "Fixed" -and $Settings.ComputerName -eq $name) {
            Write-Problem "The account cannot have the name of the computer."
        } else {
            break
        }
    }

    $password = $Account.Password
    if ($password -eq "" -or -not (Read-YesNo -Prompt "Keep the current password?" -Default $true)) {
        $password = Read-NewPassword -Prompt "Password"
    }
    $isAdministrator = Read-YesNo -Prompt "Is this account an administrator?" -Default ($Account.Role -eq [AccountRole]::Administrators)

    # Change the account at the end, so that :back does not leave it half-edited
    $Account.DisplayName = $displayName
    $Account.Name = $name
    $Account.Password = $password
    $Account.Role = [AccountRole]::Users
    if ($isAdministrator) { $Account.Role = [AccountRole]::Administrators }
    if ($isNew) { $Settings.Accounts.Add($Account) }
}

function Import-Accounts {
    # Reads the account files that DISMTools exports
    param ([WizardSettings]$Settings, [string]$Path)

    $document = [System.Xml.XmlDocument]::new()
    $document.Load($Path)
    $accounts = @(foreach ($card in $document.SelectNodes("/AccountCards/AccountCard")) {
        $account = [User]::new()
        $account.DisplayName = $card.GetAttribute("DisplayName")
        $account.Name = $card.GetAttribute("AccountName")
        $account.Password = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($card.GetAttribute("Base64Password")))
        $account.Role = [AccountRole]::Users
        if ($card.GetAttribute("IsAdministrator") -eq "true") { $account.Role = [AccountRole]::Administrators }
        $account
    })
    if ($accounts.Count -eq 0) { throw "The file has no accounts." }
    $Settings.Accounts.Clear()
    foreach ($account in ($accounts | Select-Object -First 100)) { $Settings.Accounts.Add($account) }
}

function Export-Accounts {
    param ([WizardSettings]$Settings, [string]$Path)

    $options = [System.Xml.XmlWriterSettings]::new()
    $options.Indent = $true
    $writer = [System.Xml.XmlWriter]::Create($Path, $options)
    try {
        $writer.WriteStartElement("AccountCards")
        $id = 0
        foreach ($account in $Settings.Accounts) {
            $id++
            $writer.WriteStartElement("AccountCard")
            $writer.WriteAttributeString("Id", "$id")
            $writer.WriteAttributeString("DisplayName", $account.DisplayName)
            $writer.WriteAttributeString("AccountName", $account.Name)
            $writer.WriteAttributeString("Base64Password", [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($account.Password)))
            $writer.WriteAttributeString("IsAdministrator", "$($account.Role -eq [AccountRole]::Administrators)".ToLowerInvariant())
            $writer.WriteEndElement()
        }
        $writer.WriteEndElement()
    } finally {
        $writer.Dispose()
    }
}

function Edit-AccountList {
    param ([WizardSettings]$Settings)

    while ($true) {
        Write-Host "`n  Accounts:" -ForegroundColor White
        for ($i = 0; $i -lt $Settings.Accounts.Count; $i++) {
            $account = $Settings.Accounts[$i]
            $password = "no password"
            if ($account.Password -ne "") { $password = "with password" }
            Write-Host ("  {0,3}. {1} ({2}) - {3}, {4}" -f ($i + 1), $account.Name, $account.DisplayName, $account.Role, $password)
        }
        if ($Settings.Accounts.Count -eq 0) { Write-Note "(none)" }
        Write-Host "`n  A = add, a number = edit, D and a number = delete, I = import, X = export, ENTER = continue"

        $answer = Read-Line -Prompt "Accounts"
        $number = 0
        if ($answer -eq "") {
            $problems = @(Get-SettingProblems -Settings $Settings | Where-Object { $_ -like "User Accounts:*" })
            if ($problems.Count -eq 0) { return }
            foreach ($problem in $problems) { Write-Problem $problem }
        } elseif ($answer -eq "A") {
            if ($Settings.Accounts.Count -ge 100) {
                Write-Problem "There cannot be more than 100 accounts."
            } else {
                Edit-Account -Settings $Settings
            }
        } elseif ($answer -eq "I") {
            $path = Read-ExistingFile -Prompt "Account file of DISMTools" -Filter "Account files|*.xml"
            if ($null -ne $path) {
                try { Import-Accounts -Settings $Settings -Path $path } catch { Write-Problem "Could not import the accounts: $($_.Exception.GetBaseException().Message)" }
            }
        } elseif ($answer -eq "X") {
            Write-Problem "Anyone who can read the exported file can get the passwords."
            $path = Read-Line -Prompt "File to create (ENTER to cancel)"
            if ($path -ne "") {
                try {
                    $path = Resolve-UserPath -Path $path
                    if (-not (Test-Path -LiteralPath $path) -or (Read-YesNo -Prompt "The file exists. Overwrite it?" -Default $false)) {
                        Export-Accounts -Settings $Settings -Path $path
                        Write-Note "Exported to $path"
                    }
                } catch {
                    if ("$($_.Exception.Message)" -like "UGCLI:*") { throw }
                    Write-Problem "Could not export the accounts: $($_.Exception.GetBaseException().Message)"
                }
            }
        } elseif ($answer -match "^(d\s*)?(\d+)$" -and [int]::TryParse($Matches[2], [ref]$number) -and $number -ge 1 -and $number -le $Settings.Accounts.Count) {
            if ($answer -match "^d") {
                $Settings.Accounts.RemoveAt($number - 1)
            } else {
                Edit-Account -Settings $Settings -Account $Settings.Accounts[$number - 1]
            }
        } else {
            Write-Problem "'$answer' is not one of the options."
        }
    }
}

function Show-AccountsPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure user accounts"

    $Settings.AccountMode = Read-Choice -Default $Settings.AccountMode -Options ([ordered]@{
        "Interactive" = "Create a local account during setup"
        "Microsoft" = "Ask for a Microsoft account during setup"
        "Custom" = "Create the accounts now"
    })
    if ($Settings.AccountMode -ne "Custom") { return }

    Edit-AccountList -Settings $Settings

    Write-Host "`nAutomatic logon after installation"
    $Settings.AutoLogonMode = Read-Choice -Default $Settings.AutoLogonMode -Options ([ordered]@{
        "None" = "Do not log on automatically"
        "FirstAdmin" = "Log on to the first administrator account of the list"
        "BuiltInAdmin" = "Log on to the built-in Administrator account"
    })
    if ($Settings.AutoLogonMode -eq "BuiltInAdmin" -and
        ($Settings.AutoLogonPassword -eq "" -or -not (Read-YesNo -Prompt "Keep the current password?" -Default $true))) {
        $Settings.AutoLogonPassword = Read-NewPassword -Prompt "Password of the built-in Administrator account"
    }

    Write-Host ""
    Write-Note "Base64 hides passwords at first sight, but anyone with the file can decode them."
    $Settings.ObscurePasswords = Read-YesNo -Prompt "Obscure passwords with Base64?" -Default $Settings.ObscurePasswords
}

function Show-PasswordExpirationPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure password expiration" -sectionDescription "NIST recommends that passwords do not expire."

    $mode = "Custom"
    if ($Settings.PasswordExpirationDays -eq 0) { $mode = "Never" }
    if ($Settings.PasswordExpirationDays -eq 42) { $mode = "Default" }
    $mode = Read-Choice -Default $mode -Options ([ordered]@{
        "Never" = "Passwords never expire (recommended)"
        "Default" = "Passwords expire after 42 days, as in Windows"
        "Custom" = "Passwords expire after the days you choose"
    })
    switch ($mode) {
        "Never" { $Settings.PasswordExpirationDays = 0 }
        "Default" { $Settings.PasswordExpirationDays = 42 }
        "Custom" {
            $default = $Settings.PasswordExpirationDays
            if ($default -eq 0) { $default = 42 }
            $Settings.PasswordExpirationDays = Read-Number -Prompt "Days" -Default $default -Minimum 1 -Maximum 999
        }
    }
}

function Show-LockoutPage {
    param ([WizardSettings]$Settings)

    Show-SectionMessage -sectionTitle "Configure Account Lockout policies" -sectionDescription "They lock an account after too many failed attempts to log on."

    $mode = "Custom"
    if ($Settings.LockoutAttempts -eq 10 -and $Settings.LockoutTimeframe -eq 10 -and $Settings.LockoutAutoUnlock -eq 10) { $mode = "Default" }
    if (-not $Settings.LockoutEnabled) { $mode = "Disabled" }
    $mode = Read-Choice -Default $mode -Options ([ordered]@{
        "Default" = "Default policies: 10 failed attempts in 10 minutes lock an account for 10 minutes"
        "Custom" = "Custom policies"
        "Disabled" = "Disable the policies. Passwords become easier to guess by brute force"
    })
    $Settings.LockoutEnabled = ($mode -ne "Disabled")
    switch ($mode) {
        "Default" {
            $Settings.LockoutAttempts = 10
            $Settings.LockoutTimeframe = 10
            $Settings.LockoutAutoUnlock = 10
        }
        "Custom" {
            Write-Host ""
            $Settings.LockoutAttempts = Read-Number -Prompt "Failed attempts (0 never locks accounts)" -Default $Settings.LockoutAttempts -Minimum 0 -Maximum 999
            $Settings.LockoutAutoUnlock = Read-Number -Prompt "Minutes until the account is unlocked" -Default $Settings.LockoutAutoUnlock -Minimum 1 -Maximum 99999
            # The time frame cannot be longer than the lockout
            $Settings.LockoutTimeframe = Read-Number -Prompt "Minutes in which the attempts are counted" -Default ([Math]::Min($Settings.LockoutTimeframe, $Settings.LockoutAutoUnlock)) -Minimum 1 -Maximum $Settings.LockoutAutoUnlock
        }
    }
}
