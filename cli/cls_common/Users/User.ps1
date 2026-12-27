<# UNATTENDGEN_CLS #>

enum AccountRole {
    Administrators
    Users
}

class User {
    [string]$Name
    [string]$DisplayName
    [string]$Password
    [AccountRole]$Role
}