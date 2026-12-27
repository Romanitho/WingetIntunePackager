BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"

    #An app registration as Microsoft Graph returns it. It is suitable unless a parameter changes it
    function New-TestApp ($Name = "App", $Audience = "AzureADMyOrg", $RedirectUris = @($DefaultRedirectUri), $PermissionId = $IntunePermissionId, $Type = "Scope") {
        [pscustomobject]@{
            appId                  = "id-$Name"
            displayName            = $Name
            signInAudience         = $Audience
            publicClient           = [pscustomobject]@{ redirectUris = $RedirectUris }
            requiredResourceAccess = @([pscustomobject]@{
                    resourceAppId  = "00000003-0000-0000-c000-000000000000"
                    resourceAccess = @([pscustomobject]@{ id = $PermissionId; type = $Type })
                })
        }
    }
    $Token = ConvertTo-SecureString "secret" -AsPlainText -Force
}

Describe "Get-ApprovalUrl" {
    It "contains the encoded values of the app" {
        Get-ApprovalUrl (New-ConnectionSettings "contoso.com" "client" "http://localhost") | Should -BeExactly (
            "https://login.microsoftonline.com/contoso.com/v2.0/adminconsent?client_id=client" +
            "&scope=https%3A%2F%2Fgraph.microsoft.com%2F.default&redirect_uri=http%3A%2F%2Flocalhost")
    }
}

Describe "Invoke-EntraRequest" {
    It "reads from Microsoft Graph" {
        Mock Invoke-RestMethod { "answer" }
        Invoke-EntraRequest $Token "applications" | Should -Be "answer"
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq "https://graph.microsoft.com/v1.0/applications" -and $Headers.Authorization -eq "Bearer secret" -and !$Body
        }
    }

    It "sends the body as UTF-8 and accepts a full address" {
        Mock Invoke-RestMethod {}
        $Name = "B$([char]0xFC)ro"
        Invoke-EntraRequest $Token "https://graph.microsoft.com/v1.0/next" @{ displayName = $Name }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq "https://graph.microsoft.com/v1.0/next" -and $Method -eq "Post" -and
            ([System.Text.Encoding]::UTF8.GetString($Body) | ConvertFrom-Json).displayName -ceq $Name
        }
    }

    It "throws the message from Entra" {
        Mock Invoke-RestMethod {
            $Record = New-Object System.Management.Automation.ErrorRecord (New-Object System.Exception "403"), "Test", "NotSpecified", $null
            $Record.ErrorDetails = New-Object System.Management.Automation.ErrorDetails '{"error":{"code":"Denied","message":"Insufficient privileges"}}'
            throw $Record
        }
        { Invoke-EntraRequest $Token "applications" } | Should -Throw "Insufficient privileges"
    }

    It "throws the original error if there is no answer" {
        Mock Invoke-RestMethod { throw "No network" }
        { Invoke-EntraRequest $Token "applications" } | Should -Throw "No network"
    }
}

Describe "Test-EntraApp" {
    It "accepts a suitable app with redirect URI <_>" -ForEach "https://login.microsoftonline.com/common/oauth2/nativeclient", "http://localhost" {
        Test-EntraApp (New-TestApp -RedirectUris @("https://other", $_)) | Should -BeNullOrEmpty
    }

    It "names what is missing: <Expected>" -ForEach @(
        @{ Change = @{ Audience = "AzureADMultipleOrgs" }; Expected = "*single tenant*" }
        @{ Change = @{ RedirectUris = @() }; Expected = "*redirect URI*missing*" }
        @{ Change = @{ PermissionId = "other" }; Expected = "*permission DeviceManagementApps.ReadWrite.All is missing*" }
        @{ Change = @{ Type = "Role" }; Expected = "*delegated permission*" }
    ) {
        $Missing = @(Test-EntraApp (New-TestApp @Change))
        $Missing.Count | Should -Be 1
        $Missing[0] | Should -BeLike $Expected
    }

    It "reports everything for an app without settings" {
        @(Test-EntraApp ([pscustomobject]@{ displayName = "Empty" })).Count | Should -Be 3
    }
}

Describe "Get-EntraApp" {
    BeforeEach {
        $Scope = "User.Read DeviceManagementApps.ReadWrite.All"
        $Enabled = $true
        Mock Invoke-EntraRequest { throw "Unexpected request $Uri" }
        Mock Invoke-EntraRequest {
            [pscustomobject]@{ value = @((New-TestApp "Unrelated" "AzureADMultipleOrgs" @()), (New-TestApp "Almost" -RedirectUris @())); '@odata.nextLink' = "https://next" }
        } -ParameterFilter { $Uri -like "applications*" }
        Mock Invoke-EntraRequest {
            [pscustomobject]@{ value = @((New-TestApp "New" -RedirectUris "http://localhost"), (New-TestApp "Ready")) }
        } -ParameterFilter { $Uri -eq "https://next" }
        Mock Invoke-EntraRequest { [pscustomobject]@{ value = @() } } -ParameterFilter { $Uri -like "servicePrincipals*id-New*" }
        Mock Invoke-EntraRequest { [pscustomobject]@{ value = @([pscustomobject]@{ id = "principal"; accountEnabled = $Enabled }) } } -ParameterFilter { $Uri -like "servicePrincipals*id-Ready*" }
        Mock Invoke-EntraRequest { [pscustomobject]@{ value = @([pscustomobject]@{ consentType = "AllPrincipals"; scope = $Scope }) } } -ParameterFilter { $Uri -like "oauth2PermissionGrants*principal*" }
    }

    It "lists suitable apps from all pages first, then apps that need one change" {
        $Apps = @(Get-EntraApp $Token)
        $Apps.Name | Should -Be "Ready", "New", "Almost"
        $Apps.IsSuitable | Should -Be $true, $true, $false
        $Apps.IsApproved | Should -Be $true, $false, $false
        $Apps[0].RedirectUri | Should -Be $DefaultRedirectUri
        $Apps[1].RedirectUri | Should -Be "http://localhost"
        $Apps[1].Status | Should -BeLike "*still has to approve*"
        $Apps[2].Status | Should -BeLike "*redirect URI*"
    }

    It "does not accept the approval of another permission" {
        $Scope = "DeviceManagementApps.Read.All"
        (Get-EntraApp $Token | Where-Object { $_.Name -eq "Ready" }).IsApproved | Should -BeFalse
    }

    It "does not offer an app that is turned off" {
        $Enabled = $false
        $App = Get-EntraApp $Token | Where-Object { $_.Name -eq "Ready" }
        $App.IsSuitable | Should -BeFalse
        $App.Status | Should -BeLike "*turned off*"
    }

    It "still offers the app if the approval cannot be checked" {
        Mock Invoke-EntraRequest { throw "Denied" } -ParameterFilter { $Uri -like "oauth2PermissionGrants*" }
        $App = Get-EntraApp $Token | Where-Object { $_.Name -eq "Ready" }
        $App.IsSuitable | Should -BeTrue
        $App.Status | Should -BeLike "*could not check*"
    }

    It "throws if the apps cannot be read" {
        Mock Invoke-EntraRequest { throw "Denied" } -ParameterFilter { $Uri -like "applications*" }
        { Get-EntraApp $Token } | Should -Throw "Denied"
    }
}

Describe "New-EntraApp" {
    BeforeEach {
        $Existing = @()
        $Sent = @{}
        Mock Invoke-EntraRequest { [pscustomobject]@{ value = $Existing } } -ParameterFilter { !$Body }
        Mock Invoke-EntraRequest { $Sent.App = $Body; [pscustomobject]@{ appId = "new-id" } } -ParameterFilter { $Body }
    }

    It "creates an app that the tool itself accepts, without a secret" {
        $App = New-EntraApp $Token "O'Neil & Co"
        $App.ClientId | Should -Be "new-id"
        $App.IsDuplicate | Should -BeFalse
        $Sent.App.displayName | Should -Be "O'Neil & Co"
        $Sent.App.Keys | Should -Not -Contain "passwordCredentials"
        Test-EntraApp ($Sent.App | ConvertTo-Json -Depth 5 | ConvertFrom-Json) | Should -BeNullOrEmpty
        Should -Invoke Invoke-EntraRequest -Times 1 -Exactly -ParameterFilter { !$Body -and [uri]::UnescapeDataString($Uri) -like "*displayName eq 'O''Neil & Co'*" -and $Uri -notlike "*& Co*" }
    }

    It "creates nothing if the name exists, unless this is allowed" {
        $Existing = @([pscustomobject]@{ appId = "old-id" })
        (New-EntraApp $Token "App").IsDuplicate | Should -BeTrue
        $Sent.App | Should -BeNullOrEmpty
        (New-EntraApp $Token "App" -AllowDuplicate).ClientId | Should -Be "new-id"
    }
}

Describe "Show-EntraAppSelection" {
    BeforeEach {
        $Script:BackgroundCalls = New-Object System.Collections.ArrayList
        $Returned = @{}
        $Found = @(
            [pscustomobject]@{ Name = "Ready"; ClientId = "ready-id"; RedirectUri = "http://localhost"; IsSuitable = $true; IsApproved = $true; Status = "Suitable" }
            [pscustomobject]@{ Name = "Almost"; ClientId = "almost-id"; RedirectUri = "http://localhost"; IsSuitable = $false; IsApproved = $false; Status = "Missing" }
        )
        Mock Start-BackgroundTask { $BackgroundCalls.Add(@{ Name = $Name; Parameters = $Parameters; OnCompleted = $OnCompleted }) | Out-Null }
        Mock Get-MicrosoftGraphToken { [pscustomobject]@{ Account = "admin@contoso.com"; TenantId = "tenant-id"; ExpiresOn = [datetime]::UtcNow.AddHours(1); Token = $Token } }
        Mock Open-Url {}
    }

    It "lists the apps and returns the selected one" {
        Invoke-WithDialog { $Returned.Value = Show-EntraAppSelection $null "contoso.com" } {
            param ($Dialog)
            $Dialog.FindName("SelectButton").IsEnabled | Should -BeFalse
            Invoke-Click $Dialog.FindName("FindButton")
            $Dialog.Content.IsEnabled | Should -BeFalse
            Complete-FakeTask "EntraApp" $Found
            $Dialog.Content.IsEnabled | Should -BeTrue
            $Dialog.FindName("AppList").Items.Count | Should -Be 2
            $Dialog.FindName("SelectButton").IsEnabled | Should -BeTrue
            $Dialog.FindName("AppList").SelectedIndex = 1
            $Dialog.FindName("SelectButton").IsEnabled | Should -BeFalse
            $Dialog.FindName("AppList").SelectedIndex = 0
            Invoke-Click $Dialog.FindName("SelectButton")
        }
        $Returned.Value.TenantId | Should -Be "tenant-id"
        $Returned.Value.ClientId | Should -Be "ready-id"
        $Returned.Value.RedirectUri | Should -Be "http://localhost"
        $Returned.Value.IsApproved | Should -BeTrue
        $Returned.Value.IsNew | Should -BeFalse
        Should -Invoke Get-MicrosoftGraphToken -Times 1 -Exactly -ParameterFilter { $Scopes -eq "Application.Read.All Directory.Read.All" -and $TenantId -eq "contoso.com" -and $Window }
    }

    It "explains a list with <Count> apps that are not suitable" -ForEach @{ Count = 0; Visibility = "Collapsed" }, @{ Count = 1; Visibility = "Visible" } {
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("FindButton")
            Complete-FakeTask "EntraApp" @($Found | Where-Object { !$_.IsSuitable } | Select-Object -First $Count)
            $Dialog.FindName("AppList").Visibility | Should -Be $Visibility
            $Dialog.FindName("MessageText").Text | Should -BeLike "There is no suitable app.*"
            $Dialog.FindName("SelectButton").IsEnabled | Should -BeFalse
        }
    }

    It "shows why the apps could not be listed" {
        Invoke-WithDialog { $Returned.Value = Show-EntraAppSelection } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("FindButton")
            Complete-FakeTask "EntraApp" $null "Denied"
            $Dialog.FindName("MessageText").Text | Should -Be "The apps could not be listed.`nDenied"
            $Dialog.Content.IsEnabled | Should -BeTrue
        }
        $Returned.Value | Should -BeNullOrEmpty
    }

    It "explains the manual way if the sign-in fails, but not if the user cancels it" {
        Mock Get-MicrosoftGraphToken { throw $Reason }
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            $Reason = "AADSTS7000112: Application is disabled."
            Invoke-Click $Dialog.FindName("FindButton")
            $Dialog.FindName("MessageText").Text | Should -BeLike "*AADSTS7000112*Register an app*$IntunePermission*"
            $Reason = "User canceled authentication."
            Invoke-Click $Dialog.FindName("CreateButton")
            $Dialog.FindName("MessageText").Text | Should -Be "The sign-in did not work.`nUser canceled authentication."
        }
        $BackgroundCalls.Count | Should -Be 0
    }

    It "scrolls instead of becoming higher than the screen, and keeps the buttons visible" {
        Mock Get-MicrosoftGraphToken { throw "Application is disabled." }
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            $Dialog.MaxHeight | Should -Be ([System.Windows.SystemParameters]::WorkArea.Height)
            $Dialog.MaxHeight = 400
            Invoke-Click $Dialog.FindName("FindButton")
            $Dialog.UpdateLayout()
            $Dialog.ActualHeight | Should -BeLessOrEqual 400
            $Dialog.FindName("Scroller").ScrollableHeight | Should -BeGreaterThan 0
            $Button = $Dialog.FindName("CancelButton")
            $Button.TransformToAncestor($Dialog.Content).Transform((New-Object System.Windows.Point 0, $Button.ActualHeight)).Y | Should -BeLessOrEqual $Dialog.Content.ActualHeight
        }
    }

    It "creates an app with the entered name and cannot be closed meanwhile" {
        Invoke-WithDialog { $Returned.Value = Show-EntraAppSelection } {
            param ($Dialog)
            $Dialog.FindName("NameBox").Text | Should -Be "WingetIntunePackager"
            $Dialog.FindName("NameBox").Text = " My app "
            Invoke-Click $Dialog.FindName("CreateButton")
            $Dialog.Close()
            $Dialog.IsVisible | Should -BeTrue
            $BackgroundCalls[0].Parameters.Name | Should -BeExactly "My app"
            $BackgroundCalls[0].Parameters.AllowDuplicate | Should -BeFalse
            Complete-FakeTask "EntraApp" ([pscustomobject]@{ IsDuplicate = $false; ClientId = "new-id" })
        }
        $Returned.Value.Name | Should -Be "My app"
        $Returned.Value.TenantId | Should -Be "tenant-id"
        $Returned.Value.ClientId | Should -Be "new-id"
        $Returned.Value.RedirectUri | Should -Be $DefaultRedirectUri
        $Returned.Value.IsNew | Should -BeTrue
        $Returned.Value.IsApproved | Should -BeFalse
        Should -Invoke Get-MicrosoftGraphToken -Times 1 -Exactly -ParameterFilter { $Scopes -eq "AppRegistration.Create Application.Read.All" }
    }

    It "asks again before it creates a second app with the same name, without a new sign-in" {
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("CreateButton")
            Complete-FakeTask "EntraApp" ([pscustomobject]@{ IsDuplicate = $true })
            $Dialog.FindName("MessageText").Text | Should -BeLike "There is already an app*Nothing was created.*"
            Invoke-Click $Dialog.FindName("CreateButton")
            $BackgroundCalls[1].Parameters.AllowDuplicate | Should -BeTrue
            Complete-FakeTask "EntraApp" $null "Denied"
            $Dialog.FindName("MessageText").Text | Should -Be "The app could not be created.`nDenied"
        }
        Should -Invoke Get-MicrosoftGraphToken -Times 1 -Exactly
    }

    It "requests the permission to create only when it is needed, with the same account" {
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            Invoke-Click $Dialog.FindName("FindButton")
            Complete-FakeTask "EntraApp" $Found
            Invoke-Click $Dialog.FindName("CreateButton")
            Complete-FakeTask "EntraApp" $null "Denied"
        }
        Should -Invoke Get-MicrosoftGraphToken -Times 1 -Exactly -ParameterFilter { $Scopes -like "AppRegistration.Create*" -and $TenantId -eq "tenant-id" -and $Account -eq "admin@contoso.com" }
    }

    It "needs a name, and shows the values for a manual registration" {
        Invoke-WithDialog { Show-EntraAppSelection } {
            param ($Dialog)
            $Dialog.FindName("NameBox").Text = " "
            Invoke-Click $Dialog.FindName("CreateButton")
            $Dialog.FindName("MessageText").Text | Should -Be "Enter a name for the new app."
            Invoke-Click $Dialog.FindName("ManualLink")
            $Dialog.FindName("MessageText").Text | Should -BeLike "*$DefaultRedirectUri*"
        }
        Should -Invoke Get-MicrosoftGraphToken -Times 0
        Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -like "https://entra.microsoft.com/*" }
    }

    It "ends a running sign-in when the dialog closes" {
        $Fake = [pscustomobject]@{ HasExited = $false; Killed = $false }
        $Fake | Add-Member ScriptMethod Kill { $this.Killed = $true }
        try {
            Invoke-WithDialog { Show-EntraAppSelection } { $Script:SignInProcess = $Fake }
            $Fake.Killed | Should -BeTrue
        }
        finally {
            $Script:SignInProcess = $null
        }
    }
}
