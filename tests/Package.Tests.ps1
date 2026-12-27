BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Get-GithubRepository" {
    It "extracts the download into the temp folder and removes the zip file" {
        $Source = Join-Path $TestDrive "Winget-Install-1.0"
        New-Item $Source -ItemType Directory | Out-Null
        Set-Content (Join-Path $Source "winget-install.ps1") "content"
        $Zip = Join-Path $TestDrive "source.zip"
        Compress-Archive -Path $Source -DestinationPath $Zip
        Mock Invoke-RestMethod { Copy-Item $Zip $OutFile -Force }

        Get-GithubRepository "https://example.com/repo.zip"

        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq "https://example.com/repo.zip" }
        Join-Path $Location "Winget-Install-1.0\winget-install.ps1" | Should -FileContentMatch "content"
        Join-Path $Location "temp.zip" | Should -Not -Exist
    }
}

Describe "New-IntuneWinFile" {
    BeforeAll {
        $OldTemp = $env:TEMP
        $env:TEMP = Join-Path $TestDrive "Temp"
        New-Item $env:TEMP -ItemType Directory | Out-Null
        $PrepTool = "$env:TEMP\IntuneWinAppUtil.exe"
        #An alias with the full path replaces the packaging tool
        function Invoke-FakePrepTool {}
        Set-Alias -Name $PrepTool -Value Invoke-FakePrepTool
    }
    AfterAll {
        $env:TEMP = $OldTemp
    }
    BeforeEach {
        Mock Invoke-FakePrepTool { "progress" }
        Mock Invoke-WebRequest { Set-Content $OutFile "tool" }
        Remove-Item $PrepTool -ErrorAction SilentlyContinue
    }

    It "runs the packaging tool without output" {
        New-IntuneWinFile "C:\Source" "setup.ps1" | Should -BeNullOrEmpty
        Should -Invoke Invoke-FakePrepTool -Times 1 -Exactly -ParameterFilter { "$args" -eq "-c C:\Source -s setup.ps1 -o C:\Source -q" }
    }

    It "downloads the packaging tool only if it is missing" {
        New-IntuneWinFile "C:\Source" "setup.ps1"
        New-IntuneWinFile "C:\Source" "setup.ps1"
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like "https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool/*" }
    }
}

Describe "New-WingetInstallPackage" {
    BeforeEach {
        $Folder = Join-Path $Location "Winget-Install-1.0"
        Remove-Item "$Location\Winget-Install*" -Recurse -ErrorAction SilentlyContinue
        Mock Get-GithubRepository {
            New-Item $Folder -ItemType Directory | Out-Null
            Set-Content "$Folder\winget-detect.ps1" "#Detection", "old", "rest"
        }
        Mock New-IntuneWinFile { Set-Content "$Folder\winget-install.intunewin" "package" }
    }

    It "creates the package once and the detection script for each app" {
        New-WingetInstallPackage "7zip.7zip" | Out-Null
        $Package = New-WingetInstallPackage "Contoso.App"
        $Package.IntuneWinFile | Should -Exist
        Get-Content $Package.DetectionScript | Should -Be "#Detection", '$AppToDetect = "Contoso.App"', "rest"
        Should -Invoke Get-GithubRepository -Times 1 -Exactly
        Should -Invoke New-IntuneWinFile -Times 1 -Exactly
    }

    It "reports if the package is missing" {
        Mock New-IntuneWinFile {}
        { New-WingetInstallPackage "7zip.7zip" } | Should -Throw "The .intunewin package could not be created."
    }
}

Describe "New-IntuneApp" {
    BeforeAll {
        function New-IntuneWin32AppDetectionRuleScript { param ($ScriptFile) }
        function New-IntuneWin32AppIcon { param ($FilePath) }
        function Add-IntuneWin32App { param ($DisplayName, $FilePath, $RequirementRule, $DetectionRule, $Icon) }
    }

    BeforeEach {
        $Culture = [cultureinfo]::CurrentCulture
        $Package = [pscustomobject]@{ IntuneWinFile = "C:\app.intunewin"; DetectionScript = "C:\detect.ps1" }
        Mock Import-Module {}
        Mock Set-IntuneAppArchitecture {}
        Mock New-IntuneWin32AppDetectionRuleScript { "detect $ScriptFile" }
        Mock New-IntuneWin32AppIcon { "icon $FilePath" }
        #The module also returns the header of a renewed token
        Mock Add-IntuneWin32App { @{ Authorization = "secret" }; [pscustomobject]@{ id = "123" } }
    }
    AfterEach {
        [cultureinfo]::CurrentCulture = $Culture
    }

    It "creates the app and only returns the app" {
        $App = @(New-IntuneApp $Package "C:\icon.png" @{ DisplayName = "7-Zip"; RequirementRule = "requirement" } @("x64", "arm64"))
        $App.Count | Should -Be 1
        $App[0].id | Should -Be "123"
        Should -Invoke Set-IntuneAppArchitecture -Times 1 -Exactly -ParameterFilter { $AppID -eq "123" -and "$Architectures" -eq "x64 arm64" }
        Should -Invoke Add-IntuneWin32App -Times 1 -Exactly -ParameterFilter {
            $DisplayName -eq "7-Zip" -and $FilePath -eq "C:\app.intunewin" -and $RequirementRule -eq "requirement" -and
            $DetectionRule -eq "detect C:\detect.ps1" -and $Icon -eq "icon C:\icon.png"
        }
    }

    It "works without an icon" {
        New-IntuneApp $Package $null @{ DisplayName = "7-Zip" } | Out-Null
        Should -Invoke New-IntuneWin32AppIcon -Times 0
        Should -Invoke Add-IntuneWin32App -Times 1 -Exactly -ParameterFilter { !$Icon }
    }
}

Describe "Set-IntuneAppArchitecture" {
    BeforeEach {
        $Global:AuthenticationHeader = @{ Authorization = "Bearer test"; ExpiresOn = [datetime]::UtcNow }
        Mock Start-Sleep {}
        Mock Invoke-RestMethod {}
    }
    AfterEach {
        $Global:AuthenticationHeader = $null
    }

    It "updates the app" {
        Set-IntuneAppArchitecture "123" "x64", "arm64"
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq "Patch" -and $Uri -like "https://graph.microsoft.com/*/mobileApps/123" -and $Headers.Authorization -eq "Bearer test" -and
            ($Body | ConvertFrom-Json).allowedArchitectures -eq "x64,arm64" -and ($Body | ConvertFrom-Json)."@odata.type" -eq "#microsoft.graph.win32LobApp"
        }
    }

    It "tries again and then warns, because the app already exists" {
        Mock Invoke-RestMethod { throw "Conflict" }
        Set-IntuneAppArchitecture "123" @("arm64") 3> $null
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly
        (Set-IntuneAppArchitecture "123" @("arm64") 3>&1) | Should -BeLike "*(arm64) could not be set*Conflict"
    }
}
