BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Get-WingetCmd" {
    BeforeEach {
        $Script:Winget = $null
        Mock Get-Command {} -ParameterFilter { $Name -eq "winget.exe" }
        Mock Resolve-Path {}
        Mock Write-Host {}
    }
    AfterAll {
        $Script:Winget = "Invoke-FakeWinget"
    }

    It "prefers winget of the user" {
        Mock Get-Command { [pscustomobject]@{ Source = "C:\User\winget.exe" } } -ParameterFilter { $Name -eq "winget.exe" }
        Mock Resolve-Path { [pscustomobject]@{ Path = "C:\System\winget.exe" } }
        Get-WingetCmd
        $Winget | Should -Be "C:\User\winget.exe"
    }

    It "uses the last system version if the user has none" {
        Mock Resolve-Path { [pscustomobject]@{ Path = "C:\1\winget.exe" }; [pscustomobject]@{ Path = "C:\2\winget.exe" } }
        Get-WingetCmd
        $Winget | Should -Be "C:\2\winget.exe"
    }

    It "stops the app if winget is not installed" {
        $Continued = $false
        #Get-WingetCmd uses "break", which also leaves this loop
        foreach ($Once in 1) {
            Get-WingetCmd
            $Continued = $true
        }
        $Continued | Should -BeFalse
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq "WinGet is not installed!" }
    }
}

Describe "Invoke-Winget" {
    BeforeEach {
        $Runs = @{ Count = 0; Failures = 0 }
        Mock Start-Sleep {}
        Mock Invoke-FakeWinget {
            $Runs.Count++
            $Global:LASTEXITCODE = if ($Runs.Count -le $Runs.Failures) { -1978335231 } else { 0 }
            if (!$LASTEXITCODE) { "$args" }
        }
    }
    AfterEach {
        $Global:LASTEXITCODE = 0
    }

    It "runs winget <Expected> times after <Failures> internal errors" -ForEach @(
        @{ Failures = 0; Expected = 1; Output = "show --id x" }
        @{ Failures = 2; Expected = 3; Output = "show --id x" }
        @{ Failures = 9; Expected = 3; Output = $null }
    ) {
        $Runs.Failures = $Failures
        Invoke-Winget show --id x | Should -Be $Output
        $Runs.Count | Should -Be $Expected
    }
}

Describe "Get-WingetAppList" {
    BeforeEach {
        Mock Write-Host {}
    }

    It "reads name and ID from the table" {
        Mock Invoke-FakeWinget {
            "   - "
            "Name                Id                      Version    Match"
            "----------------------------------------------------------------"
            "Mozilla Firefox     Mozilla.Firefox         134.0      Tag: x"
            "Firefox Beta (de)   Mozilla.Firefox.Beta.de 135.0b1"
        }
        $List = @(Get-WingetAppList "firefox")
        $List.Count | Should -Be 2
        $List[0].Name | Should -BeExactly "Mozilla Firefox"
        $List[0].Id | Should -BeExactly "Mozilla.Firefox"
        $List[1].Name | Should -BeExactly "Firefox Beta (de)"
        $List[1].Id | Should -BeExactly "Mozilla.Firefox.Beta.de"
        Should -Invoke Invoke-FakeWinget -Times 1 -Exactly -ParameterFilter { $args[0] -eq "search" -and $args[1] -eq "firefox" }
    }

    It "returns nothing if there is no match" {
        Mock Invoke-FakeWinget { $Global:LASTEXITCODE = -1978335212; "No package found matching input criteria." }
        Get-WingetAppList "doesnotexist" | Should -BeNullOrEmpty
    }

    It "reads the version, with and without another column" {
        Mock Invoke-FakeWinget {
            "Name       ID           Version  Treffer"
            "---------------------------------------------"
            "App One    Contoso.One  1.0      Moniker: x"
            "App Two    Contoso.Two  2.0"
        }
        (Get-WingetAppList "app").Version | Should -Be "1.0", "2.0"
    }

    It "reads a table with only one space between the titles" {
        Mock Invoke-FakeWinget {
            "Name ID      Version"
            "--------------------"
            "Git  Git.Git 2.51.0"
        }
        $App = Get-WingetAppList "Git.Git"
        $App.Name | Should -BeExactly "Git"
        $App.Id | Should -BeExactly "Git.Git"
        $App.Version | Should -BeExactly "2.51.0"
    }

    It "reads names with East Asian characters, which are two columns wide" {
        $WideName = "$([char]0x4E2D)$([char]0x6587)Git"
        Mock Invoke-FakeWinget {
            "Name    ID          Version"
            "---------------------------"
            "Git     Git.Git     2.51.0"
            "$WideName Contoso.Git 1.0"
        }
        $List = @(Get-WingetAppList "git")
        $List.Id | Should -Be "Git.Git", "Contoso.Git"
        $List[1].Name | Should -BeExactly $WideName
        $List[1].Version | Should -Be "1.0"
    }

    It "reports an error of winget" {
        Mock Invoke-FakeWinget { $Global:LASTEXITCODE = 5; "Failed to open the source" }
        try {
            { Get-WingetAppList "app" } | Should -Throw "winget reported: Failed to open the source"
        }
        finally {
            $Global:LASTEXITCODE = 0
        }
    }
}

Describe "Get-WingetAppVersion" {
    It "returns all versions in the order of winget" {
        Mock Invoke-FakeWinget { "Found 7-Zip [7zip.7zip]"; "Version"; "-------"; "24.09"; "24.08 "; "" }
        Get-WingetAppVersion "7zip.7zip" | Should -Be "24.09", "24.08"
        Should -Invoke Invoke-FakeWinget -Times 1 -Exactly -ParameterFilter { $args -contains "--versions" -and $args -contains "--exact" -and $args -contains "7zip.7zip" }
    }

    It "returns nothing if the app does not exist" {
        Mock Invoke-FakeWinget { "No package found matching input criteria." }
        Get-WingetAppVersion "Missing.App" | Should -BeNullOrEmpty
    }
}

Describe "Get-ManifestRequirement" {
    It "maps installers for <Installers> to devices with <Devices>" -ForEach @(
        @{ Installers = "x86"; Devices = "x86", "x64", "arm64" }
        @{ Installers = "x64"; Devices = "x64" }
        @{ Installers = "x64", "arm64", "x64"; Devices = "x64", "arm64" }
        @{ Installers = "neutral"; Devices = "x86", "x64", "arm64" }
        @{ Installers = "arm64"; Devices = "arm64" }
    ) {
        $Lines = @("InstallerType: exe", "Installers:") + @($Installers | ForEach-Object { "- Architecture: $_"; "  InstallerUrl: https://example.com" }) + "ManifestType: installer"
        $Requirement = Get-ManifestRequirement $Lines
        $Requirement.Architectures | Should -Be $Devices
        $Requirement.MinimumBuild | Should -Be 0
    }

    It "uses the lowest Windows version of all installers" {
        $Requirement = Get-ManifestRequirement @(
            "MinimumOSVersion: 10.0.22000.0"
            "Installers:"
            "  - InstallerType: msix"
            "    Architecture: x64"
            "  - Architecture: arm64"
            "    MinimumOSVersion: '10.0.19041.0'"
            "ManifestVersion: 1.10.0"
        )
        $Requirement.MinimumBuild | Should -Be 19041
        $Requirement.Architectures | Should -Be "x64", "arm64"
    }

    It "has no minimum if an installer has none, or for Windows 7" {
        (Get-ManifestRequirement "Installers:", "- Architecture: x64", "  MinimumOSVersion: 10.0.19041.0", "- Architecture: x86").MinimumBuild | Should -Be 0
        (Get-ManifestRequirement "MinimumOSVersion: 6.1.7601.0", "Installers:", "- Architecture: x64").MinimumBuild | Should -Be 0
    }

    It "leaves out unsupported devices" {
        (Get-ManifestRequirement "Installers:", "- Architecture: x86", "  UnsupportedOSArchitectures:", "  - arm64", "  InstallerSha256: A").Architectures | Should -Be "x86", "x64"
        (Get-ManifestRequirement "UnsupportedOSArchitectures:", "- arm64", "- x86", "Installers:", "- Architecture: x86", "Commands:", "- x64").Architectures | Should -Be "x64"
    }

    It "returns nothing without installers" {
        Get-ManifestRequirement "PackageVersion: 1.0" | Should -BeNullOrEmpty
    }
}

Describe "Get-WingetAppInfo" {
    BeforeEach {
        Mock Write-Host {}
        Mock Find-AppIcon {}
        Mock Get-UICulture { [pscustomobject]@{ Name = "de-DE" } }
        Mock Invoke-FakeWinget { "Found 7-Zip [7zip.7zip]"; "Version: 24.09"; "Publisher: Igor Pavlov" }
        Mock Invoke-WebRequest { throw "404" }
        Mock Invoke-WebRequest {
            [pscustomobject]@{
                Content = @(
                    "PackageIdentifier: 7zip.7zip"
                    "Publisher: Igor Pavlov"
                    "Author: Igor"
                    "PackageName: 7-Zip"
                    "PackageUrl: https://www.7-zip.org/"
                    "PrivacyUrl: https://www.7-zip.org/privacy"
                    "ShortDescription: File archiver"
                    "Description: Free and open source"
                    "  file archiver"
                    "Icons:"
                    "- IconUrl: https://example.com/7zip.png"
                    "ManifestVersion: 1.10.0"
                ) -join "`n"
            }
        } -ParameterFilter { $Uri -like "*.locale.en-US.yaml" }
    }

    It "reads the values from the manifest" {
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        $AppInfo.ID | Should -BeExactly "7zip.7zip"
        $AppInfo.Version | Should -Be "24.09"
        $AppInfo.Publisher | Should -Be "Igor Pavlov"
        $AppInfo.Author | Should -Be "Igor"
        $AppInfo.PackageName | Should -Be "7-Zip"
        $AppInfo.PackageUrl | Should -Be "https://www.7-zip.org/"
        $AppInfo.PrivacyUrl | Should -Be "https://www.7-zip.org/privacy"
        $AppInfo.ShortDescription | Should -Be "File archiver"
        $AppInfo.Description | Should -Match "^Free and open source\s*file archiver\s*$"
    }

    It "loads the manifest of the current version" {
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/7/7zip/7zip/24.09/7zip.7zip.locale.en-US.yaml"
        }
    }

    It "loads the requested version" {
        $AppInfo = Get-WingetAppInfo "7zip.7zip" "23.01"
        $AppInfo.Version | Should -Be "23.01"
        Should -Invoke Invoke-FakeWinget -Times 1 -Exactly -ParameterFilter { $args -contains "--version" -and $args -contains "23.01" }
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like "*/23.01/*en-US.yaml" }
    }

    It "prefers the values in the language of the user" {
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = "ShortDescription: Packprogramm`nManifestVersion: 1.10.0" } } -ParameterFilter { $Uri -like "*.locale.de-DE.yaml" }
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        $AppInfo.ShortDescription | Should -Be "Packprogramm"
        $AppInfo.PackageName | Should -Be "7-Zip"
    }

    It "passes the icons of the manifest on" {
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        Should -Invoke Find-AppIcon -Times 1 -Exactly -ParameterFilter { @($ManifestIcons).Count -eq 1 -and $ManifestIcons[0].IconUrl -eq "https://example.com/7zip.png" }
    }

    It "reads blocks and quotes" {
        Mock Invoke-WebRequest {
            [pscustomobject]@{ Content = "PackageName: 'Bob''s App'`nDescription: |-`n  First line`n  Second line`nShortDescription: >-`n  One`n  line" }
        } -ParameterFilter { $Uri -like "*.locale.en-US.yaml" }
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        $AppInfo.PackageName | Should -BeExactly "Bob's App"
        $AppInfo.Description | Should -BeExactly "First line`r`nSecond line"
        $AppInfo.ShortDescription | Should -BeExactly "One line"
    }

    It "uses the default language of the app if there is no English manifest" {
        Mock Invoke-WebRequest { throw "404" } -ParameterFilter { $Uri -like "*.locale.en-US.yaml" }
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = "PackageVersion: 24.09`nDefaultLocale: fr-FR" } } -ParameterFilter { $Uri -like "*/7zip.7zip.yaml" }
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = "PackageName: Sept-Zip" } } -ParameterFilter { $Uri -like "*.locale.fr-FR.yaml" }
        (Get-WingetAppInfo "7zip.7zip").PackageName | Should -Be "Sept-Zip"
    }

    It "reads the requirements of the installers" {
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = "MinimumOSVersion: 10.0.17763.0`nInstallers:`n- Architecture: x64" } } -ParameterFilter { $Uri -like "*/24.09/7zip.7zip.installer.yaml" }
        $Requirement = (Get-WingetAppInfo "7zip.7zip").Requirement
        $Requirement.Architectures | Should -Be "x64"
        $Requirement.MinimumBuild | Should -Be 17763
    }

    It "uses the ID as name if there is no manifest" {
        Mock Invoke-WebRequest { throw "404" } -ParameterFilter { $Uri -like "*.locale.en-US.yaml" }
        $AppInfo = Get-WingetAppInfo "7zip.7zip"
        $AppInfo.PackageName | Should -Be "7zip.7zip"
    }

    It "returns no ID if the app does not exist" {
        Mock Invoke-FakeWinget { "No package found matching input criteria." }
        Get-WingetAppInfo "Missing.App" | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -Times 0
    }
}
