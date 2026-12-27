BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"

    function New-TestAppInfo ($ID = "7zip.7zip", $Name = "7-Zip", $Version = "24.09") {
        @{
            ID          = $ID
            Version     = $Version
            PackageName = $Name
            Publisher   = "Igor Pavlov"
            Author      = "Igor"
            Description = "Archiver $Version"
            PackageUrl  = "https://www.7-zip.org/"
            IconMessage = "No icon found."
            Requirement = @{ Architectures = @("x64", "arm64"); MinimumBuild = 17763 }
        }
    }

    #Search and open an app like the user does. The parameter must not hide the variable $AppInfo of the app
    function Open-TestApp ($TestApp = (New-TestAppInfo)) {
        $SearchBox.Text = "test"
        Invoke-Click $SearchButton
        Complete-FakeTask "Search" ([pscustomobject]@{ Name = "Found name"; Id = $TestApp.ID; Version = $TestApp.Version })
        Invoke-Click $NextButton
        Complete-FakeTask "AppInfo" $TestApp
    }

    function Open-TestReview {
        Open-TestApp
        Invoke-Click $NextButton
        #The button ignores a double-click
        $Wizard.ReviewedSince = [datetime]::MinValue
    }
}

Describe "Wizard" {
    BeforeEach {
        $FakeSignIn.Warning = ""
        $FakeSignIn.Calls = @()
        $Saved = New-ConnectionSettings "contoso.com" "01234567-89ab-cdef-0123-456789abcdef"
        Mock Read-ConnectionSettings { $Saved }
        Mock Open-Url {}
        Mock Stop-BackgroundTask {}
        Mock Start-BackgroundTask {
            $BackgroundCalls.Add(@{ Name = $Name; Parameters = $Parameters; OnCompleted = $OnCompleted }) | Out-Null
        }
    }

    AfterEach {
        $Script:Connection = $null
        $Global:AccessToken = $Global:AuthenticationHeader = $Global:AccessTokenTenantID = $null
    }

    Describe "Start-InstallGUI" {
        It "starts with the sign-in and stops all tasks at the end" {
            Invoke-WithWizard -SignedOut {
                $Wizard.Page | Should -Be "SignIn"
                $SelectPage.Visibility | Should -Be "Collapsed"
                $NextButton.Content | Should -Be "Sign in"
                $NextButton.IsEnabled | Should -BeTrue
                $BackButton.IsEnabled | Should -BeFalse
                Invoke-Click $GithubLink
            }
            Should -Invoke Open-Url -Times 1 -Exactly
            Should -Invoke Stop-BackgroundTask -Times 1 -Exactly -ParameterFilter { $Name -eq "Search" }
        }

        It "opens the settings with the reason if they cannot be read" {
            Mock Read-ConnectionSettings { throw "Broken file" }
            Mock Show-ConnectionSettings {}
            Invoke-WithWizard -SignedOut { Invoke-Click $SettingsMenuItem }
            Should -Invoke Show-ConnectionSettings -Times 1 -Exactly -ParameterFilter { $Message -eq "Broken file" -and $MessageType -eq "Error" }
        }

        It "goes back and forward through the pages" {
            Invoke-WithWizard {
                Open-TestApp
                Invoke-Click $NextButton
                $Wizard.Page | Should -Be "Review"
                $NextButton.IsDefault | Should -BeFalse
                $NextButton.IsFocused | Should -BeFalse
                Invoke-Click $BackButton
                $Wizard.Page | Should -Be "Details"
                Invoke-Click $BackButton
                $Wizard.Page | Should -Be "Select"
            }
        }

        It "does not create the app after a double-click on Next" {
            Invoke-WithWizard {
                Open-TestApp
                Invoke-Click $NextButton
                Invoke-Click $NextButton
                $Wizard.Page | Should -Be "Review"
            }
            $FakeSignIn.Calls.Count | Should -Be 0
        }

        It "searches when the user presses Enter" {
            Invoke-WithWizard {
                $SearchBox.Text = "app"
                $Source = [System.Windows.PresentationSource]::FromVisual($SearchBox)
                $KeyDown = New-Object System.Windows.Input.KeyEventArgs ([System.Windows.Input.Keyboard]::PrimaryDevice), $Source, 0, ([System.Windows.Input.Key]::Enter)
                $KeyDown.RoutedEvent = [System.Windows.Input.Keyboard]::KeyDownEvent
                $SearchBox.RaiseEvent($KeyDown)
                $KeyDown.Handled | Should -BeTrue
                $BackgroundCalls[0].Name | Should -Be "Search"
            }
        }

        It "goes back while the details are loading" {
            Invoke-WithWizard {
                $SearchBox.Text = "app"
                Start-AppSearch
                Complete-FakeTask "Search" ([pscustomobject]@{ Name = "One"; Id = "C.One"; Version = "1" })
                Invoke-Click $NextButton
                Invoke-Click $BackButton
                $Wizard.Page | Should -Be "Select"
                Should -Invoke Stop-BackgroundTask -Times 1 -Exactly -ParameterFilter { $Name -eq "AppInfo" }
            }
        }

        It "signs in and out with the account menu" {
            Mock Show-ConnectionSettings {}
            Invoke-WithWizard -SignedOut {
                Invoke-Click $AccountButton
                $AccountButton.ContextMenu.IsOpen | Should -BeTrue
                $AccountButton.ContextMenu.IsOpen = $false
                Invoke-Click $SettingsMenuItem
                Invoke-Click $SignInMenuItem
                Test-IntuneConnection | Should -BeTrue
                $Wizard.Page | Should -Be "Select"
                Invoke-Click $SettingsMenuItem
                Invoke-Click $SwitchAccountMenuItem
                $FakeSignIn.Calls[-1].Interactive | Should -BeTrue
                Invoke-Click $SignOutMenuItem
                Test-IntuneConnection | Should -BeFalse
            }
            Should -Invoke Show-ConnectionSettings -Times 1 -Exactly -ParameterFilter { $MessageType -eq "Warning" }
            Should -Invoke Show-ConnectionSettings -Times 1 -Exactly -ParameterFilter { !$MessageType }
        }

        It "changes and removes the icon" {
            Mock Set-AppIcon {}
            Invoke-WithWizard {
                Open-TestApp
                $AppInfo.Icon = "icon.png"
                Invoke-Click $IconClearMenuItem
                $AppInfo.Icon | Should -BeNullOrEmpty
                Invoke-Click $IconFromClipboardMenuItem
                Invoke-Click $IconSearchMenuItem
                Invoke-Click $WhitelistHelpLink
            }
            Should -Invoke Set-AppIcon -Times 1 -Exactly
            Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -like "*q=7-Zip%20logo%20png" }
        }
    }

    Describe "Show-WizardPage" {
        It "only shows <Page> and marks the finished steps" -ForEach @(
            @{ Page = "SignIn"; Done = 0 }
            @{ Page = "Select"; Done = 1 }
            @{ Page = "Loading"; Done = 2 }
            @{ Page = "Details"; Done = 2 }
            @{ Page = "Review"; Done = 3 }
            @{ Page = "Creating"; Done = 3 }
            @{ Page = "Done"; Done = 4 }
        ) {
            Invoke-WithWizard {
                Open-TestApp
                Show-WizardPage $Page
                foreach ($Name in "SignIn", "Select", "Loading", "Details", "Review", "Creating", "Done") {
                    $Expected = if ($Name -eq $Page) { "Visible" } else { "Collapsed" }
                    (Get-Variable "${Name}Page" -ValueOnly).Visibility | Should -Be $Expected
                }
                @($SignInStep, $SelectStep, $DetailsStep, $CreateStep | Where-Object { $_.Content[0] -eq [char]0x2713 }).Count | Should -Be $Done
            }
        }
    }

    Describe "Update-WizardButton" {
        It "blocks everything that would interrupt the creation" {
            Invoke-WithWizard {
                Open-TestApp
                Show-WizardPage "Creating"
                $CloseButton.IsEnabled | Should -BeFalse
                $AccountButton.IsEnabled | Should -BeFalse
                $NextButton.Visibility | Should -Be "Collapsed"
                $WingetIntunePackagerForm.Close()
                $WingetIntunePackagerForm.IsVisible | Should -BeTrue
            }
        }
    }

    Describe "Test-AppDetail" {
        It "checks the required fields and the URLs" {
            Invoke-WithWizard {
                Open-TestApp
                Test-AppDetail | Should -BeNullOrEmpty
                $NextButton.IsEnabled | Should -BeTrue
                $NameBox.Text = " "
                $NextButton.IsEnabled | Should -BeFalse
                $DetailsStatus.Text | Should -Be "Enter a name. Intune requires it."
                $NameBox.Text = "7-Zip"
                $X64Checkbox.IsChecked = $Arm64Checkbox.IsChecked = $false
                Test-AppDetail | Should -Be "Select at least one device architecture."
                $X64Checkbox.IsChecked = $true
                $PrivacyUrlBox.Text = "www.7-zip.org"
                Test-AppDetail | Should -Be "Enter a full address as privacy URL, for example https://example.com."
            }
        }
    }

    Describe "Open-ButtonMenu" {
        It "opens the menu below the button" {
            Invoke-WithWizard {
                Open-TestApp
                Open-ButtonMenu $IconButton
                $IconButton.ContextMenu.IsOpen | Should -BeTrue
                $IconButton.ContextMenu.Placement | Should -Be "Bottom"
                $IconButton.ContextMenu.IsOpen = $false
            }
        }
    }

    Describe "Show-Message" {
        It "shows and hides the message" {
            Invoke-WithWizard {
                Show-Message $SelectMessage "Hello" "Info"
                $SelectMessage.Visibility | Should -Be "Visible"
                $SelectMessage.Child.Text | Should -Be "Hello"
                Show-Message $SelectMessage
                $SelectMessage.Visibility | Should -Be "Collapsed"
                #With a scroll bar
                Show-Message $ReviewMessage "Hello"
                $ReviewMessage.Child.Content.Text | Should -Be "Hello"
            }
        }
    }

    Describe "Start-AppSearch" {
        It "needs at least 2 characters" {
            Invoke-WithWizard {
                $SearchBox.Text = " a "
                Start-AppSearch
                $SelectMessage.Child.Text | Should -Be "Enter at least 2 characters."
                $BackgroundCalls.Count | Should -Be 0
            }
        }

        It "shows the apps and selects the first one" {
            Invoke-WithWizard {
                $SearchBox.Text = " app "
                Start-AppSearch
                $BackgroundCalls[0].Parameters.SearchText | Should -BeExactly "app"
                Complete-FakeTask "Search" ([pscustomobject]@{ Name = "One"; Id = "C.One"; Version = "1" }), ([pscustomobject]@{ Name = "Two"; Id = "C.Two"; Version = "2" })
                $SearchStatus.Text | Should -Be "2 apps found"
                $ResultList.SelectedItem.Id | Should -Be "C.One"
                $NextButton.IsEnabled | Should -BeTrue
            }
        }

        It "shows '<Expected>' without a result" -ForEach @(
            @{ ErrorText = ""; Expected = "No app found.*" }
            @{ ErrorText = "No network"; Expected = "The search failed. No network" }
        ) {
            Invoke-WithWizard {
                $SearchBox.Text = "app"
                Start-AppSearch
                Complete-FakeTask "Search" $null $ErrorText
                $SelectMessage.Child.Text | Should -BeLike $Expected
                $NextButton.IsEnabled | Should -BeFalse
            }
        }
    }

    Describe "Open-SelectedApp" {
        It "does nothing without a selection" {
            Invoke-WithWizard {
                Open-SelectedApp
                $Wizard.Page | Should -Be "Select"
            }
        }

        It "keeps the changes if the same app is opened again" {
            Invoke-WithWizard {
                Open-TestApp
                $NameBox.Text = "My name"
                Invoke-Click $BackButton
                Invoke-Click $NextButton
                $Wizard.Page | Should -Be "Details"
                $NameBox.Text | Should -Be "My name"
            }
        }

        It "replaces everything if another app is opened" {
            Invoke-WithWizard {
                Open-TestApp
                $NameBox.Text = "My name"
                $OverrideBox.Text = "/S"
                $WhitelistCheckbox.IsChecked = $true
                Open-TestApp (New-TestAppInfo "Contoso.App" "App" "1.0")
                $NameBox.Text | Should -Be "App"
                $OverrideBox.Text | Should -BeNullOrEmpty
                $WhitelistCheckbox.IsChecked | Should -BeFalse
            }
        }

        It "uses the name of the search result if there is no manifest" {
            Invoke-WithWizard {
                Open-TestApp (New-TestAppInfo "Contoso.App" "Contoso.App")
                $NameBox.Text | Should -Be "Found name"
            }
        }

        It "returns to the list if the app cannot be loaded" {
            Invoke-WithWizard {
                $SearchBox.Text = "app"
                Start-AppSearch
                Complete-FakeTask "Search" ([pscustomobject]@{ Name = "One"; Id = "C.One"; Version = "1" })
                Open-SelectedApp
                $Wizard.Page | Should -Be "Loading"
                Complete-FakeTask "AppInfo" $null "No network"
                $Wizard.Page | Should -Be "Select"
                $SelectMessage.Child.Text | Should -Be "The details could not be loaded. No network"
            }
        }
    }

    Describe "Set-UnchangedField" {
        It "only replaces the text that it has set itself" {
            Invoke-WithWizard {
                Set-UnchangedField $OwnerBox "one"
                Set-UnchangedField $OwnerBox "two"
                Set-UnchangedField $OwnerBox ""
                $OwnerBox.Text | Should -Be "two"
                $OwnerBox.Text = ""
                Set-UnchangedField $OwnerBox "three"
                $OwnerBox.Text | Should -BeNullOrEmpty
            }
        }
    }

    Describe "Set-AppDetail" {
        It "fills the developer, and the account as owner" {
            Invoke-WithWizard {
                Open-TestApp
                $DeveloperBox.Text | Should -Be "Igor"
                $OwnerBox.Text | Should -Be "admin@contoso.com"
                $FakeSignIn.Account = "other@contoso.com"
                Connect-Intune -DifferentAccount | Out-Null
                $OwnerBox.Text | Should -Be "other@contoso.com"
                Show-WizardPage "Review"
                $FakeSignIn.Account = "third@contoso.com"
                Connect-Intune -DifferentAccount | Out-Null
                $ReviewOwner.Text | Should -Be "third@contoso.com"
                $OwnerBox.Text = "IT team"
                $FakeSignIn.Account = "admin@contoso.com"
                Connect-Intune -DifferentAccount | Out-Null
                $OwnerBox.Text | Should -Be "IT team"
            }
        }

        It "keeps changed fields and values that are missing in the new version" {
            Invoke-WithWizard {
                Open-TestApp
                $NameBox.Text = "My name"
                Set-AppDetail @{ PackageName = "Other"; Publisher = "New publisher"; ShortDescription = "Short" }
                $NameBox.Text | Should -Be "My name"
                $PublisherBox.Text | Should -Be "New publisher"
                $DescriptionBox.Text | Should -Be "Short"
                $InformationUrlBox.Text | Should -Be "https://www.7-zip.org/"
            }
        }

        It "keeps an icon that the user has selected" {
            Mock Show-AppIcon {}
            Invoke-WithWizard {
                Open-TestApp
                Set-AppDetail @{ Icon = "loaded.png" }
                $AppInfo.Icon | Should -Be "loaded.png"
                $AppInfo.Icon = "own.png"
                Set-AppDetail @{ Icon = "new.png" }
                $AppInfo.Icon | Should -Be "own.png"
            }
        }
    }

    Describe "Get-SelectedArchitecture" {
        It "returns the selected devices" {
            Invoke-WithWizard {
                Get-SelectedArchitecture | Should -BeNullOrEmpty
                $X86Checkbox.IsChecked = $X64Checkbox.IsChecked = $Arm64Checkbox.IsChecked = $true
                Get-SelectedArchitecture | Should -Be "x86", "x64", "arm64"
            }
        }
    }

    Describe "Set-Requirement" {
        It "selects the Windows release for build <Build>" -ForEach @(
            @{ Build = 0; Expected = "Windows 10 1607" }
            @{ Build = 17763; Expected = "Windows 10 1809" }
            @{ Build = 19100; Expected = "Windows 11 21H2" }
            @{ Build = 99999; Expected = "Windows 11 24H2" }
        ) {
            Invoke-WithWizard {
                Set-Requirement @{ Architectures = @("x64"); MinimumBuild = $Build }
                $WindowsBox.SelectedItem.Content | Should -Be $Expected
                Get-SelectedArchitecture | Should -Be "x64"
            }
        }

        It "allows all devices without a manifest" {
            Invoke-WithWizard {
                Set-Requirement $null
                Get-SelectedArchitecture | Should -Be "x86", "x64", "arm64"
                $WindowsBox.SelectedItem.Content | Should -Be "Windows 10 1607"
            }
        }

        It "follows the selected app version, but keeps the changes of the user" {
            Invoke-WithWizard {
                Open-TestApp
                Set-Requirement @{ Architectures = @("x86", "x64"); MinimumBuild = 22000 }
                Get-SelectedArchitecture | Should -Be "x86", "x64"
                $WindowsBox.SelectedItem.Content | Should -Be "Windows 11 21H2"
                Set-Requirement $null
                Get-SelectedArchitecture | Should -Be "x86", "x64"
                $X86Checkbox.IsChecked = $false
                $WindowsBox.SelectedIndex = 3
                Set-Requirement @{ Architectures = @("arm64"); MinimumBuild = 0 }
                Get-SelectedArchitecture | Should -Be "x64"
                $WindowsBox.SelectedIndex | Should -Be 3
            }
        }
    }

    Describe "Get-RequirementRule" {
        It "returns <Expected> for <Selected>" -ForEach @(
            @{ Selected = "x86", "x64", "arm64"; Expected = "x64,x86" }
            @{ Selected = "x64", "arm64"; Expected = "x64" }
            @{ Selected = "x86"; Expected = "x86" }
            @{ Selected = "arm64"; Expected = "x64" }
        ) {
            Invoke-WithWizard {
                Set-Requirement @{ Architectures = $Selected; MinimumBuild = 22631 }
                $Rule = Get-RequirementRule
                $Rule | Should -BeOfType System.Collections.Specialized.OrderedDictionary
                $Rule.applicableArchitectures | Should -Be $Expected
                $Rule.minimumSupportedWindowsRelease | Should -Be "Windows11_23H2"
            }
        }
    }

    Describe "Set-VersionList" {
        It "lists every version once and keeps the selection" {
            Invoke-WithWizard {
                Open-TestApp
                $VersionBox.Items.Count | Should -Be 2
                Complete-FakeTask "Versions" @("24.09", "24.08")
                $VersionBox.Items | ForEach-Object { $_.Content } | Should -Be "Always the latest (now 24.09)", "Only 24.09", "Only 24.08"
                $VersionBox.SelectedIndex | Should -Be 0
                $VersionBox.SelectedIndex = 2
                Set-VersionList "24.09", "24.08", "24.07"
                $VersionBox.SelectedItem.Tag | Should -Be "24.08"
                @($BackgroundCalls | Where-Object { $_.Name -eq "VersionInfo" }).Count | Should -Be 1
            }
        }
    }

    Describe "Version list" {
        It "says if the list could not be loaded" {
            Invoke-WithWizard {
                Open-TestApp
                Complete-FakeTask "Versions" $null
                $DetailsStatus.Text | Should -Be "The list of all versions could not be loaded."
                $NextButton.IsEnabled | Should -BeTrue
            }
        }
    }

    Describe "Start-VersionInfo" {
        BeforeEach {
            $SelectVersion = {
                Open-TestApp
                Complete-FakeTask "Versions" @("24.09", "24.08")
                $VersionBox.SelectedIndex = 2
            }
        }

        It "loads the details of the selected version" {
            Invoke-WithWizard {
                . $SelectVersion
                $NextButton.IsEnabled | Should -BeFalse
                $BackgroundCalls[-1].Parameters.Version | Should -Be "24.08"
                Complete-FakeTask "VersionInfo" (New-TestAppInfo -Version "24.08")
                $DescriptionBox.Text | Should -Be "Archiver 24.08"
                $NextButton.IsEnabled | Should -BeTrue
                $VersionBox.SelectedIndex = 0
                $BackgroundCalls[-1].Parameters.Version | Should -Be "24.09"
            }
        }

        It "keeps the details if the version cannot be loaded" {
            Invoke-WithWizard {
                . $SelectVersion
                Complete-FakeTask "VersionInfo" $null
                $DescriptionBox.Text | Should -Be "Archiver 24.09"
                $DetailsStatus.Text | Should -BeLike "The details of this version could not be loaded*"
                $NextButton.IsEnabled | Should -BeTrue
            }
        }
    }

    Describe "Reset-AppDetail" {
        It "clears all entries" {
            Invoke-WithWizard {
                Open-TestApp
                $InstallUserContextCheckbox.IsChecked = $true
                Reset-AppDetail
                $AppInfo.Count | Should -Be 0
                $NameBox.Text | Should -BeNullOrEmpty
                $VersionBox.Items.Count | Should -Be 0
                $InstallUserContextCheckbox.IsChecked | Should -BeFalse
            }
        }
    }

    Describe "Reset-Wizard" {
        It "starts again with an empty search" {
            Invoke-WithWizard {
                Open-TestApp
                Reset-Wizard
                $Wizard.Page | Should -Be "Select"
                $SearchBox.Text | Should -BeNullOrEmpty
                $ResultList.Items.Count | Should -Be 0
            }
        }
    }

    Describe "Show-Review" {
        It "shows the entries" {
            Invoke-WithWizard {
                Open-TestApp
                Show-Review
                $ReviewVersion.Text | Should -Be "Always the latest (now 24.09)"
                $ReviewArguments.Text | Should -Be "None"
                $ReviewContext.Text | Should -Be "System"
                $ReviewDeveloper.Text | Should -Be "Igor"
                $ReviewOwner.Text | Should -Be "admin@contoso.com"
                $ReviewOptions.Text | Should -Be "None"
                $ReviewRequirements.Text | Should -BeExactly "x64, ARM64, at least Windows 10 1809"
                $OwnerBox.Text = ""
                $OverrideBox.Text = "/S"
                $InstallUserContextCheckbox.IsChecked = $AllowUninstallCheckbox.IsChecked = $WhitelistCheckbox.IsChecked = $true
                Show-Review
                $ReviewArguments.Text | Should -Be "/S"
                $ReviewContext.Text | Should -Be "User"
                $ReviewOwner.Text | Should -Be "None"
                $ReviewOptions.Text | Should -Be "Allow uninstall, WAU allow list"
            }
        }
    }

    Describe "Get-AppNote" {
        It "names the versions and links to the repositories" {
            $WingetIntunePackager = "1.2.3"
            $WIGithubLink = "https://github.com/Romanitho/Winget-Install/archive/refs/tags/v1.11.3.zip"
            (Get-AppNote) -split "`n" | Should -BeExactly @(
                "Created with Winget Intune Packager 1.2.3"
                "https://github.com/Romanitho/WingetIntunePackager"
                ""
                "Uses Winget-Install 1.11.3"
                "https://github.com/Romanitho/Winget-Install"
            )
        }

        It "fits to the download link of the app" {
            Get-AppNote | Should -Match "Uses Winget-Install \d+\.\d+\.\d+\nhttps://github\.com/Romanitho/Winget-Install$"
        }
    }

    Describe "Get-Win32AppArgument" {
        It "installs the latest version by default" {
            Invoke-WithWizard {
                Open-TestApp
                $Arguments = Get-Win32AppArgument
                $Arguments.DisplayName | Should -Be "7-Zip"
                $Arguments.Developer | Should -Be "Igor"
                $Arguments.Owner | Should -Be "admin@contoso.com"
                $Arguments.AppVersion | Should -BeNullOrEmpty
                $Arguments.RequirementRule.minimumSupportedWindowsRelease | Should -Be "1809"
                $Arguments.Notes | Should -BeLike "Created with Winget Intune Packager*"
                $Arguments.InstallExperience | Should -Be "system"
                $Arguments.InstallCommandLine | Should -BeExactly '"%systemroot%\sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File winget-install.ps1 -AppIDs "7zip.7zip"'
                $Arguments.UninstallCommandLine | Should -BeExactly '"%systemroot%\sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File winget-install.ps1 -AppIDs "7zip.7zip" -Uninstall'
                $Arguments.InformationURL | Should -Be "https://www.7-zip.org/"
                #The Intune module does not accept empty URLs
                $Arguments.ContainsKey("PrivacyURL") | Should -BeFalse
            }
        }

        It "uses all options" {
            Invoke-WithWizard {
                Open-TestApp
                $VersionBox.SelectedIndex = 1
                $OverrideBox.Text = " /S "
                $PrivacyUrlBox.Text = "https://example.com/privacy"
                $DeveloperBox.Text = "Contoso"
                $OwnerBox.Text = " IT team "
                $InstallUserContextCheckbox.IsChecked = $AllowUninstallCheckbox.IsChecked = $WhitelistCheckbox.IsChecked = $true
                $Arguments = Get-Win32AppArgument
                $Arguments.AppVersion | Should -Be "24.09"
                $Arguments.InstallExperience | Should -Be "user"
                $Arguments.Developer | Should -Be "Contoso"
                $Arguments.Owner | Should -BeExactly "IT team"
                $Arguments.AllowAvailableUninstall | Should -BeTrue
                $Arguments.PrivacyURL | Should -Be "https://example.com/privacy"
                $Arguments.InstallCommandLine | Should -BeLike '* -AppIDs "7zip.7zip --version 24.09 --override \"/S\"" -WAUWhiteList'
            }
        }
    }

    Describe "Get-Win32AppArgument with quotes" {
        BeforeAll {
            Add-Type -Namespace WingetIntunePackagerTests -Name CommandLine -MemberDefinition @'
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CommandLineToArgvW(string commandLine, out int count);
public static string[] Split(string commandLine) {
    int count;
    IntPtr list = CommandLineToArgvW(commandLine, out count);
    string[] result = new string[count];
    for (int i = 0; i < count; i++) { result[i] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(list, i * IntPtr.Size)); }
    return result;
}
'@
        }

        It "passes <_> to the installer" -ForEach '/S', '/S /D="C:\Program Files\X"', '/D=C:\Dir\', '/D="C:\My Dir\" /S', '/D="C:\My Dir\"' {
            Invoke-WithWizard {
                Open-TestApp
                $OverrideBox.Text = $_
                $Arguments = [WingetIntunePackagerTests.CommandLine]::Split((Get-Win32AppArgument).InstallCommandLine)
                #Winget-Install adds the value of -AppIDs to the command line of winget
                $WingetArguments = [WingetIntunePackagerTests.CommandLine]::Split("winget.exe install $($Arguments[-1])")
                $WingetArguments[-2] | Should -Be "--override"
                $WingetArguments[-1] | Should -BeExactly $_
            }
        }
    }

    Describe "Start-SignIn" {
        It "opens the search after the sign-in" {
            Invoke-WithWizard -SignedOut {
                Invoke-Click $NextButton
                $Wizard.Page | Should -Be "Select"
            }
        }

        It "stays on the page and shows the reason if the sign-in is canceled" {
            $FakeSignIn.Warning = "User canceled authentication."
            Invoke-WithWizard -SignedOut {
                Start-SignIn
                $Wizard.Page | Should -Be "SignIn"
                $SignInMessage.Child.Content.Text | Should -BeLike "You are not signed in.*User canceled authentication."
            }
        }

        It "signs in without any settings" {
            $Saved = New-ConnectionSettings
            Mock Show-ConnectionSettings {}
            Mock Connect-MicrosoftGraph {
                $SignInMessage.Child.Content.Text | Should -BeLike "The sign-in window from Microsoft opens*"
                $Global:AccessToken = [pscustomobject]@{ Account = [pscustomobject]@{ Username = "admin@contoso.com" } }
                @{ ExpiresOn = [datetime]::UtcNow.AddHours(1) }
            }
            Invoke-WithWizard -SignedOut {
                Start-SignIn
                $Wizard.Page | Should -Be "Select"
                $SignInMessage.Visibility | Should -Be "Collapsed"
            }
            Should -Invoke Show-ConnectionSettings -Times 0
        }

        It "asks for missing settings first and stops if the user cancels" {
            $Saved = New-ConnectionSettings "" "01234567-89ab-cdef-0123-456789abcdef"
            Mock Show-ConnectionSettings {}
            Invoke-WithWizard -SignedOut {
                Start-SignIn
                $Wizard.Page | Should -Be "SignIn"
            }
            Should -Invoke Show-ConnectionSettings -Times 1 -Exactly
            $FakeSignIn.Calls.Count | Should -Be 0
        }

        It "shows why the settings cannot be read, and signs in after they are saved" {
            Mock Read-ConnectionSettings { throw "Broken file" }
            Mock Show-ConnectionSettings { New-ConnectionSettings "contoso.com" "01234567-89ab-cdef-0123-456789abcdef" }
            Invoke-WithWizard -SignedOut {
                Start-SignIn
                $Wizard.Page | Should -Be "Select"
            }
            Should -Invoke Show-ConnectionSettings -Times 1 -Exactly -ParameterFilter { $Message -eq "Broken file" }
        }

        It "returns to the entries after signing out and in again" {
            Invoke-WithWizard {
                Open-TestReview
                Invoke-Click $SignOutMenuItem
                $Wizard.Page | Should -Be "SignIn"
                Start-SignIn
                $Wizard.Page | Should -Be "Review"
                $NameBox.Text | Should -Be "7-Zip"
            }
        }

        It "returns to the search if the user signs out while an app is loading" {
            Invoke-WithWizard {
                Show-WizardPage "Loading"
                Disconnect-Intune
                Start-SignIn
                $Wizard.Page | Should -Be "Select"
                Should -Invoke Stop-BackgroundTask -Times 1 -Exactly -ParameterFilter { $Name -eq "AppInfo" }
            }
        }
    }

    Describe "Start-AppCreation" {
        It "renews the sign-in, prepares the package and creates the app" {
            Invoke-WithWizard {
                Open-TestReview
                #The Intune module needs more than 10 minutes
                $Script:Connection.ExpiresOn = [datetime]::UtcNow.AddMinutes(5)
                Invoke-Click $NextButton
                $FakeSignIn.Calls.Count | Should -Be 1
                $Wizard.Page | Should -Be "Creating"
                $BackgroundCalls[-1].Parameters.AppID | Should -Be "7zip.7zip"
                Complete-FakeTask "Create" ([pscustomobject]@{ IntuneWinFile = "a.intunewin" })
                $PrepareStatus.Text | Should -Be "Done"
                $BackgroundCalls[-1].Parameters.Win32AppArgs.DisplayName | Should -Be "7-Zip"
                $BackgroundCalls[-1].Parameters.Architectures | Should -Be "x64", "arm64"
                $BackgroundCalls[-1].Parameters.Token.AccessTokenTenantID | Should -Be "contoso.com"
                Complete-FakeTask "Create" ([pscustomobject]@{ id = "123" })
                $Wizard.Page | Should -Be "Done"
            }
        }

        It "keeps the entries if the renewal is canceled" {
            $FakeSignIn.Warning = "User canceled authentication."
            Invoke-WithWizard {
                Open-TestReview
                $Script:Connection.ExpiresOn = [datetime]::UtcNow.AddMinutes(-1)
                Start-AppCreation
                $Wizard.Page | Should -Be "Review"
                $ReviewMessage.Child.Content.Text | Should -BeLike "You are not signed in*User canceled authentication."
                $NameBox.Text | Should -Be "7-Zip"
            }
        }

        It "reports an error while <Step>" -ForEach @(
            @{ Step = "preparing"; Prepared = $false }
            @{ Step = "uploading"; Prepared = $true }
        ) {
            Invoke-WithWizard {
                Open-TestReview
                Start-AppCreation
                if ($Prepared) {
                    Complete-FakeTask "Create" ([pscustomobject]@{ IntuneWinFile = "a.intunewin" })
                }
                Complete-FakeTask "Create" $null "Forbidden"
                $Wizard.Page | Should -Be "Review"
                $ReviewMessage.Child.Content.Text | Should -BeLike "The app was not created.*Forbidden*"
            }
        }
    }

    Describe "Show-CreationStatus" {
        It "shows <Status> as <Text>" -ForEach @{ Status = "Running"; Text = "Running..." }, @{ Status = "Done"; Text = "Done" } {
            $TextBlock = [pscustomobject]@{ Text = ""; Foreground = "" }
            Show-CreationStatus $TextBlock $Status
            $TextBlock.Text | Should -Be $Text
            $TextBlock.Foreground | Should -Not -BeNullOrEmpty
        }
    }

    Describe "Stop-AppCreation" {
        It "returns to the summary and offers another try" {
            Invoke-WithWizard {
                Open-TestReview
                Stop-AppCreation "Forbidden"
                $Wizard.Page | Should -Be "Review"
                $NextButton.Content | Should -Be "Try again"
            }
        }
    }

    Describe "Complete-AppCreation" {
        It "shows the result and links to the app" {
            Invoke-WithWizard {
                Open-TestReview
                Connect-Intune | Out-Null
                Complete-AppCreation ([pscustomobject]@{ id = "123" }) "Unknown category"
                $DoneTitle.Text | Should -Be "7-Zip is in Intune"
                $DoneDetails.Text | Should -Be "Created by admin@contoso.com"
                $DoneMessage.Child.Content.Text | Should -Be "Unknown category"
                Invoke-Click $OpenIntuneButton
                Invoke-Click $NextButton
                $Wizard.Page | Should -Be "Select"
            }
            Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -like "https://intune.microsoft.com/*/appId/123" }
        }
    }
}
