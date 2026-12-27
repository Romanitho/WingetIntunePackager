BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Open-Url" {
    It "opens the default browser" {
        Mock Start-Process {}
        Open-Url "https://example.com/?a=1&b=2"
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq "https://example.com/?a=1&b=2" }
    }
}

Describe "Start-PopUp" {
    BeforeEach {
        $Script:PopUpWindow = $null
    }
    AfterEach {
        Get-OpenWindow | ForEach-Object { $_.Close() }
        $Script:PopUpWindow = $null
    }

    It "shows the message in a window" {
        Start-PopUp "Searching..."
        $PopUpWindow.IsVisible | Should -BeTrue
        $PopUpWindow.Title | Should -Be "Winget Intune Packager $WingetIntunePackager"
        $PopUpLabel.Text | Should -Be "Searching..."
    }

    It "reuses the open window for the next message" {
        Start-PopUp "First"
        $FirstWindow = $PopUpWindow
        Start-PopUp "Second"
        [object]::ReferenceEquals($PopUpWindow, $FirstWindow) | Should -BeTrue
        $PopUpLabel.Text | Should -Be "Second"
    }
}

Describe "Close-PopUp" {
    It "closes the window, so that the next message opens a new one" {
        Start-PopUp "Searching..."
        $Window = $PopUpWindow
        Close-PopUp
        $Window.IsVisible | Should -BeFalse
        $PopUpWindow | Should -BeNullOrEmpty
    }
}

Describe "Get-WIPLatestVersion" {
    BeforeEach {
        Mock Open-Url {}
        Mock Start-PopUp {}
        Mock Close-PopUp {}
        Mock Start-Process {}
        Mock Start-Sleep {}
        Mock Invoke-WebRequest { '{ "tag_name": "v99.1.0" }' } -ParameterFilter { $Uri -like "https://api.github.com/*" }
        Mock Invoke-WebRequest {}
    }

    It "does not open a window for version <_>" -ForEach "0.0.1", "current" {
        $Version = if ($_ -eq "current") { $WingetIntunePackager } else { $_ }
        Mock Invoke-WebRequest { "{ ""tag_name"": ""v$Version"" }" } -ParameterFilter { $Uri -like "https://api.github.com/*" }
        { Invoke-WithDialog { Get-WIPLatestVersion } {} } | Should -Throw "No window was opened."
    }

    It "offers a newer version and opens GitHub" {
        Invoke-WithDialog { Get-WIPLatestVersion } {
            param ($Window)
            $Window.Title | Should -BeLike "*Update available"
            $Window.FindName("TextBlock").Text | Should -BeLike "*99.1.0"
            Invoke-Click $Window.FindName("GithubButton")
        }
        Should -Invoke Open-Url -Times 1 -Exactly -ParameterFilter { $Url -eq "https://github.com/Romanitho/WingetIntunePackager/releases" }
    }

    It "closes the window if the user skips the update" {
        Invoke-WithDialog { Get-WIPLatestVersion } {
            param ($Window)
            Invoke-Click $Window.FindName("SkipButton")
            $Window.IsVisible | Should -BeFalse
        }
        Should -Invoke Start-Process -Times 0
    }

    It "downloads and starts the new version, then exits" {
        Mock New-Object {
            [pscustomobject]@{ Filter = $null; FileName = $null } | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { "OK" } -PassThru
        } -ParameterFilter { $TypeName -eq "System.Windows.Forms.SaveFileDialog" }

        {
            Invoke-WithDialog { Get-WIPLatestVersion } {
                param ($Window)
                Invoke-Click $Window.FindName("DownloadButton")
            }
        } | Should -Throw "*Exit 0*"
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq "https://github.com/Romanitho/WingetIntunePackager/releases/download/v99.1.0/WingetIntunePackager.exe" -and $OutFile -eq "WingetIntunePackager_99.1.0.exe"
        }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq "WingetIntunePackager_99.1.0.exe" }
    }

    It "does nothing if the user cancels the download" {
        Mock New-Object {
            [pscustomobject]@{ Filter = $null; FileName = $null } | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value { "Cancel" } -PassThru
        } -ParameterFilter { $TypeName -eq "System.Windows.Forms.SaveFileDialog" }

        Invoke-WithDialog { Get-WIPLatestVersion } {
            param ($Window)
            Invoke-Click $Window.FindName("DownloadButton")
            $Window.IsVisible | Should -BeTrue
        }
        Should -Invoke Start-Process -Times 0
    }
}
