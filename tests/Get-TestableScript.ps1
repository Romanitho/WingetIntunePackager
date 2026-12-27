<#
.SYNOPSIS
Creates a copy of the app that tests can load, and returns its path

.DESCRIPTION
Running sources\WingetIntunePackager.ps1 installs modules and opens the GUI. The copy only defines the functions and
variables. The part after the last function becomes a function too: Invoke-ScriptMain. "Exit" becomes "throw", because it
would end the test run. All line numbers stay the same, so errors and code coverage point to the right line.
#>
param (
    $Path = (Join-Path (Split-Path -Parent $PSScriptRoot) "sources\WingetIntunePackager.ps1")
)

$Tokens = $ParseErrors = $null
$Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$Tokens, [ref]$ParseErrors)
if ($ParseErrors) {
    throw "$Path has syntax errors:`n$($ParseErrors -join "`n")"
}

$LastFunction = $Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } | Select-Object -Last 1
$Changes = @([pscustomobject]@{ Start = $LastFunction.Extent.EndOffset; End = $LastFunction.Extent.EndOffset; Text = "; function Invoke-ScriptMain {" })
foreach ($Exit in $Ast.FindAll({ $args[0] -is [System.Management.Automation.Language.ExitStatementAst] }, $true)) {
    $Changes += [pscustomobject]@{ Start = $Exit.Extent.StartOffset; End = $Exit.Extent.EndOffset; Text = "throw '$($Exit.Extent.Text)'" }
}

#Apply the changes from the end, so that the offsets stay valid
$Text = $Ast.Extent.Text
foreach ($Change in $Changes | Sort-Object -Property Start -Descending) {
    $Text = $Text.Substring(0, $Change.Start) + $Change.Text + $Text.Substring($Change.End)
}

$Folder = Join-Path ([System.IO.Path]::GetTempPath()) "WingetIntunePackager.Tests\$PID"
New-Item -ItemType Directory -Force -Path $Folder | Out-Null
$TestableScript = Join-Path $Folder "WingetIntunePackager.ps1"
[System.IO.File]::WriteAllText($TestableScript, "$Text`n}", (New-Object System.Text.UTF8Encoding $true))
$TestableScript
