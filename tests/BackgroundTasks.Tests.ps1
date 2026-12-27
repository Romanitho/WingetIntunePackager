BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"

    #There is no window that runs the timer
    function Wait-BackgroundTask {
        $Timeout = [datetime]::UtcNow.AddSeconds(60)
        while ($BackgroundTasks.Count) {
            if ([datetime]::UtcNow -gt $Timeout) {
                throw "The task did not end."
            }
            Start-Sleep -Milliseconds 50
            Complete-BackgroundTask
        }
    }
}

Describe "Start-BackgroundTask" {
    BeforeEach {
        $Seen = @{}
    }

    It "passes the parameters and returns the output" {
        Start-BackgroundTask "Test" { param ($Value) "got $Value" } @{ Value = "x" } { param ($Result, $ErrorText) $Seen.Result = @($Result)[0]; $Seen.Error = $ErrorText }
        Wait-BackgroundTask
        $Seen.Result | Should -Be "got x"
        $Seen.Error | Should -BeNullOrEmpty
    }

    It "knows the functions and variables of the app" {
        Start-BackgroundTask "Test" { $Location; Get-ManifestIcon "Icons:", "- IconUrl: https://example.com/a.png" } @{} { param ($Result) $Seen.Result = @($Result) }
        Wait-BackgroundTask
        $Seen.Result[0] | Should -Be $Location
        $Seen.Result[1].IconUrl | Should -Be "https://example.com/a.png"
    }

    It "only runs the callback of the newest task with the same name" {
        Start-BackgroundTask "Test" { "old" } @{} { $Seen.Old = $true }
        Start-BackgroundTask "Test" { "new" } @{} { $Seen.New = $true }
        Wait-BackgroundTask
        $Seen.Old | Should -BeNullOrEmpty
        $Seen.New | Should -BeTrue
    }
}

Describe "Stop-BackgroundTask" {
    It "ignores the result and ends the task" {
        $Seen = @{}
        Start-BackgroundTask "Test" { Start-Sleep 50 } @{} { $Seen.Completed = $true }
        Stop-BackgroundTask "Test"
        Wait-BackgroundTask
        $Seen.Completed | Should -BeNullOrEmpty
    }

    It "does nothing if there is no such task" {
        { Stop-BackgroundTask "Missing" } | Should -Not -Throw
    }
}

Describe "Complete-BackgroundTask" {
    It "returns errors and warnings as text" {
        $Seen = @{}
        Start-BackgroundTask "Test" { Write-Warning "careful"; throw "broken" } @{} { param ($Result, $ErrorText) $Seen.Error = $ErrorText }
        Wait-BackgroundTask
        $Seen.Error | Should -BeExactly "broken`ncareful"
    }

    It "uses the same timer for all tasks" {
        Start-BackgroundTask "Test" { 1 } @{} {}
        Wait-BackgroundTask
        $Timer = $BackgroundTimer
        Start-BackgroundTask "Test" { 1 } @{} {}
        Wait-BackgroundTask
        [object]::ReferenceEquals($Timer, $BackgroundTimer) | Should -BeTrue
    }

    It "allows a callback to start the next task" {
        $Seen = @{}
        Start-BackgroundTask "Test" { 1 } @{} {
            Start-BackgroundTask "Test" { 2 } @{} { param ($Result) $Seen.Result = @($Result)[0] }
        }
        Wait-BackgroundTask
        $Seen.Result | Should -Be 2
        $BackgroundTimer.IsEnabled | Should -BeFalse
    }
}
