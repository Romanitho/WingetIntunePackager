BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "New-ConnectionSettings" {
    It "trims all values" {
        $Settings = New-ConnectionSettings " tenant " " client " " http://localhost "
        $Settings.TenantId | Should -BeExactly "tenant"
        $Settings.ClientId | Should -BeExactly "client"
        $Settings.RedirectUri | Should -BeExactly "http://localhost"
    }

    It "uses the default redirect URI if it is '<Value>'" -ForEach @{ Value = $null }, @{ Value = "" }, @{ Value = "  " } {
        (New-ConnectionSettings "tenant" "client" $Value).RedirectUri | Should -BeExactly $DefaultRedirectUri
    }

    It "returns empty strings without arguments" {
        $Settings = New-ConnectionSettings
        $Settings.TenantId | Should -BeExactly ""
        $Settings.ClientId | Should -BeExactly ""
    }
}

Describe "Get-ConfigFile" {
    It "returns the saved file, then the app folder, then the current folder" {
        Push-Location $TestDrive
        try {
            $Files = @(Get-ConfigFile)
        }
        finally {
            Pop-Location
        }
        $Files.Count | Should -Be 3
        $Files[0] | Should -Be $SavedConfigFile
        $Files[1] | Should -Be (Join-Path (Split-Path -Parent (Get-Command Get-ConfigFile).ScriptBlock.File) "config.env")
        $Files[2] | Should -Be (Join-Path $TestDrive "config.env")
    }

    It "uses the folder of the EXE if there is no script folder" {
        #A script block without a file has no $PSScriptRoot, like the compiled EXE
        $InExe = [scriptblock]::Create((Get-Command Get-ConfigFile).Definition)
        $ExeFolder = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
        @(& $InExe)[1] | Should -Be (Join-Path $ExeFolder "config.env")
    }
}

Describe "Read-ConnectionSettings" {
    BeforeEach {
        $First = Join-Path $TestDrive "first.env"
        $Second = Join-Path $TestDrive "second.env"
        Remove-Item $First, $Second -ErrorAction SilentlyContinue
        Mock Get-ConfigFile { $First, $Second }
    }

    It "returns empty settings without a source if there is no file" {
        $Settings = Read-ConnectionSettings
        $Settings.TenantId | Should -BeExactly ""
        $Settings.RedirectUri | Should -BeExactly $DefaultRedirectUri
        $Settings.Source | Should -BeNullOrEmpty
    }

    It "reads the first file that exists" {
        Set-Content $Second "tenant_id=second`nclient_id=c2"
        (Read-ConnectionSettings).TenantId | Should -Be "second"

        Set-Content $First "tenant_id=first`nclient_id=c1`nredirect_uri=http://localhost"
        $Settings = Read-ConnectionSettings
        $Settings.TenantId | Should -Be "first"
        $Settings.ClientId | Should -Be "c1"
        $Settings.RedirectUri | Should -Be "http://localhost"
        $Settings.Source | Should -Be $First
    }

    It "accepts an empty file" {
        New-Item $First -ItemType File | Out-Null
        $Settings = Read-ConnectionSettings
        $Settings.TenantId | Should -BeExactly ""
        $Settings.Source | Should -Be $First
    }

    It "names the file if it cannot be read" {
        Set-Content $First "this is not a setting"
        { Read-ConnectionSettings } | Should -Throw "The configuration file could not be read:*first.env*"
    }
}

Describe "Save-ConnectionSettings" {
    It "creates the folder and writes a file that can be read again" {
        Remove-Item (Split-Path -Parent $SavedConfigFile) -Recurse -ErrorAction SilentlyContinue
        Save-ConnectionSettings (New-ConnectionSettings "tenant" "client" "http://localhost")

        [System.IO.File]::ReadAllLines($SavedConfigFile) | Should -Be "tenant_id=tenant", "client_id=client", "redirect_uri=http://localhost"
        $Settings = Read-ConnectionSettings
        $Settings.TenantId | Should -Be "tenant"
        $Settings.ClientId | Should -Be "client"
        $Settings.RedirectUri | Should -Be "http://localhost"
        $Settings.Source | Should -Be $SavedConfigFile
    }
}

Describe "Test-ConnectionSettings" {
    BeforeAll {
        $Guid = "01234567-89ab-cdef-0123-456789abcdef"
    }

    It "accepts tenant <_>" -ForEach "01234567-89ab-cdef-0123-456789abcdef", "contoso.onmicrosoft.com", "contoso.com" {
        (Test-ConnectionSettings (New-ConnectionSettings $_ $Guid)).Count | Should -Be 0
    }

    It "rejects tenant <_>" -ForEach "contoso", "01234567-89ab", "contoso .com" {
        $Errors = Test-ConnectionSettings (New-ConnectionSettings $_ $Guid)
        @($Errors.Keys) | Should -Be "TenantId"
        $Errors.TenantId | Should -BeLike "This is not a tenant ID.*"
    }

    It "rejects client ID <_>" -ForEach "contoso.com", "01234567" {
        $Errors = Test-ConnectionSettings (New-ConnectionSettings $Guid $_)
        @($Errors.Keys) | Should -Be "ClientId"
        $Errors.ClientId | Should -BeLike "This is not a client ID.*"
    }

    It "accepts redirect URI <_>" -ForEach "http://localhost", "https://login.microsoftonline.com/common/oauth2/nativeclient", "msal01234567://auth" {
        (Test-ConnectionSettings (New-ConnectionSettings $Guid $Guid $_)).Count | Should -Be 0
    }

    It "rejects redirect URI <_>" -ForEach "localhost", "http://", "http://local host" {
        @((Test-ConnectionSettings (New-ConnectionSettings $Guid $Guid $_)).Keys) | Should -Be "RedirectUri"
    }

    It "accepts empty values, and a tenant without a client ID" {
        (Test-ConnectionSettings (New-ConnectionSettings)).Count | Should -Be 0
        (Test-ConnectionSettings (New-ConnectionSettings "contoso.com")).Count | Should -Be 0
    }

    It "reports all missing values of an own Entra app" {
        $Errors = Test-ConnectionSettings ([pscustomobject]@{ TenantId = ""; ClientId = $Guid; RedirectUri = "" })
        $Errors.Count | Should -Be 2
        $Errors.TenantId | Should -Be "Enter the tenant ID of your Entra app."
    }
}
