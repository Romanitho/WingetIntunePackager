BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Show-ConnectionSettings" {
    BeforeAll {
        $Guid = "01234567-89ab-cdef-0123-456789abcdef"
    }

    BeforeEach {
        Mock Save-ConnectionSettings {}
        $Settings = New-ConnectionSettings "contoso.com" $Guid "http://localhost"
        $Returned = @{}
    }

    It "shows the current values and returns nothing if the user cancels" {
        Invoke-WithDialog { $Returned.Value = Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            $Dialog.FindName("TenantIdBox").Text | Should -Be "contoso.com"
            $Dialog.FindName("ClientIdBox").Text | Should -Be $Guid
            $Dialog.FindName("RedirectUriBox").Text | Should -Be "http://localhost"
            $Dialog.FindName("MessageBorder").Visibility | Should -Be "Collapsed"
            $Dialog.FindName("CancelButton").IsCancel | Should -BeTrue
        }
        $Returned.Value | Should -BeNullOrEmpty
        Should -Invoke Save-ConnectionSettings -Times 0
    }

    It "shows a message of type <_>" -ForEach "Info", "Warning", "Error" {
        $Type = $_
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings "Hello" $Type } {
            param ($Dialog)
            $Dialog.FindName("MessageText").Text | Should -Be "Hello"
            $Dialog.FindName("MessageBorder").Visibility | Should -Be "Visible"
        }
    }

    It "saves and returns the trimmed values" {
        Invoke-WithDialog { $Returned.Value = Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            $Dialog.FindName("TenantIdBox").Text = " fabrikam.com "
            Invoke-Click $Dialog.FindName("SaveButton")
        }
        $Returned.Value.TenantId | Should -BeExactly "fabrikam.com"
        $Returned.Value.ClientId | Should -BeExactly $Guid
        Should -Invoke Save-ConnectionSettings -Times 1 -Exactly -ParameterFilter { $Settings.TenantId -ceq "fabrikam.com" }
    }

    It "marks invalid values until they change and does not save them" {
        Invoke-WithDialog { $Returned.Value = Show-ConnectionSettings $null (New-ConnectionSettings "" "client") } {
            param ($Dialog)
            $Dialog.FindName("RedirectUriBox").Text = ""
            Invoke-Click $Dialog.FindName("SaveButton")
            foreach ($Field in "TenantId", "ClientId", "RedirectUri") {
                $Dialog.FindName("${Field}Error").Visibility | Should -Be "Visible"
                $Dialog.FindName("${Field}Error").Text | Should -Not -BeNullOrEmpty
            }
            $Dialog.FindName("TenantIdBox").Text = "c"
            $Dialog.FindName("TenantIdError").Visibility | Should -Be "Collapsed"
            $Dialog.FindName("ClientIdError").Visibility | Should -Be "Visible"
        }
        $Returned.Value | Should -BeNullOrEmpty
        Should -Invoke Save-ConnectionSettings -Times 0
    }

    It "saves empty values to sign in without an own Entra app" {
        Invoke-WithDialog { $Returned.Value = Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            $Dialog.FindName("TenantIdBox").Text = ""
            $Dialog.FindName("ClientIdBox").Text = ""
            Invoke-Click $Dialog.FindName("SaveButton")
        }
        $Returned.Value.ClientId | Should -BeExactly ""
        Should -Invoke Save-ConnectionSettings -Times 1 -Exactly
    }

    It "stays open and shows the reason if saving fails" {
        Mock Save-ConnectionSettings { throw "Access denied" }
        Invoke-WithDialog { $Returned.Value = Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("SaveButton")
            $Dialog.IsVisible | Should -BeTrue
            $Dialog.FindName("MessageText").Text | Should -Be "The settings could not be saved:`nAccess denied"
        }
        $Returned.Value | Should -BeNullOrEmpty
    }

    It "reloads config.env" {
        Mock Read-ConnectionSettings {
            New-ConnectionSettings "reloaded.com" "client" | Add-Member -NotePropertyName Source -NotePropertyValue "C:\config.env" -PassThru
        }
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("ReloadButton")
            $Dialog.FindName("TenantIdBox").Text | Should -Be "reloaded.com"
            $Dialog.FindName("MessageText").Text | Should -BeLike "Values reloaded from C:\config.env.*"
        }
    }

    It "keeps the entries if there is no config.env" {
        Mock Read-ConnectionSettings { New-ConnectionSettings }
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("ReloadButton")
            $Dialog.FindName("TenantIdBox").Text | Should -Be "contoso.com"
            $Dialog.FindName("MessageText").Text | Should -BeLike "No config.env was found.*"
        }
    }

    It "keeps the entries if config.env cannot be read" {
        Mock Read-ConnectionSettings { throw "Broken file" }
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("ReloadButton")
            $Dialog.FindName("TenantIdBox").Text | Should -Be "contoso.com"
            $Dialog.FindName("MessageText").Text | Should -BeLike "Broken file*"
        }
    }

    It "restores the default redirect URI and opens the help page" {
        Mock Open-Url {}
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("DefaultUriLink")
            $Dialog.FindName("RedirectUriBox").Text | Should -Be $DefaultRedirectUri
            Invoke-Click $Dialog.FindName("TenantHelpLink")
        }
        Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -like "https://learn.microsoft.com/*" }
    }

    It "fills in the <Kind> Entra app and saves nothing yet" -ForEach @(
        @{ Kind = "created"; IsNew = $true; IsApproved = $false; Text = "The app My app was created*approval page below." }
        @{ Kind = "selected"; IsNew = $false; IsApproved = $true; Text = "You selected the app My app. Select Save, then sign in." }
    ) {
        $App = [pscustomobject]@{ Name = "My app"; TenantId = "tenant-id"; ClientId = $Guid; RedirectUri = $DefaultRedirectUri; IsNew = $IsNew; IsApproved = $IsApproved }
        Mock Show-EntraAppSelection { $App }
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("EntraAppButton")
            $Dialog.FindName("TenantIdBox").Text | Should -Be "tenant-id"
            $Dialog.FindName("ClientIdBox").Text | Should -Be $Guid
            $Dialog.FindName("RedirectUriBox").Text | Should -Be $DefaultRedirectUri
            $Dialog.FindName("MessageText").Text | Should -BeLike $Text
        }
        Should -Invoke Show-EntraAppSelection -Times 1 -Exactly -ParameterFilter { $TenantId -eq "contoso.com" }
        Should -Invoke Save-ConnectionSettings -Times 0
    }

    It "keeps the entries if no Entra app is selected, and ignores an invalid tenant ID" {
        Mock Show-EntraAppSelection {}
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            $Dialog.FindName("TenantIdBox").Text = "not valid"
            Invoke-Click $Dialog.FindName("EntraAppButton")
            $Dialog.FindName("TenantIdBox").Text | Should -Be "not valid"
            $Dialog.FindName("ClientIdBox").Text | Should -Be $Guid
        }
        Should -Invoke Show-EntraAppSelection -Times 1 -Exactly -ParameterFilter { $TenantId -eq "" }
    }

    It "offers the approval page only for a complete own Entra app" {
        Mock Open-Url {}
        Mock Set-Clipboard {}
        Invoke-WithDialog { Show-ConnectionSettings $null $Settings } {
            param ($Dialog)
            $Dialog.FindName("ApprovalText").Visibility | Should -Be "Visible"
            Invoke-Click $Dialog.FindName("ApprovalLink")
            Invoke-Click $Dialog.FindName("CopyApprovalLink")
            $Dialog.FindName("MessageText").Text | Should -BeLike "*copied*"
            $Dialog.FindName("ClientIdBox").Text = ""
            $Dialog.FindName("ApprovalText").Visibility | Should -Be "Collapsed"
        }
        $Url = Get-ApprovalUrl $Settings
        Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -like "https://login.microsoftonline.com/contoso.com/*$Guid*" }
        Should -Invoke Set-Clipboard -Times 1 -Exactly -ParameterFilter { "$Value" -eq $Url }
    }
}
