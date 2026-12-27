BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Connection" {
    BeforeAll {
        $Guid = "01234567-89ab-cdef-0123-456789abcdef"
    }

    BeforeEach {
        $FakeSignIn.Warning = ""
        $FakeSignIn.Minutes = 60
        $FakeSignIn.Account = "admin@contoso.com"
        $FakeSignIn.Calls = @()
        $Saved = New-ConnectionSettings "contoso.com" $Guid
        Mock Read-ConnectionSettings { $Saved }
        Mock Start-BackgroundTask {}
        Mock Clear-MsalTokenCache {}
    }

    AfterEach {
        $Script:Connection = $null
        $Global:AccessToken = $Global:AuthenticationHeader = $Global:AccessTokenTenantID = $null
    }

    Describe "Test-IntuneConnection" {
        It "returns <Expected> if the token is valid for <Valid> minutes and <Needed> are needed" -ForEach @(
            @{ Valid = 60; Needed = 0; Expected = $true }
            @{ Valid = 15; Needed = 20; Expected = $false }
            @{ Valid = -1; Needed = 0; Expected = $false }
        ) {
            $Script:Connection = @{ ExpiresOn = [datetime]::UtcNow.AddMinutes($Valid) }
            Test-IntuneConnection $Needed | Should -Be $Expected
        }

        It "returns false without a sign-in" {
            $Script:Connection = $null
            Test-IntuneConnection | Should -BeFalse
        }
    }

    Describe "Show-ConnectionStatus" {
        It "offers the sign-in without any settings" {
            $Saved = New-ConnectionSettings
            Invoke-WithWizard -SignedOut {
                $AccountText.Text | Should -Be "Not signed in"
                $NextButton.Content | Should -Be "Sign in"
                $SignInText.Text | Should -BeLike "*Microsoft Graph Command Line Tools*"
            }
        }

        It "shows that the settings are incomplete" {
            $Saved = New-ConnectionSettings "" $Guid
            Invoke-WithWizard -SignedOut {
                $AccountText.Text | Should -Be "Settings incomplete"
                $NextButton.Content | Should -Be "Check settings"
                $SignInMenuItem.Visibility | Should -Be "Collapsed"
                $SignOutMenuItem.Visibility | Should -Be "Collapsed"
                $SettingsMenuItem.Visibility | Should -Be "Visible"
            }
        }

        It "shows that nobody is signed in, the account, or that the sign-in has expired" {
            Invoke-WithWizard -SignedOut {
                $AccountText.Text | Should -Be "Not signed in"
                $SignInMenuItem.Visibility | Should -Be "Visible"
                Connect-Intune | Should -BeTrue
                $AccountText.Text | Should -Be "admin@contoso.com"
                $SignInMenuItem.Visibility | Should -Be "Collapsed"
                $SwitchAccountMenuItem.Visibility | Should -Be "Visible"
                $SignOutMenuItem.Visibility | Should -Be "Visible"
                $Script:Connection.ExpiresOn = [datetime]::UtcNow.AddMinutes(-1)
                Show-ConnectionStatus
                $AccountText.Text | Should -Be "Sign-in expired"
                $SignInMenuItem.Visibility | Should -Be "Visible"
            }
        }
    }

    Describe "Connect-Intune" {
        It "signs in with the settings, then renews the token without asking" {
            Invoke-WithWizard -SignedOut {
                Connect-Intune | Should -BeTrue
                Connect-Intune | Should -BeTrue
            }
            $FakeSignIn.Calls.Count | Should -Be 2
            $FakeSignIn.Calls[0].TenantID | Should -Be "contoso.com"
            $FakeSignIn.Calls[0].Refresh | Should -BeFalse
            $FakeSignIn.Calls[1].Refresh | Should -BeTrue
        }

        It "asks for the account when switching, and keeps the old one if the user cancels" {
            Invoke-WithWizard {
                Connect-Intune | Out-Null
                $FakeSignIn.Warning = "User canceled authentication."
                Connect-Intune -DifferentAccount | Should -BeFalse
                $AccountText.Text | Should -Be "admin@contoso.com"
                $FakeSignIn.Warning = ""
                $FakeSignIn.Account = "other@contoso.com"
                Connect-Intune -DifferentAccount | Should -BeTrue
                $AccountText.Text | Should -Be "other@contoso.com"
            }
            $FakeSignIn.Calls[-1].Interactive | Should -BeTrue
            Should -Invoke Clear-MsalTokenCache -Times 2 -Exactly
        }

        It "keeps the reason for the caller" {
            Invoke-WithWizard {
                $FakeSignIn.Warning = "No network"
                Connect-Intune -Quiet | Should -BeFalse
                $SignInError | Should -Be "No network"
            }
        }
    }

    Describe "Test-OwnEntraApp" {
        It "returns <Expected> for client ID '<ClientId>'" -ForEach @(
            @{ ClientId = ""; Expected = $false }
            @{ ClientId = "01234567-89ab-cdef-0123-456789abcdef"; Expected = $true }
        ) {
            $Script:ConnectionSettings = New-ConnectionSettings "contoso.com" $ClientId
            Test-OwnEntraApp | Should -Be $Expected
        }
    }

    Describe "Connect-Intune without an own Entra app" {
        BeforeEach {
            $Saved = New-ConnectionSettings
            Mock Connect-MicrosoftGraph {
                $Global:AccessToken = [pscustomobject]@{ Account = [pscustomobject]@{ Username = "admin@contoso.com" } }
                $Global:AccessTokenTenantID = "contoso-id"
                @{ ExpiresOn = [datetime]::UtcNow.AddHours(1) }
            }
        }

        It "asks for the account first, then renews with the same account, and asks again when switching" {
            Invoke-WithWizard -SignedOut {
                Connect-Intune | Should -BeTrue
                Should -Invoke Connect-MicrosoftGraph -Times 1 -Exactly -ParameterFilter { !$TenantId -and !$Account }
                Connect-Intune | Should -BeTrue
                Should -Invoke Connect-MicrosoftGraph -Times 1 -Exactly -ParameterFilter { $TenantId -eq "contoso-id" -and $Account -eq "admin@contoso.com" }
                Connect-Intune -DifferentAccount | Should -BeTrue
                Should -Invoke Connect-MicrosoftGraph -Times 2 -Exactly -ParameterFilter { !$Account }
            }
            $FakeSignIn.Calls.Count | Should -Be 0
        }

        It "keeps the reason and does not try the Intune module if it fails" {
            Mock Connect-MicrosoftGraph { throw "Admin approval required" }
            Invoke-WithWizard -SignedOut {
                Connect-Intune -Quiet | Should -BeFalse
                $SignInError | Should -Be "Admin approval required"
            }
            $FakeSignIn.Calls.Count | Should -Be 0
        }
    }

    Describe "Connect-MicrosoftGraph" {
        BeforeEach {
            $Started = @{}
            $Written = [pscustomobject]@{
                Error     = ""
                Account   = "admin@contoso.com"
                TenantId  = "contoso-id"
                ExpiresOn = [datetime]::UtcNow.AddHours(1)
                Token     = ConvertTo-SecureString "secret" -AsPlainText -Force
            }
            Mock Start-Process {
                $Started.File = [regex]::Match("$ArgumentList", '-File "(.+)"').Groups[1].Value
                $Started.Script = Get-Content -LiteralPath $Started.File -Raw
                [pscustomobject]@{ Id = 1 }
            }
            Mock Wait-SignInProcess {
                if ($Written) {
                    $Written | Export-Clixml (Join-Path (Split-Path -Parent $Started.File) "Result.xml")
                }
            }
        }

        It "passes the token to the Intune module and removes the files" {
            $Header = Connect-MicrosoftGraph "contoso.com" "o'neil@contoso.com"
            $Header.Authorization | Should -Be "Bearer secret"
            $Global:AuthenticationHeader.Authorization | Should -Be "Bearer secret"
            $Global:AccessToken.Account.Username | Should -Be "admin@contoso.com"
            $Global:AccessToken.ExpiresOn.ToUniversalTime().UtcDateTime | Should -BeGreaterThan ([datetime]::UtcNow.AddMinutes(50))
            $Global:AccessTokenTenantID | Should -Be "contoso-id"
            $Started.Script | Should -BeLike "*'$GraphModuleVersion' 'DeviceManagementApps.ReadWrite.All' 'contoso.com' 'o''neil@contoso.com'"
            { [scriptblock]::Create($Started.Script) } | Should -Not -Throw
            Split-Path -Parent $Started.File | Should -Not -Exist
            $Script:SignInProcess | Should -BeNullOrEmpty
        }

        It "throws the error of the sign-in" {
            $Written.Error = "Admin approval required"
            { Connect-MicrosoftGraph } | Should -Throw "Admin approval required"
            $Global:AuthenticationHeader | Should -BeNullOrEmpty
        }

        It "throws if the process ends without a result" {
            $Written = $null
            { Connect-MicrosoftGraph } | Should -Throw "The sign-in was canceled."
            Split-Path -Parent $Started.File | Should -Not -Exist
        }
    }

    Describe "Get-MicrosoftGraphToken" {
        It "locks the given window, returns the token and does not change the sign-in of the wizard" {
            $Started = @{}
            Mock Start-Process {
                $Started.File = [regex]::Match("$ArgumentList", '-File "(.+)"').Groups[1].Value
                $Started.Script = Get-Content -LiteralPath $Started.File -Raw
                [pscustomobject]@{ Id = 1 }
            }
            Mock Wait-SignInProcess {
                [pscustomobject]@{ Error = ""; Account = "admin@contoso.com" } | Export-Clixml (Join-Path (Split-Path -Parent $Started.File) "Result.xml")
            }
            (Get-MicrosoftGraphToken "Application.Read.All Directory.Read.All" "" "" "dialog").Account | Should -Be "admin@contoso.com"
            $Started.Script | Should -BeLike "*'$GraphModuleVersion' 'Application.Read.All Directory.Read.All' '' ''"
            Should -Invoke Wait-SignInProcess -Times 1 -Exactly -ParameterFilter { $Window -eq "dialog" }
            $Global:AuthenticationHeader | Should -BeNullOrEmpty
        }
    }

    Describe "Wait-SignInProcess" {
        It "locks the window until the process ends" {
            Invoke-WithWizard {
                $Script:Locked = $null
                $Script:SignInProcess = [pscustomobject]@{ Waits = 0 }
                $SignInProcess | Add-Member ScriptMethod WaitForExit {
                    $Script:Locked = !$WingetIntunePackagerForm.Content.IsEnabled
                    $this.Waits++
                    $this.Waits -gt 2
                }
                try {
                    Wait-SignInProcess $WingetIntunePackagerForm
                    $SignInProcess.Waits | Should -Be 3
                    $Locked | Should -BeTrue
                    $WingetIntunePackagerForm.Content.IsEnabled | Should -BeTrue
                }
                finally {
                    $Script:SignInProcess = $null
                }
            }
        }
    }

    Describe "Stop-SignInProcess" {
        It "ends the running process when the window closes" {
            $Fake = [pscustomobject]@{ HasExited = $false; Killed = $false }
            $Fake | Add-Member ScriptMethod Kill { $this.Killed = $true }
            try {
                Invoke-WithWizard { $Script:SignInProcess = $Fake }
                $Fake.Killed | Should -BeTrue
            }
            finally {
                $Script:SignInProcess = $null
            }
        }
    }

    Describe "Get-GraphToken" {
        BeforeAll {
            #Functions of Microsoft's module, which is not installed for the tests
            function Connect-MgGraph { param ($Scopes, $TenantId, $ContextScope, [switch]$NoWelcome, $LoginHint) }
            function Get-MgContext {}
            function Invoke-MgGraphRequest { param ($Uri, $OutputType, [switch]$SkipHttpErrorCheck) }
        }

        BeforeEach {
            $OldModulePath = $env:PSModulePath
            $ResultFile = Join-Path $TestDrive "Result.xml"
            Remove-Item $ResultFile -ErrorAction SilentlyContinue
            $Expiry = [datetimeoffset]::UtcNow.AddHours(1).ToUnixTimeSeconds()
            $Payload = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("{""exp"":$Expiry}")).TrimEnd("=").Replace("+", "-").Replace("/", "_")
            $Installed = [pscustomobject]@{ Version = [version]"2.42.0" }
            Mock Get-Module { $Installed }
            Mock Install-PackageProvider {}
            Mock New-Item {}
            #The module PowerShellGet does not see $ErrorActionPreference, so an error only stops with -ErrorAction
            Mock Save-Module {}
            Mock Import-Module {}
            Mock Connect-MgGraph {}
            Mock Get-MgContext { [pscustomobject]@{ Account = "admin@contoso.com"; TenantId = "contoso-id" } }
            Mock Invoke-MgGraphRequest {
                [pscustomobject]@{ RequestMessage = [pscustomobject]@{ Headers = [pscustomobject]@{ Authorization = [pscustomobject]@{ Parameter = "header.$Payload.signature" } } } }
            }
            #The real file belongs to the user who runs the tests
            Mock Test-Path { $false } -ParameterFilter { $LiteralPath -like "*mg.authrecord.json" }
            Mock Remove-Item {} -ParameterFilter { $LiteralPath -like "*mg.authrecord.json" }
        }

        AfterEach {
            $env:PSModulePath = $OldModulePath
        }

        It "signs in to any organization and saves the encrypted token" {
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All" "" ""
            $Result = Import-Clixml $ResultFile
            $Result.Error | Should -BeNullOrEmpty
            $Result.Account | Should -Be "admin@contoso.com"
            $Result.TenantId | Should -Be "contoso-id"
            $Result.ExpiresOn | Should -Be ([datetimeoffset]::FromUnixTimeSeconds($Expiry).UtcDateTime)
            (New-Object System.Net.NetworkCredential "", $Result.Token).Password | Should -Be "header.$Payload.signature"
            Get-Content $ResultFile -Raw | Should -Not -BeLike "*$Payload*"
            Should -Invoke Save-Module -Times 0
            Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter {
                $TenantId -eq "organizations" -and !$LoginHint -and $ContextScope -eq "Process" -and $Scopes -eq "DeviceManagementApps.ReadWrite.All"
            }
        }

        It "requests several permissions" {
            Get-GraphToken $ResultFile "2.39.0" "Application.Read.All Directory.Read.All"
            Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter { @($Scopes).Count -eq 2 -and $Scopes[1] -eq "Directory.Read.All" }
        }

        It "uses the tenant and the account" {
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All" "contoso.com" "admin@contoso.com"
            Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter { $TenantId -eq "contoso.com" -and $LoginHint -eq "admin@contoso.com" }
        }

        It "installs the module in the folder of the tool if it is missing or too old" {
            $Installed.Version = [version]"2.30.0"
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All"
            $Folder = Join-Path ([Environment]::GetFolderPath("LocalApplicationData")) "WingetIntunePackager\Modules"
            #PowerShell 7 can add its own folders in front. The app itself always uses Windows PowerShell here
            $env:PSModulePath.Split(";") | Should -Contain $Folder
            Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter { $MinimumVersion -eq "2.39.0" -and $Path -eq $Folder -and $ErrorAction -eq "Stop" }
        }

        It "saves the reason if the module cannot be installed, and does not sign in" {
            $Installed.Version = [version]"2.30.0"
            Mock Save-Module { throw "Access denied" }
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All"
            (Import-Clixml $ResultFile).Error | Should -BeLike "The module Microsoft.Graph.Authentication could not be installed in *Modules.`nAccess denied"
            Should -Invoke Connect-MgGraph -Times 0
        }

        It "saves the reason if the sign-in fails" {
            Mock Connect-MgGraph { throw "User canceled authentication." }
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All"
            (Import-Clixml $ResultFile).Error | Should -Be "User canceled authentication."
        }

        It "reports a missing token" {
            Mock Invoke-MgGraphRequest {}
            Get-GraphToken $ResultFile "2.39.0" "DeviceManagementApps.ReadWrite.All"
            (Import-Clixml $ResultFile).Error | Should -Be "The Microsoft Graph module did not return a token."
        }
    }

    Describe "Disconnect-Intune" {
        It "forgets the account and asks for it next time" {
            Invoke-WithWizard {
                Connect-Intune | Out-Null
                Invoke-Click $SignOutMenuItem
                $AccountText.Text | Should -Be "Not signed in"
                $Wizard.Page | Should -Be "SignIn"
                $Global:AccessToken | Should -BeNullOrEmpty
                $Global:AuthenticationHeader | Should -BeNullOrEmpty
                Connect-Intune | Out-Null
            }
            Should -Invoke Clear-MsalTokenCache -Times 1 -Exactly
            $FakeSignIn.Calls[-1].Interactive | Should -BeTrue
        }
    }

    Describe "Test-ConnectionSetup" {
        It "needs complete settings without an error" {
            $Script:ConnectionSettingsError = $null
            $Script:ConnectionSettings = $Saved
            Test-ConnectionSetup | Should -BeTrue
            $Script:ConnectionSettingsError = "Broken file"
            Test-ConnectionSetup | Should -BeFalse
            $Script:ConnectionSettingsError = $null
            $Script:ConnectionSettings = New-ConnectionSettings "" $Guid
            Test-ConnectionSetup | Should -BeFalse
            #Without an own Entra app, no settings are needed
            $Script:ConnectionSettings = New-ConnectionSettings
            Test-ConnectionSetup | Should -BeTrue
        }
    }

    Describe "Edit-ConnectionSettings" {
        It "signs out if a value has changed: <Changed>" -ForEach @(
            @{ Tenant = "contoso.com"; Changed = $false }
            @{ Tenant = "fabrikam.com"; Changed = $true }
        ) {
            Mock Show-ConnectionSettings { New-ConnectionSettings $Tenant $Guid }
            Invoke-WithWizard {
                Connect-Intune | Out-Null
                Edit-ConnectionSettings
                Test-IntuneConnection | Should -Be (!$Changed)
                $ConnectionSettings.TenantId | Should -Be $Tenant
            }
        }

        It "changes nothing if the user cancels" {
            Mock Show-ConnectionSettings {}
            Invoke-WithWizard {
                Edit-ConnectionSettings
                $ConnectionSettings.TenantId | Should -Be "contoso.com"
            }
        }
    }

    Describe "Get-IntuneToken" {
        It "returns the token of the Intune module" {
            $Global:AccessToken = "token"
            $Global:AccessTokenTenantID = "contoso.com"
            $Token = Get-IntuneToken
            $Token.AccessToken | Should -Be "token"
            $Token.AccessTokenTenantID | Should -Be "contoso.com"
        }
    }

    Describe "Set-IntuneToken" {
        It "sets the global variables of the Intune module" {
            Set-IntuneToken @{ AccessToken = "new"; AuthenticationHeader = @{ ExpiresOn = 1 } }
            $Global:AccessToken | Should -Be "new"
            $Global:AuthenticationHeader.ExpiresOn | Should -Be 1
        }
    }
}
