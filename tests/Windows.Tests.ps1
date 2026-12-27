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

Describe "Wait-Installer" {
    AfterEach {
        Get-OpenWindow | ForEach-Object { $_.Close() }
        $Script:PopUpWindow = $null
    }

    It "lets the window work until the process ends" {
        Start-PopUp "Installing..."
        $Script:Answers = 0
        $Process = [pscustomobject]@{ Handle = 1; Waits = 0 }
        $Process | Add-Member ScriptMethod WaitForExit {
            $PopUpWindow.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action] { $Script:Answers++ }) | Out-Null
            $this.Waits++
            $this.Waits -gt 2
        }
        Wait-Installer $Process
        $Process.Waits | Should -Be 3
        $Answers | Should -Be 2
    }

    It "keeps the exit code of a real process" {
        Start-PopUp "Installing..."
        $Process = Start-Process cmd.exe "/c exit 3" -WindowStyle Hidden -PassThru
        Wait-Installer $Process
        $Process.ExitCode | Should -Be 3
    }

    It "returns if the process was not started" {
        { Wait-Installer $null } | Should -Not -Throw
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
