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
        It "shows that the connection is not set up" {
            $Saved = New-ConnectionSettings
            Invoke-WithWizard -SignedOut {
                $AccountText.Text | Should -Be "Not set up"
                $NextButton.Content | Should -Be "Set up connection"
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
            $Script:ConnectionSettings = New-ConnectionSettings
            Test-ConnectionSetup | Should -BeFalse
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
