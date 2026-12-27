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
