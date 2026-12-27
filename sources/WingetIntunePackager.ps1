<#
.SYNOPSIS
Package Winget App to Intune with Winget-Install

.DESCRIPTION
https://github.com/Romanitho/Winget-Intune-Packager
#>

#Requires -Version 5.1

#Works in Windows PowerShell 5.1 and in PowerShell 7, but the GUI, winget and the Intune packaging tool only exist on Windows
if ($PSVersionTable.PSEdition -eq "Core" -and -not $IsWindows) {
    Write-Host "Winget Intune Packager only runs on Windows. macOS and Linux are not supported." -ForegroundColor Red
    exit 1
}

#Windows PowerShell inherits the module paths of PowerShell 7 when it is started from there, but cannot use its modules
if ($PSVersionTable.PSEdition -eq "Desktop" -and $env:PSModulePath -match '\\PowerShell\\7|\\Microsoft\.PowerShell_') {
    $env:PSModulePath = ($env:PSModulePath -split ';' | Where-Object { $_ -notmatch '\\PowerShell\\|\\Microsoft\.PowerShell_' }) -join ';'
}

### APP INFO ###

#Winget Intune Packager version
$Script:WingetIntunePackager = "1.2.3"
#Winget-Install Github Link
$Script:WIGithubLink = "https://github.com/Romanitho/Winget-Install/archive/refs/tags/v1.11.3.zip"
#Winget Intune Packager Icon Base64
$Script:IconBase64 = [Convert]::FromBase64String("AAABAAEAEBAAAAAAAABoBAAAFgAAACgAAAAQAAAAIAAAAAEAIAAAAAAAQAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAUKEUwPHjCLECAzkRAgM5EQIDORECAzkRAgM5EQIDORECAzkRAgM5EPHjCOBQoRXwAAABQAAAAAAAAAABUoPpAyYZv9NWaj/zVmpP81ZqT/NWak/zVmpP81ZqT/NWak/zVmpP81ZqT/NWaj/zJgmv0TJDmtAAAAFAkQGC01ZZ/9MGWh/yFfl/8oY5z/IV+X/y5loP81aKT/W4S1/8XKz/+5vcL/ub3C/7m9wv99lLH/KU56/QYKD1wgOVZcOGyn/zFpov8eX5X/Lmeg/x5flf8vaKH/OGyn/2GKuf+2trb/n5+f/5+fn/+Tk5P/Z3uS/ypTf/8QHi2LJURjXzpxqv85cKn/Kmie/zlxqv8raJ//OHCo/zpxqv9Tg7X/obbM/5uxxv+QobP/d4eX/1Z0kv8sVoL/EiEwjCdHZl88daz/PHWs/zx1rP88daz/PHWs/zx1rP88daz/PHWs/zx1rP82apv/LlqE/y5ZhP8uWYT/LlmE/xMjMosrTGpfPnqv/z56r/8+eq//Pnqv/z56r/8+eq//Pnqv/z56r/84bp7/L12G/y9dhv8vXYb/L12G/y9dhv8VJTSKL1FtX0B/sv9Af7L/QH+y/0B/sv9Af7L/QH+y/0B/sv86cqD/MWGI/zFhiP8xYYj/MWGI/zFhiP8xYYj/Fyc1iTNWcF9DhLX/Q4S1/0OEtf9DhLX/Q4S1/0OEtf88dqL/M2SK/zNkiv8zZIr/M2SK/zNkiv8zZIr/M2SK/xkqN4g4WnJfRYi3/0WIt/9FiLf/RYi3/0WIt/9Girj/U5i3/1edu/83a4//NWiM/zVojP81aIz/NWiM/zdulP8fNUSHPF91X0eNuv9Hjbr/R426/0eNuv9Hjbr/SI67/1igvv9cpsP/OW+R/zZsjv82bI7/NmyO/zlylv9Girb/IzpIhUBjd19Jkb3/SZG9/0mRvf9Jkb3/SZG9/0uTvf9Yob7/XafD/zpyk/84b5D/OG+Q/zt1mP9Ij7n/SZG9/yU8SoRHaHpbS5a//0uWv/9Llr//S5a//0uWv/9Nl8D/WaO//12oxP88dpX/OXOS/z15mv9Kk7v/S5a//0uWv/8oPUl9QFRfIVuixvtOm8L/TpvC/06bwv9Om8L/T5zC/1mkwP9eqcX/PXmX/z58nP9Ml77/TpvC/06bwv9ZoMT8ExkdPwAAAAB4obZsY6jK+0+dw/9OnMP/TpzD/1Cdw/9apMD/XqnF/0GBn/9Nmb//TpzD/0+dw/9hpcf8OlFchQAAAAIAAAAAAAAAAEpdZyFhfIlbYXyKX2F8il9ifYpfZX+JX2eBil9he4hfYnyKX2J8il9bc39cHiYqKQAAAAAAAAAAgAEAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAAAwAMAAA==")
#UniGetUI icon database (maps package IDs to icon URLs)
$Script:IconDatabaseUrl = "https://raw.githubusercontent.com/Devolutions/UniGetUI/main/WebBasedData/screenshot-database-v2.json"
#Connection settings saved by the tool
$Script:SavedConfigFile = Join-Path ([Environment]::GetFolderPath("ApplicationData")) "WingetIntunePackager\config.env"
$Script:DefaultRedirectUri = "https://login.microsoftonline.com/common/oauth2/nativeclient"
#Temp folder
$Script:Location = "$Env:ProgramData\WingetIntunePackagerTemp"
#Load assemblies
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, PresentationFramework, Microsoft.VisualBasic
if ($PSVersionTable.PSEdition -eq "Desktop") {
    Add-Type -AssemblyName System.Web.Extensions
}
#Set IntuneWin32App Required Version
$IntuneWin32AppVers = "1.4.4"
#Lets a new Windows PowerShell process find its own modules, even if it is started from PowerShell 7
$ResetModulePath = "`$env:PSModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine');"

### FUNCTIONS ###

function Start-InstallGUI {

    ### FORM CREATION ###

    # Where is the GUI XAML file?
    $inputXML = @"
<Window x:Class="Winget_Intune_Packager.MainWindow"
        xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:d="http://schemas.microsoft.com/expression/blend/2008"
        xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
        xmlns:local="clr-namespace:Winget_Intune_Packager"
        mc:Ignorable="d"
        Title="Winget Intune Packager {0}" Height="437" Width="710" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen">
    <Grid>
        <Grid.Background>
            <SolidColorBrush Color="#FFF0F0F0"/>
        </Grid.Background>
        <Label x:Name="SearchLabel" Content="Search for an app on Winget Repo:" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="10,10,0,0"/>
        <TextBox x:Name="SearchTextBox" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="10,36,0,0" Width="570" Height="24" VerticalContentAlignment="Center"/>
        <Button x:Name="SearchButton" Content="Search" HorizontalAlignment="Right" VerticalAlignment="Top" Width="90" Height="24" Margin="0,36,10,0"/>
        <Label x:Name="SubmitLabel" Content="Select the matching Winget AppID (--id):" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="10,70,0,0"/>
        <Button x:Name="CheckButton" Content="Check" HorizontalAlignment="Right" VerticalAlignment="Top" Width="90" Height="24" Margin="0,96,10,0"/>
        <Button x:Name="IconButton" Content="Select Icon..." HorizontalAlignment="Right" Width="90" Height="24" Margin="0,250,10,0" VerticalAlignment="Top" IsEnabled="False">
            <Button.ContextMenu>
                <ContextMenu>
                    <MenuItem x:Name="IconFromFileMenuItem" Header="From file..."/>
                    <MenuItem x:Name="IconFromUrlMenuItem" Header="From URL..."/>
                    <MenuItem x:Name="IconFromClipboardMenuItem" Header="From clipboard"/>
                    <Separator/>
                    <MenuItem x:Name="IconSearchMenuItem" Header="Search in browser"/>
                </ContextMenu>
            </Button.ContextMenu>
        </Button>
        <Button x:Name="ClearButton" Content="Clear Icon" HorizontalAlignment="Right" Width="90" Height="24" Margin="0,279,10,0" VerticalAlignment="Top" IsEnabled="False"/>
        <Button x:Name="InstalledAppButton" Content="List installed" HorizontalAlignment="Right" VerticalAlignment="Bottom" Width="90" Height="24" Margin="0,0,10,10"/>
        <ComboBox x:Name="IDComboBox" HorizontalAlignment="Left" Margin="10,96,0,0" VerticalAlignment="Top" Width="340" Height="24" IsEditable="True"/>
        <Button x:Name="CloseButton" Content="Close" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,10" Width="90" Height="24"/>
        <Button x:Name="CreateButton" Content="Create" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,105,10" Width="90" Height="24" IsEnabled="False"/>
        <TextBlock x:Name="GithubLinkLabel" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="10,0,0,14">
            <Hyperlink NavigateUri="https://github.com/Romanitho/WingetIntunePackager">We are on GitHub</Hyperlink>
        </TextBlock>
        <Label x:Name="VersionLabel" Content="[Optional] Specify version (--version):" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="360,70,0,0"/>
        <TextBox x:Name="VersionTextBox" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="360,96,0,0" Width="220" Height="24" VerticalContentAlignment="Center"/>
        <Label x:Name="OverrideLabel" Content="[Optional] Specify arguments to pass directly to the installer (--override):" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="10,130,0,0"/>
        <TextBox x:Name="OverrideTextBox" VerticalAlignment="Top" Margin="10,156,0,0" Height="24" VerticalContentAlignment="Center" Width="570" HorizontalAlignment="Left"/>
        <Label x:Name="IntuneDescriptionLabel" Content="[Optional] Intune package description:" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="10,190,0,0"/>
        <TextBox x:Name="IntuneDescriptionTextBox" HorizontalAlignment="Left" Margin="10,216,0,0" Width="570" Height="48" VerticalScrollBarVisibility="Auto" TextWrapping="WrapWithOverflow" VerticalAlignment="Top"/>
        <CheckBox x:Name="WhitelistCheckbox" Content="Add to WAU WhiteList ?" HorizontalAlignment="Left" Margin="10,280,0,0" VerticalAlignment="Top"/>
        <Label x:Name="HelpWhitelistLabel" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="162,274,0,0">
            <Hyperlink NavigateUri="https://github.com/Romanitho/Winget-AutoUpdate#configurations">
                <Run Text="Help?"/>
            </Hyperlink>
        </Label>
        <Grid x:Name="GridIcon" VerticalAlignment="Top" HorizontalAlignment="Right" Width="90" Height="90" Margin="0,152,10,0" Background="White" AllowDrop="True">
            <TextBlock x:Name="IconHintTextBlock" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" FontSize="10" Foreground="Gray" Margin="4"/>
            <Image x:Name="AppIcon" Height="90" Width="90" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Grid>
        <Border VerticalAlignment="Top" Margin="10,314,10,0" Height="1" Background="#FFD0D0D0"/>
        <TextBlock x:Name="ConnectionStatusTextBlock" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="14,320,0,0" Text="Not connected" FontWeight="SemiBold" Foreground="#FFA4262C"/>
        <TextBlock x:Name="ConnectionDetailsTextBlock" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="14,336,0,0" MaxWidth="470" TextTrimming="CharacterEllipsis"/>
        <Button x:Name="SettingsButton" Content="Settings..." HorizontalAlignment="Right" VerticalAlignment="Top" Width="90" Height="24" Margin="0,324,105,0"/>
        <Button x:Name="ConnectButton" Content="Connect" HorizontalAlignment="Right" VerticalAlignment="Top" Width="90" Height="24" Margin="0,324,10,0"/>
        <Border VerticalAlignment="Top" Margin="10,356,10,0" Height="1" Background="#FFD0D0D0"/>
        <CheckBox x:Name="AllowUninstallCheckbox" Content="Allow Uninstall ?" HorizontalAlignment="Left" Margin="208,280,0,0" VerticalAlignment="Top"/>
        <CheckBox x:Name="InstallUserContextCheckbox" Content="Install User Context ?" HorizontalAlignment="Left" Margin="323,280,0,0" VerticalAlignment="Top"/>

    </Grid>
</Window>
"@
    #Create window
    $inputXML = $inputXML -replace 'mc:Ignorable="d"', '' -replace "x:N", 'N' -replace '^<Win.*', '<Window'
    [xml]$XAML = $inputXML -f $WingetIntunePackager

    #Read the form
    $Reader = (New-Object System.Xml.XmlNodeReader $xaml)
    $WingetIntunePackagerForm = [Windows.Markup.XamlReader]::Load($reader)
    $WingetIntunePackagerForm.Icon = $IconBase64

    #Store Form Objects In PowerShell
    $FormObjects = $xaml.SelectNodes("//*[@Name]")
    $FormObjects | ForEach-Object {
        Set-Variable -Name "$($_.Name)" -Value $WingetIntunePackagerForm.FindName($_.Name) -Scope Script
    }
    #Icon Dialog box
    $OpenIconDialog = New-Object System.Windows.Forms.OpenFileDialog
    $OpenIconDialog.Filter = "Image Files (*.png,*.jpg,*.jpeg,*.ico)|*.png;*.jpg;*.jpeg;*.ico"


    ### FORM ACTIONS ###

    $SearchButtonAction = {
        if ($SearchTextBox.Text) {
            $IDComboBox.Items.Clear()
            Start-PopUp "Searching..."
            $IDComboBox.Foreground = "Black"
            $IDComboBox.Tag = $null
            Reset-IconPreview
            $IntuneDescriptionTextBox.Text = $null
            $List = Get-WingetAppList $SearchTextBox.Text
            foreach ($L in $List) {
                $IDComboBox.Items.Add($L.ID)
            }
            $IDComboBox.SelectedIndex = 0
            Close-PopUp
        }
    }
    $SearchButton.add_click({
            & $SearchButtonAction
        })
    $SearchTextBox.add_keydown({
            if ($_.Key -eq "Enter") {
                & $SearchButtonAction
            }
        })

    $CheckButtonAction = {
        if ($IDComboBox.text) {
            $IntuneDescriptionTextBox.Text = ""
            Start-PopUp "Checking..."
            Get-WingetAppInfo $IDComboBox.Text $VersionTextBox.Text
            if ($AppInfo.id) {
                if ($AppInfo.Description) {
                    $IntuneDescriptionTextBox.Text = $AppInfo.Description
                }
                else {
                    $IntuneDescriptionTextBox.Text = $AppInfo.ShortDescription
                }
                $IDComboBox.Foreground = "Green"
                $IDComboBox.Tag = "Ok"
                $VersionTextBox.Foreground = "Green"
                $IconButton.IsEnabled = $true
                $ClearButton.IsEnabled = $true
                Show-AppIcon $AppInfo.IconMessage
                if ($ConnectionStatusTextBlock.Tag -eq "Ok") {
                    $CreateButton.IsEnabled = $true
                }
            }
            else {
                $IDComboBox.Foreground = "Red"
                $IDComboBox.Tag = $null
                $VersionTextBox.Foreground = "Red"
                Reset-IconPreview
                $CreateButton.IsEnabled = $false
            }
            Close-PopUp
        }
    }
    $CheckButton.add_click({
            & $CheckButtonAction
        })
    $VersionTextBox.add_keydown({
            if ($_.Key -eq "Enter") {
                & $CheckButtonAction
            }
        })
    $IDComboBox.add_keydown({
            if ($_.Key -eq "Enter") {
                & $CheckButtonAction
            }
        })

    $IconButton.add_click({
            $IconButton.ContextMenu.PlacementTarget = $IconButton
            $IconButton.ContextMenu.Placement = "Bottom"
            $IconButton.ContextMenu.IsOpen = $true
        })

    $IconFromFileMenuItem.add_click({
            $response = $OpenIconDialog.ShowDialog() # $response can return OK or Cancel
            if ( $response -eq 'OK' ) {
                Set-AppIcon { Get-ImageFromFile $OpenIconDialog.FileName }
            }
        })

    $IconFromUrlMenuItem.add_click({
            $IconUrl = [Microsoft.VisualBasic.Interaction]::InputBox("Image URL (PNG, JPG or ICO):", "Load icon from URL")
            if (-not [string]::IsNullOrWhiteSpace($IconUrl)) {
                Set-AppIcon { Get-ImageFromUrl $IconUrl }
            }
        })

    $IconFromClipboardMenuItem.add_click({
            Set-AppIcon { Get-ImageFromDataObject ([System.Windows.Clipboard]::GetDataObject()) }
        })

    $IconSearchMenuItem.add_click({
            $Query = [uri]::EscapeDataString("$($AppInfo.PackageName) logo png")
            Open-Url "https://www.google.com/search?udm=2&q=$Query"
        })

    $GridIcon.add_DragOver({
            if ($IconButton.IsEnabled) {
                $_.Effects = "Copy"
            }
            else {
                $_.Effects = "None"
            }
            $_.Handled = $true
        })

    $GridIcon.add_Drop({
            if ($IconButton.IsEnabled) {
                $DroppedData = $_.Data
                Set-AppIcon { Get-ImageFromDataObject $DroppedData }
            }
            $_.Handled = $true
        })

    $ClearButton.add_click({
            $AppInfo.Icon = $null
            Show-AppIcon
        })

    #Open the settings dialog and use the saved values. Changed values require a new sign-in
    $SettingsAction = {
        param ($Message, $MessageType)
        $NewSettings = Show-ConnectionSettings $WingetIntunePackagerForm $Script:ConnectionSettings $Message $MessageType
        if ($NewSettings) {
            $Changed = @("TenantId", "ClientId", "RedirectUri" | Where-Object { $NewSettings.$_ -cne $Script:ConnectionSettings.$_ })
            $Script:ConnectionSettings = $NewSettings
            $Script:ConnectionSettingsError = $null
            if ($ConnectionStatusTextBlock.Tag -ne "Ok") {
                Show-ConnectionStatus
            }
            elseif ($Changed) {
                Show-ConnectionStatus -Message "Not connected. The settings have changed."
            }
        }
    }
    $SettingsButton.add_click({
            if ($Script:ConnectionSettingsError) {
                & $SettingsAction $Script:ConnectionSettingsError "Error"
            }
            elseif ($ConnectionStatusTextBlock.Tag -eq "Ok") {
                & $SettingsAction "You are connected. If you save different values, you have to connect again." "Warning"
            }
            else {
                & $SettingsAction
            }
        })

    $ConnectButtonAction = {
        if ($Script:ConnectionSettingsError) {
            & $SettingsAction $Script:ConnectionSettingsError "Error"
            return
        }
        if ((Test-ConnectionSettings $Script:ConnectionSettings).Count) {
            & $SettingsAction "Enter the connection settings first. You can connect once they are saved." "Warning"
            return
        }
        Start-PopUp "Connecting..."
        $ConnectionStatus = Connect-MSIntuneGraph -TenantID $Script:ConnectionSettings.TenantId -ClientID $Script:ConnectionSettings.ClientId -RedirectUri $Script:ConnectionSettings.RedirectUri
        Show-ConnectionStatus -ExpiresOn $ConnectionStatus.ExpiresOn
        Close-PopUp
    }
    $ConnectButton.add_click({
            & $ConnectButtonAction
        })

    $HelpWhitelistLabel.Add_PreviewMouseDown({
            Open-Url "https://github.com/Romanitho/Winget-AutoUpdate#configurations"
        })

    $CreateButton.add_click({
            Start-PopUp "Creating app to Intune... Please wait"
            $AppConfig = $($AppInfo.id)
            $InstallUserContext = "system"
            if ($VersionTextBox.Text) {
                $AppConfig += " --version $($VersionTextBox.Text)"
            }
            if ($OverrideTextBox.Text) {
                $AppConfig += " --override \""$($OverrideTextBox.Text)\"""
            }
            $InstallCmd = """%systemroot%\sysnative\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -ExecutionPolicy Bypass -File winget-install.ps1 -AppIDs ""$AppConfig"""
            if ($WhitelistCheckbox.IsChecked) {
                $InstallCmd += " -WAUWhiteList"
            }
            if ($InstallUserContextCheckbox.IsChecked) {
                $InstallUserContext = "user"
            }
            $Win32AppArgs = @{
                "Description"          = $IntuneDescriptionTextBox.Text
                "AppVersion"           = $VersionTextBox.Text
                "Notes"                = $WIGithubLink
                "InstallCommandLine"   = $InstallCmd
                "UninstallCommandLine" = """%systemroot%\sysnative\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -ExecutionPolicy Bypass -File winget-install.ps1 -AppIDs ""$($AppInfo.id)"" -Uninstall"
                "Verbose"              = $false
                "AllowAvailableUninstall" = $AllowUninstallCheckbox.IsChecked
                "InstallExperience" = $InstallUserContext
            }
            Invoke-IntunePackage $Win32AppArgs -WarningVariable warning

            if (-not $warning) {
                $AppInfo = @()
                $SearchTextBox.Text = ""
                $IDComboBox.Text = ""
                $IDComboBox.Items.Clear()
                $VersionTextBox.Text = ""
                $OverrideTextBox.Text = ""
                $IntuneDescriptionTextBox.Text = ""
                $WhitelistCheckbox.IsChecked = $false
                $AllowUninstallCheckbox.IsChecked = $false
                $InstallUserContextCheckbox.IsChecked = $false
                $CreateButton.IsEnabled = $false
                Reset-IconPreview
                Close-PopUp
            }

            if ($warning) {
                Start-PopUp (@($warning) -join "`n")
            }
        })

    $GithubLinkLabel.Add_PreviewMouseDown({
            Open-Url "https://github.com/Romanitho/WingetIntunePackager"
        })

    $CloseButton.add_click({
            $WingetIntunePackagerForm.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $WingetIntunePackagerForm.Close()
        })

    # Load the connection settings at startup. If this fails, the settings dialog shows the reason
    $Script:ConnectionSettingsError = $null
    try {
        $Script:ConnectionSettings = Read-ConnectionSettings
    }
    catch {
        $Script:ConnectionSettings = New-ConnectionSettings
        $Script:ConnectionSettingsError = $_.Exception.Message
    }
    Show-ConnectionStatus

    # Shows the form
    $WingetIntunePackagerForm.ShowDialog() | Out-Null
    $WingetIntunePackagerForm = $null
}

#Show in the main window whether the user is connected. Create needs a connection and a checked app
function Show-ConnectionStatus {
    param ($ExpiresOn, $Message = "Not connected")

    if ($ExpiresOn) {
        $ConnectionStatusTextBlock.Text = "Connected"
        $ConnectionStatusTextBlock.Foreground = "#FF0B6A0B"
        $ConnectionStatusTextBlock.Tag = "Ok"
        $ConnectionDetailsTextBlock.Text = "Connection expires on: $($ExpiresOn.ToLocalTime())"
    }
    else {
        $ConnectionStatusTextBlock.Text = $Message
        $ConnectionStatusTextBlock.Foreground = "#FFA4262C"
        $ConnectionStatusTextBlock.Tag = $null
        if ($Script:ConnectionSettingsError) {
            $ConnectionDetailsTextBlock.Text = "The connection settings could not be read. Select Settings for details."
        }
        elseif ((Test-ConnectionSettings $Script:ConnectionSettings).Count) {
            $ConnectionDetailsTextBlock.Text = "The connection settings are missing or incomplete."
        }
        else {
            $ConnectionDetailsTextBlock.Text = "Select Connect to sign in to tenant $($Script:ConnectionSettings.TenantId)"
        }
    }
    $CreateButton.IsEnabled = $ConnectionStatusTextBlock.Tag -eq "Ok" -and $IDComboBox.Tag -eq "Ok"
}

function New-ConnectionSettings ($TenantId, $ClientId, $RedirectUri) {

    if ([string]::IsNullOrWhiteSpace($RedirectUri)) {
        $RedirectUri = $DefaultRedirectUri
    }
    [pscustomobject]@{
        TenantId    = "$TenantId".Trim()
        ClientId    = "$ClientId".Trim()
        RedirectUri = "$RedirectUri".Trim()
    }
}

#Where config.env can be, in this order: saved by the tool, next to the tool, in the current folder
function Get-ConfigFile {

    #A compiled EXE has no script folder
    $AppFolder = $PSScriptRoot
    if (!$AppFolder) {
        $AppFolder = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
    }
    $SavedConfigFile
    Join-Path $AppFolder "config.env"
    Join-Path (Get-Location -PSProvider FileSystem).ProviderPath "config.env"
}

#Returns empty settings if there is no config.env. Throws if the file cannot be read
function Read-ConnectionSettings {

    $ConfigFile = Get-ConfigFile | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (!$ConfigFile) {
        return New-ConnectionSettings
    }
    try {
        $Content = Get-Content -LiteralPath $ConfigFile -Raw -ErrorAction Stop
        $Config = @{}
        if ($Content) {
            $Config = ConvertFrom-StringData $Content -ErrorAction Stop
        }
    }
    catch {
        throw "The configuration file could not be read:`n$ConfigFile`n$($_.Exception.Message)"
    }
    New-ConnectionSettings $Config.tenant_id $Config.client_id $Config.redirect_uri |
        Add-Member -NotePropertyName Source -NotePropertyValue $ConfigFile -PassThru
}

function Save-ConnectionSettings ($Settings) {

    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $SavedConfigFile) -ErrorAction Stop | Out-Null
    $Lines = "tenant_id=$($Settings.TenantId)", "client_id=$($Settings.ClientId)", "redirect_uri=$($Settings.RedirectUri)"
    [System.IO.File]::WriteAllLines($SavedConfigFile, [string[]]$Lines)
}

#Returns an error message for each invalid value, or an empty table
function Test-ConnectionSettings ($Settings) {

    $Guid = '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
    $Errors = @{}
    if (!$Settings.TenantId) {
        $Errors.TenantId = "Enter the tenant ID."
    }
    elseif ($Settings.TenantId -notmatch $Guid -and $Settings.TenantId -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') {
        $Errors.TenantId = "This is not a tenant ID. Enter the ID or a domain like contoso.onmicrosoft.com."
    }
    if (!$Settings.ClientId) {
        $Errors.ClientId = "Enter the client ID."
    }
    elseif ($Settings.ClientId -notmatch $Guid) {
        $Errors.ClientId = "This is not a client ID. It looks like 00000000-0000-0000-0000-000000000000."
    }
    if ($Settings.RedirectUri -notmatch '^[a-z][a-z0-9+.-]*://[^\s\\]+$') {
        $Errors.RedirectUri = "Enter a full address, for example http://localhost."
    }
    $Errors
}

#Dialog for the connection settings. Returns the saved settings, or nothing if the user cancels
function Show-ConnectionSettings ($Owner, $Settings, $Message, $MessageType) {

    [xml]$XAML = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    Title="Connection settings" Width="620" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner" Background="#FFF0F0F0">
    <StackPanel>
        <StackPanel Margin="20,16,20,18">
            <Border Name="MessageBorder" BorderThickness="1" Padding="10,8" Margin="0,0,0,12" Visibility="Collapsed">
                <TextBlock Name="MessageText" TextWrapping="Wrap"/>
            </Border>
            <DockPanel>
                <TextBlock DockPanel.Dock="Right"><Hyperlink Name="TenantHelpLink">Where do I find this?</Hyperlink></TextBlock>
                <TextBlock Text="Tenant ID"/>
            </DockPanel>
            <TextBox Name="TenantIdBox" AutomationProperties.Name="Tenant ID" Height="24" Margin="0,4,0,0" VerticalContentAlignment="Center"/>
            <TextBlock Name="TenantIdError" Foreground="#FFA4262C" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
            <TextBlock Text="Client ID" Margin="0,12,0,0"/>
            <TextBox Name="ClientIdBox" AutomationProperties.Name="Client ID" Height="24" Margin="0,4,0,0" VerticalContentAlignment="Center"/>
            <TextBlock Name="ClientIdError" Foreground="#FFA4262C" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
            <DockPanel Margin="0,12,0,0">
                <TextBlock DockPanel.Dock="Right"><Hyperlink Name="DefaultUriLink">Use default</Hyperlink></TextBlock>
                <TextBlock Text="Redirect URI"/>
            </DockPanel>
            <TextBox Name="RedirectUriBox" AutomationProperties.Name="Redirect URI" Height="24" Margin="0,4,0,0" VerticalContentAlignment="Center"/>
            <TextBlock Name="RedirectUriError" Foreground="#FFA4262C" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
            <StackPanel Orientation="Horizontal" Margin="0,16,0,0">
                <Button Name="ReloadButton" Content="Reload config" Width="100" Height="24"/>
                <TextBlock Text="Reads the values from config.env again." VerticalAlignment="Center" Margin="12,0,0,0"/>
            </StackPanel>
        </StackPanel>
        <Border BorderBrush="#FFD0D0D0" BorderThickness="0,1,0,0" Padding="20,10">
            <DockPanel>
                <Button Name="CancelButton" DockPanel.Dock="Right" Content="Cancel" Width="90" Height="24" Margin="5,0,0,0" IsCancel="True"/>
                <Button Name="SaveButton" DockPanel.Dock="Right" Content="Save" Width="90" Height="24" IsDefault="True"/>
                <TextBlock Text="Saved in %APPDATA%\WingetIntunePackager\config.env" Foreground="#FF595959" VerticalAlignment="Center"/>
            </DockPanel>
        </Border>
    </StackPanel>
</Window>
'@
    $Dialog = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $XAML))
    $Dialog.Icon = $IconBase64
    $Dialog.Owner = $Owner
    $Fields = "TenantId", "ClientId", "RedirectUri"
    #Shared with the event handlers. Result stays empty until the settings are saved
    $State = @{ Result = $null }

    $ShowMessage = {
        param ($Text, $Type)
        $Colors = @{ Info = "#FFE5F1FB", "#FF0067C0"; Warning = "#FFFFF4CE", "#FFC9A500"; Error = "#FFFDE7E9", "#FFA4262C" }
        $Dialog.FindName("MessageText").Text = $Text
        $MessageBorder = $Dialog.FindName("MessageBorder")
        if ($Text) {
            $MessageBorder.Background, $MessageBorder.BorderBrush = $Colors[$Type]
            $MessageBorder.Visibility = "Visible"
        }
        else {
            $MessageBorder.Visibility = "Collapsed"
        }
    }
    $ShowSettings = {
        param ($Values)
        foreach ($Field in $Fields) {
            $Dialog.FindName("${Field}Box").Text = $Values.$Field
        }
    }

    #Each text box keeps its error text block in Tag. The error disappears when the value changes
    foreach ($Field in $Fields) {
        $Box = $Dialog.FindName("${Field}Box")
        $Box.Tag = $Dialog.FindName("${Field}Error")
        $Box.add_TextChanged({
                $this.Tag.Visibility = "Collapsed"
                $this.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
            })
    }

    $Dialog.FindName("TenantHelpLink").add_Click({
            Open-Url "https://learn.microsoft.com/entra/fundamentals/how-to-find-tenant"
        })
    $Dialog.FindName("DefaultUriLink").add_Click({
            $Dialog.FindName("RedirectUriBox").Text = $DefaultRedirectUri
        })
    $Dialog.FindName("ReloadButton").add_Click({
            try {
                $Reloaded = Read-ConnectionSettings
                if ($Reloaded.Source) {
                    & $ShowSettings $Reloaded
                    & $ShowMessage "Values reloaded from $($Reloaded.Source). Select Save to use them." "Info"
                }
                else {
                    & $ShowMessage "No config.env was found. Your entries have not been changed." "Error"
                }
            }
            catch {
                & $ShowMessage "$($_.Exception.Message)`nYour entries have not been changed." "Error"
            }
        })
    $Dialog.FindName("SaveButton").add_Click({
            #Do not use New-ConnectionSettings here, because it replaces an empty redirect URI
            $Entered = [pscustomobject]@{}
            foreach ($Field in $Fields) {
                $Entered | Add-Member -NotePropertyName $Field -NotePropertyValue $Dialog.FindName("${Field}Box").Text.Trim()
            }
            $Errors = Test-ConnectionSettings $Entered
            if ($Errors.Count) {
                & $ShowMessage
                foreach ($Field in $Fields | Where-Object { $Errors[$_] }) {
                    $Box = $Dialog.FindName("${Field}Box")
                    $Box.BorderBrush = "#FFA4262C"
                    $Box.Tag.Text = $Errors[$Field]
                    $Box.Tag.Visibility = "Visible"
                }
                $FirstInvalid = $Fields | Where-Object { $Errors[$_] } | Select-Object -First 1
                $Dialog.FindName("${FirstInvalid}Box").Focus() | Out-Null
                return
            }
            try {
                Save-ConnectionSettings $Entered
            }
            catch {
                & $ShowMessage "The settings could not be saved:`n$($_.Exception.GetBaseException().Message)" "Error"
                return
            }
            $State.Result = $Entered
            $Dialog.DialogResult = $true
        })

    & $ShowSettings $Settings
    if ($Message) {
        & $ShowMessage $Message $MessageType
    }
    $Dialog.FindName("TenantIdBox").Focus() | Out-Null
    $Dialog.ShowDialog() | Out-Null
    $State.Result
}

#Open a URL in the default browser
function Open-Url ($Url) {

    Start-Process -FilePath $Url
}

Function Start-PopUp ($Message) {

    if (!$PopUpWindow) {

        #Create window
        $inputXML = @"
<Window x:Class="Winget_Intune_Packager.PopUp"
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    xmlns:d="http://schemas.microsoft.com/expression/blend/2008"
    xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
    xmlns:local="clr-namespace:Winget_Intune_Packager"
    mc:Ignorable="d"
    Title="Winget Intune Packager $WingetIntunePackager" ResizeMode="NoResize" WindowStartupLocation="CenterScreen" Topmost="True" Width="280" MinHeight="130" SizeToContent="Height">
    <Grid>
        <TextBlock x:Name="PopUpLabel" HorizontalAlignment="Center" VerticalAlignment="Center" TextWrapping="Wrap" Margin="20"/>
    </Grid>
</Window>
"@

        [xml]$XAML = $inputXML -replace 'mc:Ignorable="d"', '' -replace "x:N", 'N' -replace '^<Win.*', '<Window'

        #Read the form
        $Reader = (New-Object System.Xml.XmlNodeReader $xaml)
        $Script:PopUpWindow = [Windows.Markup.XamlReader]::Load($reader)
        $PopUpWindow.Icon = $IconBase64

        #Store Form Objects In PowerShell
        $XAML.SelectNodes("//*[@Name]") | ForEach-Object {
            Set-Variable -Name "$($_.Name)" -Value $PopUpWindow.FindName($_.Name) -Scope Script
        }

        $PopUpWindow.Show()
    }
    #Message to display
    $PopUpLabel.Text = $Message
    #Update PopUp
    $PopUpWindow.Dispatcher.Invoke([action] {}, "Render")
}

Function Close-PopUp {
    $Script:PopUpWindow.Close()
    $Script:PopUpWindow = $null
}

function Get-GithubRepository ($Url) {

    # Force to create a zip file
    $ZipFile = "$Location\temp.zip"
    New-Item $ZipFile -ItemType File -Force | Out-Null

    # Download the zip
    Invoke-RestMethod -Uri $Url -OutFile $ZipFile

    # Extract Zip File
    Expand-Archive -Path $ZipFile -DestinationPath $Location -Force
    Get-ChildItem -Path $Location -Recurse | Unblock-File

    # remove the zip file
    Remove-Item -Path $ZipFile -Force
}

function Get-WingetCmd {

    #WinGet Path (if User/Admin context)
    $UserWingetPath = Get-Command winget.exe -ErrorAction SilentlyContinue
    #WinGet Path (if system context)
    $SystemWingetPath = Resolve-Path "C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe"

    #Get Winget Location in User/Admin context
    if ($UserWingetPath) {
        $Script:Winget = $UserWingetPath.Source
    }
    #Get Winget Location in System context
    elseif ($SystemWingetPath) {
        #If multiple version, pick last one
        $Script:Winget = $SystemWingetPath[-1].Path
    }
    else {
        Write-Host "WinGet is not installed!"
        break
    }

}

function Get-WingetAppList ($SearchApp) {
    class Software {
        [string]$Name
        [string]$Id
    }

    #Check if App and Version exists
    if ($SearchApp.Length -lt "2") {
        Write-Host "Please enter at least 2 characters"
        return
    }

    #Search for winget apps
    $AppResult = & $Winget search $SearchApp --accept-source-agreements --source winget

    #Start Convertion of winget format to an array. Check if "-----" exists
    if (!($AppResult -match "-----")) {
        Write-Host "No application found."
        return
    }

    #Split winget output to lines
    $lines = $AppResult -split "\r?\n" | Where-Object { $_ }

    # Find the line that starts with "------"
    $fl = 0
    while (-not $lines[$fl].StartsWith("-----")) {
        $fl++
    }

    $fl = $fl - 1

    #Get header titles
    $index = $lines[$fl] -split '\s+'

    # Line $fl has the header, we can find char where we find ID and Version
    $idStart = $lines[$fl].IndexOf($index[1])
    $versionStart = $lines[$fl].IndexOf($index[2])

    # Now cycle in real package and split accordingly
    $searchList = @()
    For ($i = $fl + 2; $i -le $lines.Length; $i++) {
        $line = $lines[$i]
        if ($line.Length -gt ($sourceStart + 5)) {
            $software = [Software]::new()
            $software.Name = $line.Substring(0, $idStart).TrimEnd()
            $software.Id = $line.Substring($idStart, $versionStart - $idStart).TrimEnd()
            #add formated soft to list
            $searchList += $software
        }
    }
    return $searchList
}

function Get-WingetAppInfo ($AppID, $AppVersion) {

    $Script:AppInfo = @{}

    #Search for winget apps
    if ($AppVersion) {
        $AppResult = & $Winget show $AppID --source winget --version $AppVersion --accept-source-agreements
    }
    else {
        $AppResult = & $Winget show $AppID --source winget --accept-source-agreements
    }

    #Check if App and Version exists
    if (!($AppResult.ToLower() -match $AppID.ToLower())) {
        Write-Host "No application found."
        return
    }

    #Split winget output to lines
    $lines = $AppResult -split "\r?\n" | Where-Object { $_ }

    #Find the line that contains AppID (should be 1st line)
    $fl = 0
    while (-not $lines[$fl].ToLower().Contains($AppID.ToLower())) {
        $fl++
    }

    #Get App ID
    $AppInfo.ID = ($lines[$fl] -split "[\[\]]")[1]

    #Get App Version
    if (!$AppVersion) {
        $AppVersion = $lines[$fl + 1].Split(":", 2)[1].Trim()
    }
    $AppInfo.Version = $AppVersion

    #Get Other App info from online yaml (and in local if exists)
    $AppUrl = ($AppInfo.ID).Replace(".", "/")
    $AppFirstChar = $AppID.Substring(0, 1).ToLower()
    $url = "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/$($AppFirstChar)/$($AppUrl)/$($AppVersion)/$($AppInfo.ID).locale.{0}.yaml"
    #Localized manifests can be incomplete, so read en-US first and let the localized values override it
    $OtherInfo = @()
    foreach ($Locale in @("en-US", (Get-UICulture).Name) | Select-Object -Unique) {
        try {
            $Manifest = Invoke-WebRequest -UseBasicParsing -Uri ($url -f $Locale)
            $OtherInfo += $Manifest.Content -split "\r?\n" | Where-Object { $_ }
        }
        catch {
            Write-Verbose "No $Locale manifest: $_"
        }
    }

    #Get App info from manifest
    for ($i = 0; $i -lt $OtherInfo.Count; $i++) {
        if ($OtherInfo[$i] -like "Publisher:*") {
            $AppInfo.Publisher = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
        if ($OtherInfo[$i] -like "PackageName:*") {
            $AppInfo.PackageName = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
        if ($OtherInfo[$i] -like "ShortDescription:*") {
            $AppInfo.ShortDescription = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
        if ($OtherInfo[$i] -like "Description:*") {
            $AppInfo.Description = $OtherInfo[$i].Split(":", 2)[1].Trim()
            while ($OtherInfo[$i + 1].StartsWith(" ")) {
                $AppInfo.Description += $OtherInfo[$i + 1].Trim() + " "
                $i++
            }
        }
        if ($OtherInfo[$i] -like "PackageUrl:*") {
            $AppInfo.PackageUrl = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
        if ($OtherInfo[$i] -like "PrivacyUrl:*") {
            $AppInfo.PrivacyUrl = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
        if ($OtherInfo[$i] -like "Author:*") {
            $AppInfo.Author = $OtherInfo[$i].Split(":", 2)[1].Trim()
        }
    }

    if (!$AppInfo.PackageName) {
        $AppInfo.PackageName = $AppInfo.ID
    }

    #Get app icon
    Find-AppIcon @(Get-ManifestIcon $OtherInfo)
}

### ICON FUNCTIONS ###

#Read the optional "Icons" list of a winget locale manifest, best icon first
function Get-ManifestIcon ($ManifestLines) {

    $Icons = @()
    $InIcons = $false
    foreach ($Line in $ManifestLines) {
        if ($Line -match '^Icons:\s*$') {
            $InIcons = $true
        }
        elseif ($InIcons -and $Line -match '^\s*(-\s+)?(Icon\w+):\s*(.+?)\s*$') {
            if ($Matches[1]) {
                $Icons += @{}
            }
            if ($Icons) {
                $Icons[-1][$Matches[2]] = $Matches[3].Trim("'", '"')
            }
        }
        elseif ($Line -match '^[^\s#-]') {
            $InIcons = $false
        }
    }

    #Prefer icons that are not made for a special theme, then the highest resolution
    $Icons | Where-Object { $_.IconUrl } | Sort-Object -Property @(
        @{ Expression = { [string]::IsNullOrEmpty($_.IconTheme) -or $_.IconTheme -eq "default" }; Descending = $true }
        @{ Expression = { if ($_.IconResolution -match '^(\d+)x') { [int]$Matches[1] } else { 0 } }; Descending = $true }
    )
}

#Get the icon URL of a package from the UniGetUI icon database
function Get-IconDatabaseUrl ($AppID) {

    #Download the database only once per session
    if (!$Script:IconDatabase) {
        $Json = (Invoke-WebRequest -UseBasicParsing -Uri $IconDatabaseUrl -TimeoutSec 30).Content
        #Some keys only differ in case, which ConvertFrom-Json only supports with -AsHashtable (PowerShell 7)
        if ($PSVersionTable.PSEdition -eq "Core") {
            $Script:IconDatabase = ($Json | ConvertFrom-Json -AsHashtable)["icons_and_screenshots"]
        }
        else {
            $Serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
            $Serializer.MaxJsonLength = [int]::MaxValue
            $Script:IconDatabase = $Serializer.DeserializeObject($Json)["icons_and_screenshots"]
        }
    }

    #Generic entries use the ID without publisher, in lower case and with dashes
    $GenericID = ($AppID -replace '^[^.]+\.', '').ToLowerInvariant() -replace '[._ ]', '-'
    foreach ($Key in "Winget.$AppID", $AppID, $GenericID) {
        if ($IconDatabase.ContainsKey($Key) -and $IconDatabase[$Key]["icon"]) {
            #Wikimedia only serves thumbnails in fixed sizes, but the database also uses others
            return $IconDatabase[$Key]["icon"] -replace '^(https://upload\.wikimedia\.org/.+/thumb/.+/[^/]*?)\d+px-([^/]+)$', '${1}330px-$2'
        }
    }
}

#Try all icon sources and store the first usable icon in $AppInfo
function Find-AppIcon ($ManifestIcons) {

    $AppInfo.IconMessage = "No icon found. Drop an image here."

    foreach ($ManifestIcon in $ManifestIcons) {
        try {
            $AppInfo.Icon = Save-AppIcon (Get-ImageFromUrl $ManifestIcon.IconUrl $ManifestIcon.IconSha256)
            return
        }
        catch {
            $AppInfo.IconMessage = "Icon could not be loaded. Drop an image here."
        }
    }

    try {
        $IconUrl = Get-IconDatabaseUrl $AppInfo.ID
        if ($IconUrl) {
            $AppInfo.Icon = Save-AppIcon (Get-ImageFromUrl $IconUrl)
        }
    }
    catch {
        $AppInfo.IconMessage = "Icon could not be loaded. Drop an image here."
    }
}

#Decode image data (PNG, JPG, ICO...) and return its largest frame
function ConvertTo-Image ([byte[]]$Bytes) {

    $Stream = New-Object System.IO.MemoryStream (, $Bytes)
    try {
        $Decoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create($Stream, "PreservePixelFormat", "OnLoad")
        $Decoder.Frames | Sort-Object -Property PixelWidth, { $_.Format.BitsPerPixel } -Descending | Select-Object -First 1
    }
    catch {
        throw "This is not a supported image. Please use a PNG, JPG or ICO file."
    }
    finally {
        $Stream.Dispose()
    }
}

function Get-ImageFromFile ($Path) {

    ConvertTo-Image ([System.IO.File]::ReadAllBytes($Path))
}

function Get-ImageFromUrl ($Url, $Sha256) {

    $Uri = $null
    if (![uri]::TryCreate("$Url".Trim(), "Absolute", [ref]$Uri) -or $Uri.Scheme -notin "http", "https") {
        throw "Please enter a valid http or https URL."
    }
    $Request = @{
        Uri             = $Uri
        UseBasicParsing = $true
        TimeoutSec      = 15
        UserAgent       = "WingetIntunePackager/$WingetIntunePackager (https://github.com/Romanitho/WingetIntunePackager)"
    }
    try {
        $Response = Invoke-WebRequest @Request
    }
    catch {
        #Windows PowerShell throws a WebException, PowerShell 7 a TaskCanceledException or TimeoutException
        $IsTimeout = $_.Exception.Status -eq "Timeout" -or $_.Exception -is [System.OperationCanceledException] -or $_.Exception -is [System.TimeoutException] -or $_.Exception.InnerException -is [System.TimeoutException]
        if (!$IsTimeout) {
            throw
        }
        #Some image hosts are slow at times, so try once more
        $Response = Invoke-WebRequest @Request
    }
    $Bytes = $Response.RawContentStream.ToArray()
    if ($Sha256) {
        $Hash = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)) -replace '-', ''
        if ($Hash -ne $Sha256) {
            throw "The icon does not match the hash in the winget manifest."
        }
    }
    ConvertTo-Image $Bytes
}

#Get an image from the clipboard or from a drag and drop operation
function Get-ImageFromDataObject ($Data) {

    if ($Data.GetDataPresent("FileDrop")) {
        return Get-ImageFromFile @($Data.GetData("FileDrop"))[0]
    }
    #Browsers provide a PNG stream, which keeps the transparency
    if ($Data.GetDataPresent("PNG")) {
        $PngStream = $Data.GetData("PNG")
        if ($PngStream -is [System.IO.MemoryStream]) {
            return ConvertTo-Image $PngStream.ToArray()
        }
    }
    if ($Data.GetDataPresent([System.Windows.DataFormats]::Bitmap)) {
        #The alpha channel of plain clipboard bitmaps is not reliable, so drop it
        $Bitmap = $Data.GetData([System.Windows.DataFormats]::Bitmap)
        return New-Object System.Windows.Media.Imaging.FormatConvertedBitmap $Bitmap, ([System.Windows.Media.PixelFormats]::Bgr32), $null, 0
    }
    if ($Data.GetDataPresent("UnicodeText")) {
        return Get-ImageFromUrl $Data.GetData("UnicodeText")
    }
    throw "No image or image URL found."
}

#Save an image as square PNG (max. 256x256, never enlarged) and return the file path
function Save-AppIcon ($Image) {

    $Width = $Image.PixelWidth
    $Height = $Image.PixelHeight
    $Size = [Math]::Min(256, [Math]::Max($Width, $Height))
    $Scale = $Size / [Math]::Max($Width, $Height)
    $Rect = New-Object System.Windows.Rect (($Size - $Width * $Scale) / 2), (($Size - $Height * $Scale) / 2), ($Width * $Scale), ($Height * $Scale)

    #Draw the image centered on a transparent square
    $Visual = New-Object System.Windows.Media.DrawingVisual
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($Visual, "HighQuality")
    $Context = $Visual.RenderOpen()
    $Context.DrawImage($Image, $Rect)
    $Context.Close()
    $Bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $Bitmap.Render($Visual)

    $Encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $Encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($Bitmap))
    $IconFile = "$Location\AppIcon.png"
    $FileStream = [System.IO.File]::Create($IconFile)
    try {
        $Encoder.Save($FileStream)
    }
    finally {
        $FileStream.Dispose()
    }
    return $IconFile
}

#Use the image returned by the script block as app icon. Keeps the current icon on error
function Set-AppIcon ([scriptblock]$GetImage) {

    try {
        $AppInfo.Icon = Save-AppIcon (& $GetImage)
        Show-AppIcon
    }
    catch {
        [System.Windows.MessageBox]::Show($WingetIntunePackagerForm, "The icon could not be loaded.`n`n$($_.Exception.Message)", "Winget Intune Packager", "OK", "Warning") | Out-Null
    }
}

#Show the current app icon, or a hint if there is none
function Show-AppIcon ($Hint = "Drop an image here.") {

    if ($AppInfo.Icon) {
        #Load from memory so that the file is not locked
        $AppIcon.Source = ConvertTo-Image ([System.IO.File]::ReadAllBytes($AppInfo.Icon))
        $IconHintTextBlock.Text = ""
    }
    else {
        $AppIcon.Source = $null
        $IconHintTextBlock.Text = $Hint
    }
}

function Reset-IconPreview {

    $AppIcon.Source = $null
    $IconHintTextBlock.Text = ""
    $IconButton.IsEnabled = $false
    $ClearButton.IsEnabled = $false
}

#Create the .intunewin file with the Microsoft Win32 Content Prep Tool
function New-IntuneWinFile ($Folder, $SetupFile) {

    $PrepTool = "$env:TEMP\IntuneWinAppUtil.exe"
    if (!(Test-Path $PrepTool)) {
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool/raw/master/IntuneWinAppUtil.exe" -OutFile $PrepTool
    }
    #New-IntuneWin32AppPackage opens the tool in its own console window, where its progress bar can crash if the screen
    #buffer is small. The tool does not draw the progress bar if its output is redirected
    & $PrepTool -c $Folder -s $SetupFile -o $Folder -q | Out-Null
}

function Invoke-IntunePackage () {
    [CmdletBinding()]
    param (
        $Win32AppArgs
    )

    # Package .intunewin file
    if (!(Test-Path "$Location/Winget-Install*")) {
        Get-GithubRepository $WIGithubLink
    }
    $DetectionScriptPath = (Get-Item "$Location\Winget-Install*").FullName
    $DetectionScriptFile = "winget-detect.ps1"
    $DetectionScriptContent = Get-Content "$DetectionScriptPath\$DetectionScriptFile"
    $DetectionScriptContent[1] = '$AppToDetect = "' + $($AppInfo.id) + '"'
    $DetectionScriptContent | Set-Content -Path "$DetectionScriptPath\$DetectionScriptFile" -Force
    $IntuneWinFile = "$DetectionScriptPath\winget-install.intunewin"
    if (!(Test-Path $IntuneWinFile)) {
        New-IntuneWinFile $DetectionScriptPath "winget-install.ps1"
        if (!(Test-Path $IntuneWinFile)) {
            Write-Warning "The .intunewin package could not be created."
            return
        }
    }

    # Create requirement rule for all platforms and Windows 10 2004
    $RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "All" -MinimumSupportedWindowsRelease "W10_1607"

    # Create MSI detection rule
    $DetectionRule = New-IntuneWin32AppDetectionRuleScript -ScriptFile "$DetectionScriptPath\$DetectionScriptFile"

    # Convert image file to icon

    if ($AppInfo.Icon) {
        $Icon = New-IntuneWin32AppIcon -FilePath $AppInfo.Icon
    }

    # Add parameters to table for the Win32 app
    $Win32AppArgs.DisplayName = $AppInfo.PackageName
    $Win32AppArgs.FilePath = $IntuneWinFile
    $Win32AppArgs.RestartBehavior = "suppress"
    $Win32AppArgs.DetectionRule = $DetectionRule
    $Win32AppArgs.RequirementRule = $RequirementRule
    if ($AppInfo.Publisher) {
        $Win32AppArgs.Publisher = $AppInfo.Publisher
    }
    if ($AppInfo.PackageUrl) {
        $Win32AppArgs.InformationURL = $AppInfo.PackageUrl.replace("'", "")
    }
    if ($AppInfo.PrivacyUrl) {
        $Win32AppArgs.PrivacyURL = $AppInfo.PrivacyUrl.replace("'", "")
    }
    if ($AppInfo.Author) {
        $Win32AppArgs.Developer = $AppInfo.Author
    }
    if ($AppInfo.Icon) {
        $Win32AppArgs.Icon = $Icon
    }

    #The module sends the token expiry date as HTTP header. In PowerShell 7, some cultures (e.g. ko-KR) format it with
    #non-ASCII characters, which makes every request fail
    $Culture = [cultureinfo]::CurrentCulture
    try {
        [cultureinfo]::CurrentCulture = [cultureinfo]::InvariantCulture
        Add-IntuneWin32App @Win32AppArgs -WarningVariable warning -WarningAction SilentlyContinue
    }
    finally {
        [cultureinfo]::CurrentCulture = $Culture
    }
    $warning | ForEach-Object {
        Write-Warning $_
    }
}

function Get-WIPLatestVersion {

    ### FORM CREATION ###

    #Get latest stable info
    $WIPurl = 'https://api.github.com/repos/Romanitho/WingetIntunePackager/releases/latest'
    $WIPLatestVersion = ((Invoke-WebRequest $WIPurl -UseBasicParsing | ConvertFrom-Json)[0].tag_name).Replace("v", "")

    if ([version]$WingetIntunePackager -lt [version]$WIPLatestVersion) {

        #Create window
        $inputXML = @"
<Window x:Class="Winget_Intune_Packager.Update"
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    xmlns:d="http://schemas.microsoft.com/expression/blend/2008"
    xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
    xmlns:local="clr-namespace:Winget_Intune_Packager"
    mc:Ignorable="d"
    Title="Winget Intune Packager $WingetIntunePackager - Update available" ResizeMode="NoResize" SizeToContent="WidthAndHeight" WindowStartupLocation="CenterScreen" Topmost="True">
    <Grid>
        <TextBlock x:Name="TextBlock" HorizontalAlignment="Center" TextWrapping="Wrap" VerticalAlignment="Center" Margin="26,26,26,60" MaxWidth="480" Text="A New Winget Intune Packager version is available. Version $WIPLatestVersion"/>
        <StackPanel Height="32" Orientation="Horizontal" UseLayoutRounding="False" VerticalAlignment="Bottom" HorizontalAlignment="Center" Margin="6">
            <Button x:Name="GithubButton" Content="See on GitHub" Margin="4" Width="100"/>
            <Button x:Name="DownloadButton" Content="Download" Margin="4" Width="100"/>
            <Button x:Name="SkipButton" Content="Skip" Margin="4" Width="100" IsDefault="True"/>
        </StackPanel>
    </Grid>
</Window>
"@

        $inputXML = $inputXML -replace 'mc:Ignorable="d"', '' -replace "x:N", 'N' -replace '^<Win.*', '<Window'
        [xml]$XAML = $inputXML -f $WiGuiVersion

        #Read the form
        $Reader = (New-Object System.Xml.XmlNodeReader $xaml)
        $UpdateWindow = [Windows.Markup.XamlReader]::Load($Reader)
        $UpdateWindow.Icon = $IconBase64

        #Store Form Objects In PowerShell
        $FormObjects = $XAML.SelectNodes("//*[@Name]")
        $FormObjects | ForEach-Object {
            Set-Variable -Name "$($_.Name)" -Value $UpdateWindow.FindName($_.Name) -Scope Script
        }


        ## ACTIONS ##

        $GithubButton.add_click({
                $UpdateWindow.Topmost = $false
                Open-Url "https://github.com/Romanitho/WingetIntunePackager/releases"
            })

        $DownloadButton.add_click({
                $WIPSaveFile = New-Object System.Windows.Forms.SaveFileDialog
                $WIPSaveFile.Filter = "Exe file (*.exe)|*.exe"
                $WIPSaveFile.FileName = "WingetIntunePackager_$WIPLatestVersion.exe"
                $response = $WIPSaveFile.ShowDialog() # $response can return OK or Cancel
                if ( $response -eq 'OK' ) {
                    Start-PopUp "Downloading Winget Intune Packager $WIPLatestVersion..."
                    $WIPDlLink = "https://github.com/Romanitho/WingetIntunePackager/releases/download/v$WIPLatestVersion/WingetIntunePackager.exe"
                    Invoke-WebRequest -Uri $WIPDlLink -OutFile $WIPSaveFile.FileName -UseBasicParsing
                    $UpdateWindow.DialogResult = [System.Windows.Forms.DialogResult]::OK
                    $UpdateWindow.Close()
                    Start-PopUp "Starting Winget Intune Packager $WIPLatestVersion..."
                    Start-Process -FilePath $WIPSaveFile.FileName
                    Start-Sleep 5
                    Close-PopUp
                    Exit 0
                }
            })

        $SkipButton.add_click({
                $UpdateWindow.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
                $UpdateWindow.Close()
            })


        ## RETURNS ##
        #Show Wait form
        $UpdateWindow.ShowDialog() | Out-Null
    }
}



### PREREQUISITES ###

Start-PopUp "Starting..."

# IntuneWin32App module needed
$IntuneWin32App = Get-Module "IntuneWin32App" -ListAvailable | Where-Object { $PSItem.Version -eq $IntuneWin32AppVers }
if (!$IntuneWin32App) {
    $NuGet = Get-PackageProvider -name "nuget" -ListAvailable -ErrorAction SilentlyContinue
    #The modules are installed by Windows PowerShell, so the NuGet provider of PowerShell 7 does not count
    if (!$NuGet -or $PSVersionTable.PSEdition -eq "Core") {
        Start-PopUp "Installing NuGet... (Admin rights needed)"
        $SP = Start-Process "powershell.exe" -Verb RunAs -ArgumentList "-ExecutionPolicy ByPass -Command ""$ResetModulePath Install-PackageProvider -Name nuget -Force""" -Wait -PassThru
        if ($SP.ExitCode -ne "0") {
            $PopUpLabel.Foreground = "red"
            Start-PopUp "NuGet is not installed. Closing..."
            Start-Sleep 3
            Close-PopUp
            Exit 1
        }
    }
    Start-PopUp "Installing IntuneWin32App... (Admin rights needed)"
    $SP = Start-Process "powershell.exe" -Verb RunAs -ArgumentList "-ExecutionPolicy ByPass -Command ""$ResetModulePath Install-Module -Name IntuneWin32App -RequiredVersion $($IntuneWin32AppVers) -Force""" -Wait -PassThru
    if ($SP.ExitCode -ne "0") {
        $PopUpLabel.Foreground = "red"
        Start-PopUp "IntuneWin32App PS Module is not installed. Closing..."
        Start-Sleep 3
        Close-PopUp
        Exit 1
    }
}
Import-Module -Name IntuneWin32App -RequiredVersion $IntuneWin32AppVers
#Create Temp folder
if (!(Test-Path $Location)) {
    New-Item -ItemType Directory -Force -Path $Location | Out-Null
}
#Encoding & error management
$null = cmd /c ''
$Global:OutputEncoding = [Console]::InputEncoding = [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$Global:ProgressPreference = "SilentlyContinue"

Close-PopUp



### MAIN ###

#Get WingetIntunePackager latest version
Get-WIPLatestVersion

#Get WinGet cmd
Get-WingetCmd

#Start GUI
Start-InstallGUI

#Remove temp items
Start-Process powershell -ArgumentList "-WindowStyle Hidden -Command & {$ResetModulePath Sleep 3; Remove-Item $Location -Recurse -Force -Confirm:0}"