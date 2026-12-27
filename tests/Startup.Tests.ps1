BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

#The checks at the top of the script depend on the PowerShell edition. Replace the edition to test both on each edition
Describe "Startup checks" {
    BeforeAll {
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile((& "$PSScriptRoot\Get-TestableScript.ps1"), [ref]$null, [ref]$null)
        $Checks = @($Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.IfStatementAst] })
        $PlatformCheck = $Checks[0].Extent.Text -replace '\$PSVersionTable\.PSEdition', '$Edition' -replace '\$IsWindows', '$OnWindows'
        $ModulePathCheck = $Checks[1].Extent.Text -replace '\$PSVersionTable\.PSEdition', '$Edition'
        $OldModulePath = $env:PSModulePath
    }
    AfterEach {
        $env:PSModulePath = $OldModulePath
    }

    It "stops with a message on macOS and Linux" {
        Mock Write-Host {}
        $Edition = "Core"
        $OnWindows = $false
        { . ([scriptblock]::Create($PlatformCheck)) } | Should -Throw "exit 1"
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like "*only runs on Windows*" }
    }

    It "continues on Windows in edition <_>" -ForEach "Core", "Desktop" {
        $Edition = $_
        $OnWindows = if ($_ -eq "Core") { $true }
        { . ([scriptblock]::Create($PlatformCheck)) } | Should -Not -Throw
    }

    It "removes the module paths of PowerShell 7 in Windows PowerShell" {
        $Edition = "Desktop"
        $env:PSModulePath = "C:\Users\me\Documents\PowerShell\Modules;C:\Program Files\PowerShell\7\Modules;C:\Program Files\WindowsPowerShell\Modules"
        . ([scriptblock]::Create($ModulePathCheck))
        $env:PSModulePath | Should -Be "C:\Program Files\WindowsPowerShell\Modules"
    }

    It "keeps the module paths in PowerShell 7" {
        $Edition = "Core"
        $env:PSModulePath = "C:\Program Files\PowerShell\7\Modules"
        . ([scriptblock]::Create($ModulePathCheck))
        $env:PSModulePath | Should -Be "C:\Program Files\PowerShell\7\Modules"
    }
}

#The part of the script after the last function, see Get-TestableScript.ps1
Describe "Invoke-ScriptMain" {
    BeforeAll {
        $OldInput = [Console]::InputEncoding
        $OldOutput = [Console]::OutputEncoding
        $OldPipe = $Global:OutputEncoding
        $OldProgress = $Global:ProgressPreference
    }
    AfterAll {
        [Console]::InputEncoding = $OldInput
        [Console]::OutputEncoding = $OldOutput
        $Global:OutputEncoding = $OldPipe
        $Global:ProgressPreference = $OldProgress
    }
    BeforeEach {
        $PopUpLabel = [pscustomobject]@{ Foreground = $null }
        $InstallerExitCode = 0
        Mock Start-PopUp {}
        Mock Close-PopUp {}
        Mock Start-Sleep {}
        Mock Wait-Installer {}
        Mock Import-Module {}
        Mock Start-Process { [pscustomobject]@{ ExitCode = $InstallerExitCode } }
        Mock Get-Module { [pscustomobject]@{ Version = [version]$IntuneWin32AppVers } } -ParameterFilter { $ListAvailable }
        Mock Get-PackageProvider { "nuget" }
        Mock Get-WIPLatestVersion {}
        Mock Get-WingetCmd {}
        Mock Start-InstallGUI {}
    }

    It "starts the app without installing anything if the module exists" {
        Remove-Item $Location -Recurse -ErrorAction SilentlyContinue
        Invoke-ScriptMain
        Should -Invoke Start-Process -Times 0 -ParameterFilter { $Verb -eq "RunAs" }
        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter { $Name -eq "IntuneWin32App" -and $RequiredVersion -eq $IntuneWin32AppVers }
        Should -Invoke Get-WIPLatestVersion -Times 1 -Exactly
        Should -Invoke Get-WingetCmd -Times 1 -Exactly
        Should -Invoke Start-InstallGUI -Times 1 -Exactly
        $Location | Should -Exist
    }

    It "removes the temp folder in the background at the end" {
        Invoke-ScriptMain
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { "$ArgumentList" -like "*Remove-Item $Location -Recurse*" }
    }

    It "installs the required version of the module" {
        Mock Get-Module { [pscustomobject]@{ Version = [version]"1.0.0" } } -ParameterFilter { $ListAvailable }
        Invoke-ScriptMain
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $Verb -eq "RunAs" -and "$ArgumentList" -like "*Install-Module -Name IntuneWin32App -RequiredVersion $IntuneWin32AppVers*" }
        #PowerShell 7 also installs NuGet
        $Installations = if ($PSVersionTable.PSEdition -eq "Core") { 2 } else { 1 }
        Should -Invoke Wait-Installer -Times $Installations -Exactly
        Should -Invoke Start-InstallGUI -Times 1 -Exactly
    }

    It "installs NuGet if it is missing" {
        Mock Get-Module {} -ParameterFilter { $ListAvailable }
        Mock Get-PackageProvider {}
        Invoke-ScriptMain
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { "$ArgumentList" -like "*Install-PackageProvider -Name nuget*" }
        Should -Invoke Wait-Installer -Times 2 -Exactly
    }

    It "exits if NuGet cannot be installed" {
        Mock Get-Module {} -ParameterFilter { $ListAvailable }
        Mock Get-PackageProvider {}
        $InstallerExitCode = 1
        { Invoke-ScriptMain } | Should -Throw "Exit 1"
        Should -Invoke Start-PopUp -Times 1 -Exactly -ParameterFilter { $Message -like "NuGet is not installed.*" }
        Should -Invoke Start-InstallGUI -Times 0
    }

    It "exits if the module cannot be installed" {
        Mock Get-Module {} -ParameterFilter { $ListAvailable }
        Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } } -ParameterFilter { "$ArgumentList" -like "*Install-Module*" }
        { Invoke-ScriptMain } | Should -Throw "Exit 1"
        Should -Invoke Start-PopUp -Times 1 -Exactly -ParameterFilter { $Message -like "IntuneWin32App PS Module is not installed.*" }
        Should -Invoke Start-InstallGUI -Times 0
    }
}
