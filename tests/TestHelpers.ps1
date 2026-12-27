#Load this file in the BeforeAll block of each test file: . "$PSScriptRoot\TestHelpers.ps1"

#Load the functions and variables of the app without starting it
. (& "$PSScriptRoot\Get-TestableScript.ps1")

#The app loads these assemblies when it opens its first window
Add-Type -AssemblyName PresentationCore, WindowsBase

#Never touch the real settings and temp files of the user
$Script:SavedConfigFile = Join-Path $TestDrive "AppData\config.env"
$Script:Location = Join-Path $TestDrive "Location"
New-Item -ItemType Directory -Force -Path $Location | Out-Null

#winget is called with "& $Winget". Tests can mock this function
$Script:Winget = "Invoke-FakeWinget"
function Invoke-FakeWinget {
    throw "Mock Invoke-FakeWinget in this test."
}

function Get-OpenWindow {
    [System.Windows.PresentationSource]::CurrentSources | ForEach-Object { $_.RootVisual } | Where-Object { $_ -is [System.Windows.Window] }
}

#Run $Open, which shows a modal window. Once the window is open, run $Act with the window as argument and close the window
function Invoke-WithDialog ([scriptblock]$Open, [scriptblock]$Act) {

    $DialogState = @{ Error = $null; Opened = $false }
    $Callback = {
        try {
            $DialogState.Opened = $true
            & $Act (Get-OpenWindow | Select-Object -Last 1)
        }
        catch {
            $DialogState.Error = $_
        }
        finally {
            Get-OpenWindow | ForEach-Object { $_.Close() }
        }
    }
    $Operation = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::ApplicationIdle, [action]$Callback)
    try {
        & $Open
    }
    finally {
        $Operation.Abort() | Out-Null
    }
    if ($DialogState.Error) {
        throw $DialogState.Error
    }
    if (!$DialogState.Opened) {
        throw "No window was opened."
    }
}

function Invoke-Click ($Element) {

    $Event = switch ($Element) {
        { $_ -is [System.Windows.Documents.Hyperlink] } { [System.Windows.Documents.Hyperlink]::ClickEvent }
        { $_ -is [System.Windows.Controls.MenuItem] } { [System.Windows.Controls.MenuItem]::ClickEvent }
        default { [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent }
    }
    $Element.RaiseEvent((New-Object System.Windows.RoutedEventArgs $Event))
}

#Create the bytes of a PNG with one color
function New-TestPng ($Width = 32, $Height = 32) {

    $Pixels = New-Object byte[] ($Width * $Height * 4)
    for ($i = 0; $i -lt $Pixels.Length; $i++) {
        $Pixels[$i] = 255
    }
    $Bitmap = [System.Windows.Media.Imaging.BitmapSource]::Create($Width, $Height, 96, 96, [System.Windows.Media.PixelFormats]::Bgra32, $null, $Pixels, $Width * 4)
    $Encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $Encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($Bitmap))
    $Stream = New-Object System.IO.MemoryStream
    $Encoder.Save($Stream)
    , $Stream.ToArray()
}

#Create the bytes of an ICO file with one PNG frame for each size
function New-TestIco ([int[]]$Sizes) {

    $Frames = foreach ($Size in $Sizes) {
        , (New-TestPng $Size $Size)
    }
    $Stream = New-Object System.IO.MemoryStream
    $Writer = New-Object System.IO.BinaryWriter $Stream
    foreach ($Value in 0, 1, $Sizes.Count) {
        $Writer.Write([uint16]$Value)
    }
    $Offset = 6 + 16 * $Sizes.Count
    for ($i = 0; $i -lt $Sizes.Count; $i++) {
        foreach ($Value in $Sizes[$i], $Sizes[$i], 0, 0) {
            $Writer.Write([byte]$Value)
        }
        $Writer.Write([uint16]1)
        $Writer.Write([uint16]32)
        $Writer.Write([uint32]$Frames[$i].Length)
        $Writer.Write([uint32]$Offset)
        $Offset += $Frames[$i].Length
    }
    foreach ($Frame in $Frames) {
        $Writer.Write([byte[]]$Frame)
    }
    , $Stream.ToArray()
}

#The functions of the Intune modules that the app calls in the window. $FakeSignIn controls the result of the sign-in
$Script:FakeSignIn = @{ Account = "admin@contoso.com"; Minutes = 60; Warning = ""; Calls = @() }
function Connect-MSIntuneGraph {
    [CmdletBinding()]
    param ($TenantID, $ClientID, $RedirectUri, [switch]$Refresh, [switch]$Interactive)

    $FakeSignIn.Calls += @{ TenantID = $TenantID; Refresh = [bool]$Refresh; Interactive = [bool]$Interactive }
    if ($FakeSignIn.Warning) {
        Write-Warning $FakeSignIn.Warning
        return
    }
    $Global:AccessToken = [pscustomobject]@{ Account = [pscustomobject]@{ Username = $FakeSignIn.Account } }
    $Global:AccessTokenTenantID = $TenantID
    $Global:AuthenticationHeader = @{ ExpiresOn = [datetime]::UtcNow.AddMinutes($FakeSignIn.Minutes) }
    $Global:AuthenticationHeader
}
function Clear-MsalTokenCache {}

#Open the wizard and run $WizardAct while it is visible. The user is signed in, unless -SignedOut is used. Background tasks do not run: $BackgroundCalls has their arguments,
#and Complete-FakeTask calls OnCompleted of the last task with this name
function Invoke-WithWizard ([scriptblock]$WizardAct, [switch]$SignedOut) {

    $Script:BackgroundCalls = New-Object System.Collections.ArrayList
    Invoke-WithDialog { Start-InstallGUI } {
        try {
            if (!$SignedOut) {
                $Script:Connection = @{ Account = "admin@contoso.com"; ExpiresOn = [datetime]::UtcNow.AddHours(1) }
                Show-WizardPage "Select"
            }
            & $WizardAct
        }
        finally {
            #The window cannot be closed while an app is created
            $Wizard.Page = ""
        }
    }
}

function Complete-FakeTask ($Name, $Result, $ErrorText) {

    $Task = $BackgroundCalls | Where-Object { $_.Name -eq $Name } | Select-Object -Last 1
    if (!$Task) {
        throw "The task $Name was not started."
    }
    & $Task.OnCompleted $Result $ErrorText
}
