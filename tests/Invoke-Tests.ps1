<#
.SYNOPSIS
Runs all unit tests and checks that every function of the app is tested

.DESCRIPTION
Runs on Windows, in Windows PowerShell 5.1 and in PowerShell 7. Needs Pester 5:
Install-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99.99 -Scope CurrentUser -Force -SkipPublisherCheck

.EXAMPLE
.\tests\Invoke-Tests.ps1

.EXAMPLE
.\tests\Invoke-Tests.ps1 -Path .\tests\Icons.Tests.ps1
Runs only one test file, without checking the coverage
#>
param (
    [string[]]$Path
)

#Every function needs tests that run at least this share of its commands. Some code only runs in one
#PowerShell edition or in the EXE, so 100 % is not always possible
$MinimumCoverage = 75
#Functions without tests. Do not add new functions here. An entry has to be removed once the function is tested or gone
$Untested = @(
    #Will be replaced by the wizard
    "Start-InstallGUI", "Show-ConnectionStatus", "Reset-IconPreview", "Invoke-IntunePackage"
)

$ErrorActionPreference = "Continue"
if ($PSVersionTable.PSEdition -eq "Core" -and !$IsWindows) {
    Write-Host "The tests only run on Windows." -ForegroundColor Red
    exit 1
}
Import-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99.99 -ErrorAction Stop

$TestableScript = & "$PSScriptRoot\Get-TestableScript.ps1"
$Configuration = New-PesterConfiguration
$Configuration.Run.Path = if ($Path) { $Path } else { $PSScriptRoot }
$Configuration.Run.PassThru = $true
$Configuration.Output.Verbosity = "Detailed"
if (!$Path) {
    $Configuration.CodeCoverage.Enabled = $true
    $Configuration.CodeCoverage.Path = $TestableScript
    $Configuration.CodeCoverage.OutputPath = Join-Path (Split-Path -Parent $TestableScript) "coverage.xml"
    #The coverage is checked for each function below
    $Configuration.CodeCoverage.CoveragePercentTarget = 0
}
$Result = Invoke-Pester -Configuration $Configuration
$Success = $Result.Result -eq "Passed"

if (!$Path) {
    $Ast = [System.Management.Automation.Language.Parser]::ParseFile($TestableScript, [ref]$null, [ref]$null)
    $Functions = $Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }
    Write-Host "`nCoverage by function (minimum: $MinimumCoverage %)"
    foreach ($Function in $Functions) {
        $InFunction = { $_.Line -ge $Function.Extent.StartLineNumber -and $_.Line -le $Function.Extent.EndLineNumber }
        $Missed = @($Result.CodeCoverage.CommandsMissed | Where-Object $InFunction)
        $Executed = @($Result.CodeCoverage.CommandsExecuted | Where-Object $InFunction)
        $Total = $Missed.Count + $Executed.Count
        $Percent = if ($Total) { [Math]::Floor(100 * $Executed.Count / $Total) } else { 0 }
        $Line = "{0,4} %  {1}" -f $Percent, $Function.Name
        if ($Missed) {
            $Line += "  (not run: line $(@($Missed.Line | Sort-Object -Unique) -join ', '))"
        }
        if ($Function.Name -in $Untested) {
            Write-Host "   -    $($Function.Name)  (listed as untested)" -ForegroundColor Yellow
        }
        elseif ($Percent -lt $MinimumCoverage) {
            Write-Host "$Line  Add tests for this function." -ForegroundColor Red
            $Success = $false
        }
        else {
            Write-Host $Line
        }
    }
    foreach ($Name in $Untested | Where-Object { $_ -notin $Functions.Name }) {
        Write-Host "$Name does not exist any more. Remove it from `$Untested in Invoke-Tests.ps1." -ForegroundColor Red
        $Success = $false
    }
}

Remove-Item -LiteralPath (Split-Path -Parent $TestableScript) -Recurse -Force -ErrorAction SilentlyContinue
if (!$Success) {
    Write-Host "`nThe tests failed." -ForegroundColor Red
    exit 1
}
Write-Host "`nAll tests passed." -ForegroundColor Green
exit 0
