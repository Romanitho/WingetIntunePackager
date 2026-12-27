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
$Script:WingetIntunePackager = "2.0.0"
#Winget-Install Github Link
$Script:WIGithubLink = "https://github.com/Romanitho/Winget-Install/archive/refs/tags/v1.11.3.zip"
#Winget Intune Packager Icon Base64
$Script:IconBase64 = [Convert]::FromBase64String("AAABAAEAEBAAAAAAAABoBAAAFgAAACgAAAAQAAAAIAAAAAEAIAAAAAAAQAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAUKEUwPHjCLECAzkRAgM5EQIDORECAzkRAgM5EQIDORECAzkRAgM5EPHjCOBQoRXwAAABQAAAAAAAAAABUoPpAyYZv9NWaj/zVmpP81ZqT/NWak/zVmpP81ZqT/NWak/zVmpP81ZqT/NWaj/zJgmv0TJDmtAAAAFAkQGC01ZZ/9MGWh/yFfl/8oY5z/IV+X/y5loP81aKT/W4S1/8XKz/+5vcL/ub3C/7m9wv99lLH/KU56/QYKD1wgOVZcOGyn/zFpov8eX5X/Lmeg/x5flf8vaKH/OGyn/2GKuf+2trb/n5+f/5+fn/+Tk5P/Z3uS/ypTf/8QHi2LJURjXzpxqv85cKn/Kmie/zlxqv8raJ//OHCo/zpxqv9Tg7X/obbM/5uxxv+QobP/d4eX/1Z0kv8sVoL/EiEwjCdHZl88daz/PHWs/zx1rP88daz/PHWs/zx1rP88daz/PHWs/zx1rP82apv/LlqE/y5ZhP8uWYT/LlmE/xMjMosrTGpfPnqv/z56r/8+eq//Pnqv/z56r/8+eq//Pnqv/z56r/84bp7/L12G/y9dhv8vXYb/L12G/y9dhv8VJTSKL1FtX0B/sv9Af7L/QH+y/0B/sv9Af7L/QH+y/0B/sv86cqD/MWGI/zFhiP8xYYj/MWGI/zFhiP8xYYj/Fyc1iTNWcF9DhLX/Q4S1/0OEtf9DhLX/Q4S1/0OEtf88dqL/M2SK/zNkiv8zZIr/M2SK/zNkiv8zZIr/M2SK/xkqN4g4WnJfRYi3/0WIt/9FiLf/RYi3/0WIt/9Girj/U5i3/1edu/83a4//NWiM/zVojP81aIz/NWiM/zdulP8fNUSHPF91X0eNuv9Hjbr/R426/0eNuv9Hjbr/SI67/1igvv9cpsP/OW+R/zZsjv82bI7/NmyO/zlylv9Girb/IzpIhUBjd19Jkb3/SZG9/0mRvf9Jkb3/SZG9/0uTvf9Yob7/XafD/zpyk/84b5D/OG+Q/zt1mP9Ij7n/SZG9/yU8SoRHaHpbS5a//0uWv/9Llr//S5a//0uWv/9Nl8D/WaO//12oxP88dpX/OXOS/z15mv9Kk7v/S5a//0uWv/8oPUl9QFRfIVuixvtOm8L/TpvC/06bwv9Om8L/T5zC/1mkwP9eqcX/PXmX/z58nP9Ml77/TpvC/06bwv9ZoMT8ExkdPwAAAAB4obZsY6jK+0+dw/9OnMP/TpzD/1Cdw/9apMD/XqnF/0GBn/9Nmb//TpzD/0+dw/9hpcf8OlFchQAAAAIAAAAAAAAAAEpdZyFhfIlbYXyKX2F8il9ifYpfZX+JX2eBil9he4hfYnyKX2J8il9bc39cHiYqKQAAAAAAAAAAgAEAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAAAwAMAAA==")
#UniGetUI icon database (maps package IDs to icon URLs)
$Script:IconDatabaseUrl = "https://raw.githubusercontent.com/Devolutions/UniGetUI/main/WebBasedData/screenshot-database-v2.json"
#Connection settings saved by the tool
$Script:SavedConfigFile = Join-Path ([Environment]::GetFolderPath("ApplicationData")) "WingetIntunePackager\config.env"
$Script:DefaultRedirectUri = "https://login.microsoftonline.com/common/oauth2/nativeclient"
#Microsoft's module for the sign-in without an own Entra app. Older versions cannot select an account
$Script:GraphModuleVersion = "2.39.0"
#Delegated permission that the tool needs in Microsoft Graph
$Script:IntunePermission = "DeviceManagementApps.ReadWrite.All"
$Script:IntunePermissionId = "7b3f05d5-f68c-4b8d-8c59-a2ecd12f24af"
#Icon database, shared by all background tasks so that it is downloaded only once
$Script:IconCache = [hashtable]::Synchronized(@{})
#Windows releases for the requirements, with the value that Intune uses
$Script:WindowsReleases = @(
    [pscustomobject]@{ Build = 14393; Name = "Windows 10 1607"; IntuneValue = "1607" }
    [pscustomobject]@{ Build = 15063; Name = "Windows 10 1703"; IntuneValue = "1703" }
    [pscustomobject]@{ Build = 16299; Name = "Windows 10 1709"; IntuneValue = "1709" }
    [pscustomobject]@{ Build = 17134; Name = "Windows 10 1803"; IntuneValue = "1803" }
    [pscustomobject]@{ Build = 17763; Name = "Windows 10 1809"; IntuneValue = "1809" }
    [pscustomobject]@{ Build = 18362; Name = "Windows 10 1903"; IntuneValue = "1903" }
    [pscustomobject]@{ Build = 18363; Name = "Windows 10 1909"; IntuneValue = "1909" }
    [pscustomobject]@{ Build = 19041; Name = "Windows 10 2004"; IntuneValue = "2004" }
    [pscustomobject]@{ Build = 19042; Name = "Windows 10 20H2"; IntuneValue = "2H20" }
    [pscustomobject]@{ Build = 19043; Name = "Windows 10 21H1"; IntuneValue = "21H1" }
    [pscustomobject]@{ Build = 19044; Name = "Windows 10 21H2"; IntuneValue = "Windows10_21H2" }
    [pscustomobject]@{ Build = 19045; Name = "Windows 10 22H2"; IntuneValue = "Windows10_22H2" }
    [pscustomobject]@{ Build = 22000; Name = "Windows 11 21H2"; IntuneValue = "Windows11_21H2" }
    [pscustomobject]@{ Build = 22621; Name = "Windows 11 22H2"; IntuneValue = "Windows11_22H2" }
    [pscustomobject]@{ Build = 22631; Name = "Windows 11 23H2"; IntuneValue = "Windows11_23H2" }
    [pscustomobject]@{ Build = 26100; Name = "Windows 11 24H2"; IntuneValue = "Windows11_24H2" }
)
#Functions that background tasks need
$Script:BackgroundFunctions = @(
    "Invoke-Winget", "Get-WingetAppList", "Get-WingetAppInfo", "Get-WingetAppVersion", "Get-ManifestRequirement", "Get-ManifestIcon", "Get-IconDatabaseUrl", "Find-AppIcon"
    "ConvertTo-Image", "Get-ImageFromUrl", "Save-AppIcon"
    "Get-GithubRepository", "New-IntuneWinFile", "New-WingetInstallPackage", "Set-IntuneToken", "New-IntuneApp", "Set-IntuneAppArchitecture"
    "Invoke-EntraRequest", "Test-EntraApp", "Get-EntraApp", "New-EntraApp"
)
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

    [xml]$XAML = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="Winget Intune Packager" SizeToContent="WidthAndHeight" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen" Background="#FFF0F0F0" FontSize="13">
    <Window.Resources>
        <Style x:Key="Primary" TargetType="Button">
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="Background" Value="#FF0067C0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Name="Face" Background="{TemplateBinding Background}" BorderBrush="#FF0067C0" BorderThickness="1">
                            <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Face" Property="Background" Value="#FF00579F"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="PageTitle" TargetType="TextBlock">
            <Setter Property="FontSize" Value="20"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Setter Property="Margin" Value="0,0,0,10"/>
        </Style>
        <Style x:Key="Hint" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF3B3B3B"/>
            <Setter Property="TextWrapping" Value="Wrap"/>
        </Style>
        <Style x:Key="Caption" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF595959"/>
            <Setter Property="Margin" Value="0,0,0,7"/>
        </Style>
        <Style x:Key="Value" TargetType="TextBlock">
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Setter Property="Margin" Value="0,0,0,7"/>
        </Style>
        <Style x:Key="Input" TargetType="TextBox">
            <Setter Property="Height" Value="26"/>
            <Setter Property="Margin" Value="0,4,0,0"/>
            <Setter Property="Padding" Value="3,0"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>
        <Style x:Key="Card" TargetType="Border">
            <Setter Property="Background" Value="White"/>
            <Setter Property="BorderBrush" Value="#FFD0D0D0"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14"/>
            <Setter Property="Margin" Value="0,0,0,14"/>
        </Style>
        <Style x:Key="Message" TargetType="Border">
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="Margin" Value="0,0,0,12"/>
            <Setter Property="Visibility" Value="Collapsed"/>
        </Style>
        <Style x:Key="Step" TargetType="Label">
            <Setter Property="Padding" Value="16,7"/>
            <Setter Property="Margin" Value="0,0,0,4"/>
        </Style>
    </Window.Resources>
    <DockPanel Width="820" Height="640">
        <Border DockPanel.Dock="Top" Height="44" BorderBrush="#FFD0D0D0" BorderThickness="0,0,0,1" Padding="16,0,24,0">
            <DockPanel>
                <Button Name="AccountButton" DockPanel.Dock="Right" Height="28" Padding="12,0" Background="White" VerticalAlignment="Center" AutomationProperties.Name="Account and connection settings">
                    <Button.ContextMenu>
                        <ContextMenu>
                            <MenuItem IsHitTestVisible="False" Focusable="False">
                                <MenuItem.Header>
                                    <StackPanel>
                                        <TextBlock Name="AccountMenuTitle" FontWeight="SemiBold"/>
                                        <TextBlock Name="AccountMenuDetails" Foreground="#FF595959"/>
                                    </StackPanel>
                                </MenuItem.Header>
                            </MenuItem>
                            <Separator/>
                            <MenuItem Name="SignInMenuItem" Header="Sign in..."/>
                            <MenuItem Name="SwitchAccountMenuItem" Header="Sign in with a different account..."/>
                            <MenuItem Name="SignOutMenuItem" Header="Sign out"/>
                            <MenuItem Name="SettingsMenuItem" Header="Connection settings..."/>
                        </ContextMenu>
                    </Button.ContextMenu>
                    <StackPanel Orientation="Horizontal">
                        <Ellipse Name="AccountDot" Width="8" Height="8" VerticalAlignment="Center"/>
                        <TextBlock Name="AccountText" Margin="8,0" MaxWidth="360" TextTrimming="CharacterEllipsis"/>
                        <Path Data="M0,0 L4,4 L8,0" Stroke="#FF1A1A1A" StrokeThickness="1.4" VerticalAlignment="Center"/>
                    </StackPanel>
                </Button>
                <TextBlock Text="New Intune app" FontWeight="SemiBold" VerticalAlignment="Center"/>
            </DockPanel>
        </Border>
        <Border DockPanel.Dock="Bottom" Height="53" BorderBrush="#FFD0D0D0" BorderThickness="0,1,0,0" Padding="24,0">
            <DockPanel>
                <Button Name="CloseButton" DockPanel.Dock="Right" Content="Close" MinWidth="92" Height="28" Padding="14,0" Margin="8,0,0,0"/>
                <Button Name="NextButton" DockPanel.Dock="Right" Content="Next" MinWidth="92" Height="28" Padding="14,0" Margin="8,0,0,0" Style="{StaticResource Primary}"/>
                <Button Name="BackButton" DockPanel.Dock="Right" Content="Back" MinWidth="92" Height="28" Padding="14,0"/>
                <TextBlock VerticalAlignment="Center"><Hyperlink Name="GithubLink">We are on GitHub</Hyperlink></TextBlock>
            </DockPanel>
        </Border>
        <Border DockPanel.Dock="Left" Width="168" Background="#FFE3E7EB" Padding="0,20">
            <StackPanel>
                <Label Name="SignInStep" Style="{StaticResource Step}"/>
                <Label Name="SelectStep" Style="{StaticResource Step}"/>
                <Label Name="DetailsStep" Style="{StaticResource Step}"/>
                <Label Name="CreateStep" Style="{StaticResource Step}"/>
            </StackPanel>
        </Border>
        <Grid Margin="24,20">

            <StackPanel Name="SignInPage">
                <TextBlock Text="Sign in to Intune" Style="{StaticResource PageTitle}"/>
                <Border Name="SignInMessage" Style="{StaticResource Message}">
                    <ScrollViewer MaxHeight="120" VerticalScrollBarVisibility="Auto"><TextBlock TextWrapping="Wrap"/></ScrollViewer>
                </Border>
                <TextBlock Name="SignInText" Style="{StaticResource Hint}"/>
            </StackPanel>

            <DockPanel Name="SelectPage">
                <TextBlock DockPanel.Dock="Top" Text="Select an app" Style="{StaticResource PageTitle}"/>
                <TextBlock DockPanel.Dock="Top" Text="Search the winget repository by name or ID"/>
                <DockPanel DockPanel.Dock="Top" Margin="0,4,0,12">
                    <Button Name="SearchButton" DockPanel.Dock="Right" Content="Search" Width="92" Height="28" Margin="8,0,0,0"/>
                    <TextBox Name="SearchBox" AutomationProperties.Name="Search the winget repository by name or ID" Height="28" Padding="3,0" VerticalContentAlignment="Center"/>
                </DockPanel>
                <Border Name="SelectMessage" DockPanel.Dock="Top" Style="{StaticResource Message}"><TextBlock TextWrapping="Wrap"/></Border>
                <TextBlock Name="SearchStatus" DockPanel.Dock="Top" Style="{StaticResource Hint}" Margin="0,0,0,8"/>
                <DockPanel Name="ResultPanel" Visibility="Hidden">
                    <TextBlock DockPanel.Dock="Bottom" Text="Select an app and choose Next, or double-click it. Details and icon load automatically." Style="{StaticResource Hint}" Margin="0,10,0,0"/>
                    <ListView Name="ResultList" SelectionMode="Single" AutomationProperties.Name="Apps found" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                        <ListView.ItemContainerStyle>
                            <Style TargetType="ListViewItem">
                                <Setter Property="Height" Value="28"/>
                                <Setter Property="AutomationProperties.Name" Value="{Binding Id}"/>
                            </Style>
                        </ListView.ItemContainerStyle>
                        <ListView.View>
                            <GridView AllowsColumnReorder="False">
                                <GridViewColumn Header="Name" Width="225">
                                    <GridViewColumn.CellTemplate>
                                        <DataTemplate><TextBlock Text="{Binding Name}" ToolTip="{Binding Name}" TextTrimming="CharacterEllipsis"/></DataTemplate>
                                    </GridViewColumn.CellTemplate>
                                </GridViewColumn>
                                <GridViewColumn Header="ID" Width="225">
                                    <GridViewColumn.CellTemplate>
                                        <DataTemplate><TextBlock Text="{Binding Id}" ToolTip="{Binding Id}" TextTrimming="CharacterEllipsis"/></DataTemplate>
                                    </GridViewColumn.CellTemplate>
                                </GridViewColumn>
                                <GridViewColumn Header="Version" Width="118">
                                    <GridViewColumn.CellTemplate>
                                        <DataTemplate><TextBlock Text="{Binding Version}" ToolTip="{Binding Version}" TextTrimming="CharacterEllipsis"/></DataTemplate>
                                    </GridViewColumn.CellTemplate>
                                </GridViewColumn>
                            </GridView>
                        </ListView.View>
                    </ListView>
                </DockPanel>
            </DockPanel>

            <StackPanel Name="LoadingPage">
                <TextBlock Name="LoadingTitle" Style="{StaticResource PageTitle}"/>
                <TextBlock Text="Loading details and icon from winget..." Style="{StaticResource Hint}"/>
                <ProgressBar Name="LoadingBar" Height="4" Margin="0,14" BorderThickness="0" Background="#FFD0D0D0" Foreground="#FF0067C0"/>
                <TextBlock Text="You can go back at any time to select a different app." Style="{StaticResource Hint}"/>
            </StackPanel>

            <StackPanel Name="DetailsPage">
                <TextBlock Text="Check the app details" Style="{StaticResource PageTitle}" Margin="0,0,0,6"/>
                <TextBlock Text="Loaded from winget. Change anything you want to look different in Intune." Style="{StaticResource Hint}"/>
                <DockPanel Margin="0,12,0,0">
                    <StackPanel Width="104" Margin="0,0,14,0">
                        <Border BorderBrush="#FFD0D0D0" BorderThickness="1">
                            <Grid Name="IconDropArea" Width="102" Height="102" Background="White" AllowDrop="True">
                                <TextBlock Name="IconHintTextBlock" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" FontSize="11" Foreground="#FF595959" Margin="4"/>
                                <Image Name="AppIcon" Margin="3" AutomationProperties.Name="App icon"/>
                            </Grid>
                        </Border>
                        <Button Name="IconButton" Content="Change icon..." Height="26" Margin="0,7,0,0">
                            <Button.ContextMenu>
                                <ContextMenu>
                                    <MenuItem Name="IconFromFileMenuItem" Header="From file..."/>
                                    <MenuItem Name="IconFromUrlMenuItem" Header="From URL..."/>
                                    <MenuItem Name="IconFromClipboardMenuItem" Header="From clipboard"/>
                                    <Separator/>
                                    <MenuItem Name="IconSearchMenuItem" Header="Search in browser"/>
                                    <Separator/>
                                    <MenuItem Name="IconClearMenuItem" Header="Remove icon"/>
                                </ContextMenu>
                            </Button.ContextMenu>
                        </Button>
                    </StackPanel>
                    <StackPanel>
                        <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                            <StackPanel>
                                <TextBlock Text="Name"/>
                                <TextBox Name="NameBox" AutomationProperties.Name="Name" Style="{StaticResource Input}"/>
                            </StackPanel>
                            <StackPanel Grid.Column="2">
                                <TextBlock Text="Publisher"/>
                                <TextBox Name="PublisherBox" AutomationProperties.Name="Publisher" Style="{StaticResource Input}"/>
                            </StackPanel>
                        </Grid>
                        <Grid Margin="0,9,0,0">
                            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                            <StackPanel>
                                <TextBlock Text="Developer"/>
                                <TextBox Name="DeveloperBox" AutomationProperties.Name="Developer" Style="{StaticResource Input}"/>
                            </StackPanel>
                            <StackPanel Grid.Column="2">
                                <TextBlock Text="Owner"/>
                                <TextBox Name="OwnerBox" AutomationProperties.Name="Owner" Style="{StaticResource Input}"/>
                            </StackPanel>
                        </Grid>
                        <TextBlock Text="Description" Margin="0,9,0,0"/>
                        <TextBox Name="DescriptionBox" AutomationProperties.Name="Description" Height="46" Margin="0,4,0,0" Padding="3,2" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                    </StackPanel>
                </DockPanel>
                <Grid Margin="0,10,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                    <StackPanel>
                        <TextBlock Text="Information URL"/>
                        <TextBox Name="InformationUrlBox" AutomationProperties.Name="Information URL" Style="{StaticResource Input}"/>
                    </StackPanel>
                    <StackPanel Grid.Column="2">
                        <TextBlock Text="Privacy URL"/>
                        <TextBox Name="PrivacyUrlBox" AutomationProperties.Name="Privacy URL" Style="{StaticResource Input}"/>
                    </StackPanel>
                </Grid>
                <Border Height="1" Background="#FFD0D0D0" Margin="0,10,0,8"/>
                <TextBlock Text="Installation" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,8"/>
                <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                    <StackPanel>
                        <TextBlock Text="Version"/>
                        <ComboBox Name="VersionBox" AutomationProperties.Name="Version" Height="26" Margin="0,4,0,0" VerticalContentAlignment="Center"/>
                    </StackPanel>
                    <StackPanel Grid.Column="2">
                        <TextBlock Text="Installer arguments (--override), optional"/>
                        <TextBox Name="OverrideBox" AutomationProperties.Name="Installer arguments" Style="{StaticResource Input}"/>
                    </StackPanel>
                </Grid>
                <Grid Margin="0,10,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="Devices" Margin="0,0,14,0"/>
                        <CheckBox Name="X86Checkbox" Content="x86" Margin="0,0,14,0"/>
                        <CheckBox Name="X64Checkbox" Content="x64" Margin="0,0,14,0"/>
                        <CheckBox Name="Arm64Checkbox" Content="ARM64"/>
                    </StackPanel>
                    <DockPanel Grid.Column="2">
                        <TextBlock Text="At least" VerticalAlignment="Center" Margin="0,0,10,0"/>
                        <ComboBox Name="WindowsBox" AutomationProperties.Name="Minimum Windows version" Height="26" VerticalContentAlignment="Center"/>
                    </DockPanel>
                </Grid>
                <StackPanel Orientation="Horizontal" Margin="0,12,0,0">
                    <CheckBox Name="WhitelistCheckbox" Content="Add to WAU allow list"/>
                    <TextBlock Margin="6,0,22,0"><Hyperlink Name="WhitelistHelpLink">Help</Hyperlink></TextBlock>
                    <CheckBox Name="AllowUninstallCheckbox" Content="Allow uninstall" Margin="0,0,22,0"/>
                    <CheckBox Name="InstallUserContextCheckbox" Content="Install in user context"/>
                </StackPanel>
                <TextBlock Name="DetailsStatus" Foreground="#FFA4262C" TextWrapping="Wrap" Margin="0,10,0,0"/>
            </StackPanel>

            <StackPanel Name="ReviewPage">
                <TextBlock Text="Create the app in Intune" Style="{StaticResource PageTitle}"/>
                <Border Name="ReviewMessage" Style="{StaticResource Message}">
                    <ScrollViewer MaxHeight="53" VerticalScrollBarVisibility="Auto"><TextBlock TextWrapping="Wrap"/></ScrollViewer>
                </Border>
                <Border Style="{StaticResource Card}" Padding="14,14,14,7">
                    <DockPanel>
                        <Image Name="ReviewIcon" Width="56" Height="56" VerticalAlignment="Top" Margin="0,0,14,0"/>
                        <StackPanel>
                            <TextBlock Name="ReviewName" FontSize="14" FontWeight="SemiBold" TextTrimming="CharacterEllipsis" Margin="0,0,0,8"/>
                            <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition Width="110"/><ColumnDefinition/></Grid.ColumnDefinitions>
                                <StackPanel>
                                    <TextBlock Text="Publisher" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Developer" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Owner" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Winget ID" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Version" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Arguments" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Requirements" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Install as" Style="{StaticResource Caption}"/>
                                    <TextBlock Text="Options" Style="{StaticResource Caption}"/>
                                </StackPanel>
                                <StackPanel Grid.Column="1">
                                    <TextBlock Name="ReviewPublisher" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewDeveloper" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewOwner" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewId" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewVersion" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewArguments" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewRequirements" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewContext" Style="{StaticResource Value}"/>
                                    <TextBlock Name="ReviewOptions" Style="{StaticResource Value}"/>
                                </StackPanel>
                            </Grid>
                        </StackPanel>
                    </DockPanel>
                </Border>
                <Border Style="{StaticResource Card}">
                    <StackPanel>
                        <TextBlock Name="ConnectionTitle" FontWeight="SemiBold" Margin="0,0,0,4"/>
                        <TextBlock Name="ConnectionDetails" Style="{StaticResource Hint}"/>
                    </StackPanel>
                </Border>
                <TextBlock Text="The app is created without assignments. You assign it to groups in Intune." Style="{StaticResource Hint}"/>
            </StackPanel>

            <StackPanel Name="CreatingPage">
                <TextBlock Name="CreatingTitle" Style="{StaticResource PageTitle}"/>
                <Border Style="{StaticResource Card}">
                    <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="90"/></Grid.ColumnDefinitions>
                        <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
                        <TextBlock Text="Prepare the package" Margin="0,0,0,10"/>
                        <TextBlock Name="PrepareStatus" Grid.Column="1" FontWeight="SemiBold"/>
                        <TextBlock Grid.Row="1" Text="Create the app and upload it to Intune"/>
                        <TextBlock Name="UploadStatus" Grid.Row="1" Grid.Column="1" FontWeight="SemiBold"/>
                    </Grid>
                </Border>
                <ProgressBar Name="CreatingBar" Height="4" Margin="0,0,0,14" BorderThickness="0" Background="#FFD0D0D0" Foreground="#FF0067C0"/>
                <TextBlock Text="This can take a few minutes. Keep the window open." Style="{StaticResource Hint}"/>
            </StackPanel>

            <StackPanel Name="DonePage">
                <TextBlock Name="DoneTitle" Style="{StaticResource PageTitle}"/>
                <Border Name="DoneMessage" Style="{StaticResource Message}">
                    <ScrollViewer MaxHeight="120" VerticalScrollBarVisibility="Auto"><TextBlock TextWrapping="Wrap"/></ScrollViewer>
                </Border>
                <Border Style="{StaticResource Card}">
                    <DockPanel>
                        <Image Name="DoneIcon" Width="56" Height="56" Margin="0,0,14,0"/>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Name="DoneName" FontSize="14" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                            <TextBlock Name="DoneDetails" Margin="0,4,0,0" TextWrapping="Wrap"/>
                        </StackPanel>
                    </DockPanel>
                </Border>
                <TextBlock Text="The app has no assignments yet. Open it in Intune to assign it to groups." Style="{StaticResource Hint}"/>
                <Button Name="OpenIntuneButton" Content="Open in Intune" HorizontalAlignment="Left" Height="28" Padding="14,0" Margin="0,14,0,0"/>
            </StackPanel>
        </Grid>
    </DockPanel>
</Window>
'@
    $Script:WingetIntunePackagerForm = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $XAML))
    $WingetIntunePackagerForm.Title = "Winget Intune Packager $WingetIntunePackager"
    $WingetIntunePackagerForm.Icon = $IconBase64

    #Store Form Objects In PowerShell
    $XAML.SelectNodes("//*[@Name]") | Where-Object { $_.Name -ne "Face" } | ForEach-Object {
        Set-Variable -Name $_.Name -Value $WingetIntunePackagerForm.FindName($_.Name) -Scope Script
    }
    #Icon Dialog box
    $OpenIconDialog = New-Object System.Windows.Forms.OpenFileDialog
    $OpenIconDialog.Filter = "Image Files (*.png,*.jpg,*.jpeg,*.ico)|*.png;*.jpg;*.jpeg;*.ico"

    #Page: visible page. Loaded: details as they were loaded, to recognize changes by the user
    $Script:Wizard = @{ Page = ""; PageAfterSignIn = "Select"; Loaded = @{}; FillingVersions = $false; LoadingVersion = $false; CreatedAppUrl = "" }
    $Script:AppInfo = @{}
    $Script:Connection = $null
    $Script:AskForAccount = $false
    $Script:SignInProcess = $null


    ### FORM ACTIONS ###

    $BackButton.add_Click({
            switch ($Wizard.Page) {
                "Loading" {
                    Stop-BackgroundTask "AppInfo"
                    Show-WizardPage "Select"
                }
                "Details" { Show-WizardPage "Select" }
                "Review" { Show-WizardPage "Details" }
            }
        })
    $NextButton.add_Click({
            switch ($Wizard.Page) {
                "SignIn" { Start-SignIn }
                "Select" { Open-SelectedApp }
                "Details" {
                    Show-Message $ReviewMessage
                    Show-WizardPage "Review"
                    $Wizard.ReviewedSince = [datetime]::UtcNow
                }
                "Review" {
                    #A double-click on Next must not create the app without a review
                    if (([datetime]::UtcNow - $Wizard.ReviewedSince).TotalMilliseconds -gt [System.Windows.Forms.SystemInformation]::DoubleClickTime) {
                        Start-AppCreation
                    }
                }
                "Done" { Reset-Wizard }
            }
        })
    $CloseButton.add_Click({
            $WingetIntunePackagerForm.Close()
        })
    $WingetIntunePackagerForm.add_Closing({
            #Closing now would leave an incomplete app in Intune
            if ($Wizard.Page -eq "Creating") {
                $_.Cancel = $true
            }
            elseif ($Script:SignInProcess) {
                Stop-SignInProcess
            }
        })
    $GithubLink.add_Click({
            Open-Url "https://github.com/Romanitho/WingetIntunePackager"
        })

    #Select app
    $SearchButton.add_Click({
            Start-AppSearch
        })
    $SearchBox.add_KeyDown({
            if ($_.Key -eq "Enter") {
                $_.Handled = $true
                Start-AppSearch
            }
        })
    $ResultList.add_SelectionChanged({
            Update-WizardButton
        })
    $ResultList.add_MouseDoubleClick({
            #Ignore double-clicks on the header and the scroll bar
            if ($_.OriginalSource.DataContext -and $_.OriginalSource.DataContext -eq $ResultList.SelectedItem) {
                Open-SelectedApp
            }
        })

    #App details
    foreach ($Box in $NameBox, $PublisherBox, $DescriptionBox, $InformationUrlBox, $PrivacyUrlBox) {
        $Box.add_TextChanged({
                Update-WizardButton
            })
    }
    $VersionBox.add_SelectionChanged({
            if (!$Wizard.FillingVersions -and $VersionBox.SelectedItem) {
                Start-VersionInfo
            }
        })
    foreach ($Checkbox in $X86Checkbox, $X64Checkbox, $Arm64Checkbox) {
        $Checkbox.add_Click({
                Update-WizardButton
            })
    }
    foreach ($Release in $WindowsReleases) {
        $Item = New-Object System.Windows.Controls.ComboBoxItem
        $Item.Content = $Release.Name
        $Item.Tag = $Release
        $WindowsBox.Items.Add($Item) | Out-Null
    }
    $WhitelistHelpLink.add_Click({
            Open-Url "https://github.com/Romanitho/Winget-AutoUpdate#configurations"
        })

    #App icon
    $IconButton.add_Click({
            Open-ButtonMenu $IconButton
        })
    $IconFromFileMenuItem.add_Click({
            $response = $OpenIconDialog.ShowDialog() # $response can return OK or Cancel
            if ( $response -eq 'OK' ) {
                Set-AppIcon { Get-ImageFromFile $OpenIconDialog.FileName }
            }
        })
    $IconFromUrlMenuItem.add_Click({
            $IconUrl = [Microsoft.VisualBasic.Interaction]::InputBox("Image URL (PNG, JPG or ICO):", "Load icon from URL")
            if (-not [string]::IsNullOrWhiteSpace($IconUrl)) {
                Set-AppIcon { Get-ImageFromUrl $IconUrl }
            }
        })
    $IconFromClipboardMenuItem.add_Click({
            Set-AppIcon { Get-ImageFromDataObject ([System.Windows.Clipboard]::GetDataObject()) }
        })
    $IconSearchMenuItem.add_Click({
            $Query = [uri]::EscapeDataString("$($NameBox.Text) logo png")
            Open-Url "https://www.google.com/search?udm=2&q=$Query"
        })
    $IconClearMenuItem.add_Click({
            $AppInfo.Icon = $null
            Show-AppIcon
        })
    $IconDropArea.add_DragOver({
            $_.Effects = "Copy"
            $_.Handled = $true
        })
    $IconDropArea.add_Drop({
            $DroppedData = $_.Data
            Set-AppIcon { Get-ImageFromDataObject $DroppedData }
            $_.Handled = $true
        })

    $OpenIntuneButton.add_Click({
            Open-Url $Wizard.CreatedAppUrl
        })

    #Account menu
    $AccountButton.add_Click({
            #The sign-in may have expired since the last update
            Show-ConnectionStatus
            Open-ButtonMenu $AccountButton
        })
    $SignInMenuItem.add_Click({
            if ($Wizard.Page -eq "SignIn") {
                Start-SignIn
            }
            else {
                Connect-Intune | Out-Null
            }
        })
    $SwitchAccountMenuItem.add_Click({
            Connect-Intune -DifferentAccount | Out-Null
        })
    $SignOutMenuItem.add_Click({
            Disconnect-Intune
        })
    $SettingsMenuItem.add_Click({
            if ($Script:ConnectionSettingsError) {
                Edit-ConnectionSettings $Script:ConnectionSettingsError "Error"
            }
            elseif (Test-IntuneConnection) {
                Edit-ConnectionSettings "You are signed in. If you save different values, you have to sign in again." "Warning"
            }
            else {
                Edit-ConnectionSettings
            }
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
    Show-WizardPage "SignIn"

    # Shows the form
    $WingetIntunePackagerForm.ShowDialog() | Out-Null
    "Search", "AppInfo", "VersionInfo", "Versions" | ForEach-Object { Stop-BackgroundTask $_ }
}

### WIZARD FUNCTIONS ###

function Show-WizardPage ($Page) {

    $Wizard.Page = $Page
    foreach ($Name in "SignIn", "Select", "Loading", "Details", "Review", "Creating", "Done") {
        (Get-Variable "${Name}Page" -ValueOnly).Visibility = if ($Name -eq $Page) { "Visible" } else { "Collapsed" }
    }
    $LoadingBar.IsIndeterminate = $Page -eq "Loading"
    $CreatingBar.IsIndeterminate = $Page -eq "Creating"

    #Steps on the left: finished steps get a check mark, the current step is highlighted
    $CurrentStep = @{ SignIn = 0; Select = 1; Loading = 2; Details = 2; Review = 3; Creating = 3; Done = 4 }[$Page]
    $StepIndex = 0
    foreach ($Step in @($SignInStep, "Sign in"), @($SelectStep, "Select app"), @($DetailsStep, "App details"), @($CreateStep, "Create in Intune")) {
        $Label, $Text = $Step
        $IsCurrent = $StepIndex -eq $CurrentStep
        $Label.Content = if ($StepIndex -lt $CurrentStep) { "$([char]0x2713) $Text" } else { $Text }
        $Label.FontWeight = if ($IsCurrent) { "SemiBold" } else { "Normal" }
        $Label.Foreground = if ($IsCurrent) { "White" } else { "#FF3B3B3B" }
        $Label.Background = if ($IsCurrent) { "#FF0067C0" } else { "Transparent" }
        $StepIndex++
    }

    if ($Page -eq "Review") {
        Show-Review
    }
    Show-ConnectionStatus
    Update-WizardButton
    switch ($Page) {
        "SignIn" { $NextButton.Focus() | Out-Null }
        "Select" { $SearchBox.Focus() | Out-Null }
        "Details" { $NameBox.Focus() | Out-Null }
        #Not on the next button, so that Enter does not create the app
        "Review" { $BackButton.Focus() | Out-Null }
    }
}

function Update-WizardButton {

    $Problem = ""
    if ($Wizard.Page -eq "Details" -and !$Wizard.LoadingVersion) {
        $Problem = Test-AppDetail
        $DetailsStatus.Foreground = "#FFA4262C"
        $DetailsStatus.Text = "$Problem $($Wizard.VersionMessage)".Trim()
    }
    $BackButton.Visibility = if ($Wizard.Page -in "Creating", "Done") { "Collapsed" } else { "Visible" }
    $BackButton.IsEnabled = $Wizard.Page -notin "SignIn", "Select"
    $NextButton.Visibility = if ($Wizard.Page -eq "Creating") { "Collapsed" } else { "Visible" }
    $NextButton.Content = switch ($Wizard.Page) {
        "SignIn" { if (Test-ConnectionSetup) { "Sign in" } else { "Check settings" } }
        "Review" { if ($ReviewMessage.Visibility -eq "Visible") { "Try again" } else { "Create in Intune" } }
        "Done" { "Add another app" }
        default { "Next" }
    }
    $NextButton.IsEnabled = switch ($Wizard.Page) {
        "Select" { $null -ne $ResultList.SelectedItem }
        "Loading" { $false }
        "Details" { !$Problem -and !$Wizard.LoadingVersion }
        default { $true }
    }
    #Enter must not create an app by accident
    $NextButton.IsDefault = $Wizard.Page -in "SignIn", "Select", "Details"
    $CloseButton.IsEnabled = $Wizard.Page -ne "Creating"
    $AccountButton.IsEnabled = $Wizard.Page -ne "Creating"
}

#Returns what is missing or invalid in the app details, or an empty string
function Test-AppDetail {

    foreach ($Field in @($NameBox, "a name"), @($PublisherBox, "a publisher"), @($DescriptionBox, "a description")) {
        if ([string]::IsNullOrWhiteSpace($Field[0].Text)) {
            return "Enter $($Field[1]). Intune requires it."
        }
    }
    if (!(Get-SelectedArchitecture)) {
        return "Select at least one device architecture."
    }
    foreach ($Field in @($InformationUrlBox, "information URL"), @($PrivacyUrlBox, "privacy URL")) {
        if ($Field[0].Text.Trim() -and $Field[0].Text.Trim() -notmatch '^https?://[^\s/]+\.[^\s]+$') {
            return "Enter a full address as $($Field[1]), for example https://example.com."
        }
    }
    return ""
}

function Open-ButtonMenu ($Button) {

    $Button.ContextMenu.PlacementTarget = $Button
    $Button.ContextMenu.Placement = "Bottom"
    $Button.ContextMenu.IsOpen = $true
}

#Show a colored message, or hide it if there is no text
function Show-Message ($Border, $Text, $Type = "Error") {

    $Colors = @{ Info = "#FFE5F1FB", "#FF0067C0"; Warning = "#FFFFF4CE", "#FFC9A500"; Error = "#FFFDE7E9", "#FFA4262C" }
    $TextBlock = if ($Border.Child -is [System.Windows.Controls.ScrollViewer]) { $Border.Child.Content } else { $Border.Child }
    $TextBlock.Text = $Text
    if ($Text) {
        $Border.Background, $Border.BorderBrush = $Colors[$Type]
        $Border.Visibility = "Visible"
    }
    else {
        $Border.Visibility = "Collapsed"
    }
}

function Start-AppSearch {

    $SearchText = $SearchBox.Text.Trim()
    if ($SearchText.Length -lt 2) {
        Show-Message $SelectMessage "Enter at least 2 characters." "Warning"
        return
    }
    Show-Message $SelectMessage
    $ResultPanel.Visibility = "Hidden"
    $ResultList.ItemsSource = $null
    $SearchStatus.Text = "Searching..."
    Start-BackgroundTask "Search" { param ($SearchText) Get-WingetAppList $SearchText } @{ SearchText = $SearchText } {
        param ($Result, $ErrorText)
        $Apps = @($Result)
        $SearchStatus.Text = ""
        if (!$Apps -and $ErrorText) {
            Show-Message $SelectMessage "The search failed. $ErrorText"
        }
        elseif (!$Apps) {
            Show-Message $SelectMessage "No app found. Try a shorter name or the exact winget ID." "Warning"
        }
        else {
            $SearchStatus.Text = if ($Apps.Count -eq 1) { "1 app found" } else { "$($Apps.Count) apps found" }
            $ResultList.ItemsSource = $Apps
            $ResultList.SelectedIndex = 0
            $ResultPanel.Visibility = "Visible"
        }
        Update-WizardButton
    }
}

#Load the details of the selected app. If it is already loaded, keep the changes of the user
function Open-SelectedApp {

    $Selected = $ResultList.SelectedItem
    if (!$Selected) {
        return
    }
    if ($AppInfo.ID -and $AppInfo.ID -eq $Selected.Id) {
        Show-WizardPage "Details"
        return
    }
    Show-Message $SelectMessage
    $LoadingTitle.Text = $Selected.Name
    Show-WizardPage "Loading"
    Start-BackgroundTask "AppInfo" { param ($AppID) Get-WingetAppInfo $AppID } @{ AppID = $Selected.Id } {
        param ($Result, $ErrorText)
        $NewAppInfo = @($Result)[0]
        if (!$NewAppInfo.ID) {
            Show-Message $SelectMessage "The details could not be loaded. $ErrorText".Trim()
            Show-WizardPage "Select"
            return
        }
        #Without a manifest, the search result has a better name than the ID
        if ($NewAppInfo.PackageName -eq $NewAppInfo.ID) {
            $NewAppInfo.PackageName = $ResultList.SelectedItem.Name
        }
        Reset-AppDetail
        $Script:AppInfo = $NewAppInfo
        $AppInfo.LatestVersion = $NewAppInfo.Version
        Set-AppDetail $NewAppInfo
        Set-VersionList
        Show-WizardPage "Details"
        #The list of all versions is not needed right away, so do not wait for it
        Start-BackgroundTask "Versions" { param ($AppID) Get-WingetAppVersion $AppID } @{ AppID = $NewAppInfo.ID } {
            param ($Result)
            if (@($Result)) {
                Set-VersionList @($Result)
            }
            else {
                $Wizard.VersionMessage = "The list of all versions could not be loaded."
                Update-WizardButton
            }
        }
    }
}

#Fill a field unless the user has changed it or there is no value
function Set-UnchangedField ($Box, $Text) {

    if ($Text -and $Box.Text -ceq "$($Wizard.Loaded[$Box.Name])") {
        $Box.Text = "$Text"
        $Wizard.Loaded[$Box.Name] = $Box.Text
    }
}

#Show loaded details. Keep fields that the user has changed, and values that the loaded version does not have
function Set-AppDetail ($NewAppInfo) {

    $Description = if ($NewAppInfo.Description) { $NewAppInfo.Description } else { $NewAppInfo.ShortDescription }
    $Values = @(
        , @($NameBox, $NewAppInfo.PackageName)
        , @($PublisherBox, $NewAppInfo.Publisher)
        , @($DescriptionBox, $Description)
        , @($InformationUrlBox, $NewAppInfo.PackageUrl)
        , @($PrivacyUrlBox, $NewAppInfo.PrivacyUrl)
        , @($DeveloperBox, $NewAppInfo.Author)
        , @($OwnerBox, $Script:Connection.Account)
    )
    foreach ($Value in $Values) {
        Set-UnchangedField @Value
    }
    Set-Requirement $NewAppInfo.Requirement
    $IsFirstLoad = $AppInfo -eq $NewAppInfo
    if ($IsFirstLoad -or ($NewAppInfo.Icon -and $AppInfo.Icon -eq $Wizard.Loaded.Icon)) {
        $AppInfo.Icon = $NewAppInfo.Icon
        $Wizard.Loaded.Icon = $NewAppInfo.Icon
        Show-AppIcon $NewAppInfo.IconMessage
    }
}

#Returns the device architectures that the user has selected, for example "x64", "arm64"
function Get-SelectedArchitecture {

    if ($X86Checkbox.IsChecked) { "x86" }
    if ($X64Checkbox.IsChecked) { "x64" }
    if ($Arm64Checkbox.IsChecked) { "arm64" }
}

#Show the requirements of the manifest. Without a manifest, all devices are allowed. Keep the changes of the user
function Set-Requirement ($Requirement) {

    if (!$Requirement) {
        if ($Wizard.Loaded.Architectures) {
            return
        }
        $Requirement = @{ Architectures = "x86", "x64", "arm64"; MinimumBuild = 0 }
    }
    if ("$(Get-SelectedArchitecture)" -eq "$($Wizard.Loaded.Architectures)") {
        $X86Checkbox.IsChecked = $Requirement.Architectures -contains "x86"
        $X64Checkbox.IsChecked = $Requirement.Architectures -contains "x64"
        $Arm64Checkbox.IsChecked = $Requirement.Architectures -contains "arm64"
        $Wizard.Loaded.Architectures = "$(Get-SelectedArchitecture)"
    }
    if ($WindowsBox.SelectedIndex -eq -1 -or $WindowsBox.SelectedIndex -eq $Wizard.Loaded.WindowsIndex) {
        #The oldest release that is new enough, or the newest one that is known
        $Index = 0
        while ($Index -lt $WindowsReleases.Count - 1 -and $WindowsReleases[$Index].Build -lt $Requirement.MinimumBuild) {
            $Index++
        }
        $WindowsBox.SelectedIndex = $Index
        $Wizard.Loaded.WindowsIndex = $Index
    }
}

#Fill the version list and keep the selected version
function Set-VersionList ($Versions) {

    $Selected = if ($VersionBox.SelectedItem) { $VersionBox.SelectedItem.Tag } else { "" }
    $Wizard.FillingVersions = $true
    try {
        $VersionBox.Items.Clear()
        foreach ($Version in @("") + @(@($AppInfo.LatestVersion) + @($Versions) | Where-Object { $_ } | Select-Object -Unique)) {
            $Item = New-Object System.Windows.Controls.ComboBoxItem
            $Item.Content = if ($Version) { "Only $Version" } else { "Always the latest (now $($AppInfo.LatestVersion))" }
            $Item.Tag = $Version
            $VersionBox.Items.Add($Item) | Out-Null
            if ($Version -eq $Selected) {
                $VersionBox.SelectedItem = $Item
            }
        }
    }
    finally {
        $Wizard.FillingVersions = $false
    }
}

#Versions can have different details, so load them again after another version was selected
function Start-VersionInfo {

    $Version = $VersionBox.SelectedItem.Tag
    if (!$Version) {
        $Version = $AppInfo.LatestVersion
    }
    $Wizard.LoadingVersion = $true
    $Wizard.VersionMessage = ""
    $DetailsStatus.Foreground = "#FF3B3B3B"
    $DetailsStatus.Text = "Loading the details of version $Version..."
    Update-WizardButton
    Start-BackgroundTask "VersionInfo" { param ($AppID, $Version) Get-WingetAppInfo $AppID $Version } @{ AppID = $AppInfo.ID; Version = $Version } {
        param ($Result)
        $NewAppInfo = @($Result)[0]
        $Wizard.LoadingVersion = $false
        if ($NewAppInfo.ID) {
            #The ID as name only means that there is no manifest
            if ($NewAppInfo.PackageName -eq $NewAppInfo.ID) {
                $NewAppInfo.PackageName = ""
            }
            Set-AppDetail $NewAppInfo
        }
        else {
            $Wizard.VersionMessage = "The details of this version could not be loaded, so nothing was changed."
        }
        Update-WizardButton
    }
}

function Reset-AppDetail {

    Stop-BackgroundTask "Versions"
    Stop-BackgroundTask "VersionInfo"
    $Script:AppInfo = @{}
    $Wizard.Loaded = @{}
    $Wizard.LoadingVersion = $false
    $Wizard.VersionMessage = ""
    foreach ($Box in $NameBox, $PublisherBox, $DescriptionBox, $InformationUrlBox, $PrivacyUrlBox, $DeveloperBox, $OwnerBox, $OverrideBox) {
        $Box.Text = ""
    }
    foreach ($Checkbox in $WhitelistCheckbox, $AllowUninstallCheckbox, $InstallUserContextCheckbox, $X86Checkbox, $X64Checkbox, $Arm64Checkbox) {
        $Checkbox.IsChecked = $false
    }
    $WindowsBox.SelectedIndex = -1
    $Wizard.FillingVersions = $true
    $VersionBox.Items.Clear()
    $Wizard.FillingVersions = $false
    Show-Message $ReviewMessage
}

function Reset-Wizard {

    Reset-AppDetail
    $SearchBox.Text = ""
    $SearchStatus.Text = ""
    $ResultList.ItemsSource = $null
    $ResultPanel.Visibility = "Hidden"
    Show-WizardPage "Select"
}

function Show-Review {

    $ReviewName.Text = $NameBox.Text
    $ReviewPublisher.Text = $PublisherBox.Text
    $ReviewDeveloper.Text = if ($DeveloperBox.Text.Trim()) { $DeveloperBox.Text } else { "None" }
    $ReviewOwner.Text = if ($OwnerBox.Text.Trim()) { $OwnerBox.Text } else { "None" }
    $ReviewId.Text = $AppInfo.ID
    $ReviewVersion.Text = $VersionBox.SelectedItem.Content
    $ReviewArguments.Text = if ($OverrideBox.Text.Trim()) { $OverrideBox.Text.Trim() } else { "None" }
    $ReviewRequirements.Text = "$((Get-SelectedArchitecture) -join ', ' -replace 'arm', 'ARM'), at least $($WindowsBox.SelectedItem.Content)"
    $ReviewContext.Text = if ($InstallUserContextCheckbox.IsChecked) { "User" } else { "System" }
    $Options = @(
        if ($AllowUninstallCheckbox.IsChecked) { "Allow uninstall" }
        if ($WhitelistCheckbox.IsChecked) { "WAU allow list" }
    )
    $ReviewOptions.Text = if ($Options) { $Options -join ", " } else { "None" }
    $ReviewIcon.Source = $AppIcon.Source
    $ReviewIcon.Visibility = if ($AppIcon.Source) { "Visible" } else { "Collapsed" }
}

#The same table that New-IntuneWin32AppRequirementRule returns, which does not know ARM64 and new Windows releases
function Get-RequirementRule {

    #Intune does not accept ARM64 here. New-IntuneApp sets the exact architectures once the app is created
    $Architectures = @("x64", "x86" | Where-Object { (Get-SelectedArchitecture) -contains $_ })
    if (!$Architectures) {
        $Architectures = "x64"
    }
    [ordered]@{
        applicableArchitectures        = $Architectures -join ","
        minimumSupportedWindowsRelease = $WindowsBox.SelectedItem.Tag.IntuneValue
    }
}

#Text that shows in Intune how the app was created
function Get-AppNote {

    #The download link looks like https://github.com/<owner>/<repository>/archive/refs/tags/v<version>.zip
    $Repository, $WingetInstallVersion = $WIGithubLink -split '/archive/refs/tags/v|\.zip$'
    @(
        "Created with Winget Intune Packager $WingetIntunePackager"
        "https://github.com/Romanitho/WingetIntunePackager"
        ""
        "Uses Winget-Install $($WingetInstallVersion | Select-Object -First 1)"
        $Repository
    ) -join "`n"
}

#Everything Intune needs, taken from the app details
function Get-Win32AppArgument {

    $Version = $VersionBox.SelectedItem.Tag
    $AppConfig = $AppInfo.ID
    if ($Version) {
        $AppConfig += " --version $Version"
    }
    #The arguments pass two command lines, so escape quotes, and backslashes before a quote, for both of them
    $Override = $OverrideBox.Text.Trim() -replace '(\\*)"', '$1$1$1$1\\\"' -replace '(\\+)$', '$1$1$1$1'
    if ($Override) {
        $AppConfig += " --override \""$Override\"""
    }
    $PowerShellCmd = """%systemroot%\sysnative\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -ExecutionPolicy Bypass -File winget-install.ps1"
    $InstallCmd = "$PowerShellCmd -AppIDs ""$AppConfig"""
    if ($WhitelistCheckbox.IsChecked) {
        $InstallCmd += " -WAUWhiteList"
    }
    $Win32AppArgs = @{
        DisplayName             = $NameBox.Text.Trim()
        Publisher               = $PublisherBox.Text.Trim()
        Description             = $DescriptionBox.Text.Trim()
        Developer               = $DeveloperBox.Text.Trim()
        Owner                   = $OwnerBox.Text.Trim()
        AppVersion              = $Version
        Notes                   = Get-AppNote
        InstallCommandLine      = $InstallCmd
        UninstallCommandLine    = "$PowerShellCmd -AppIDs ""$($AppInfo.ID)"" -Uninstall"
        InstallExperience       = if ($InstallUserContextCheckbox.IsChecked) { "user" } else { "system" }
        AllowAvailableUninstall = $AllowUninstallCheckbox.IsChecked
        RestartBehavior         = "suppress"
        RequirementRule         = Get-RequirementRule
        Verbose                 = $false
    }
    if ($InformationUrlBox.Text.Trim()) {
        $Win32AppArgs.InformationURL = $InformationUrlBox.Text.Trim()
    }
    if ($PrivacyUrlBox.Text.Trim()) {
        $Win32AppArgs.PrivacyURL = $PrivacyUrlBox.Text.Trim()
    }
    $Win32AppArgs
}

#Ask for the settings if they are missing, sign in and continue with the page that was open before
function Start-SignIn {

    Show-Message $SignInMessage
    if ($Script:ConnectionSettingsError) {
        Edit-ConnectionSettings $Script:ConnectionSettingsError "Error"
    }
    elseif (!(Test-ConnectionSetup)) {
        Edit-ConnectionSettings "Complete the connection settings first. After you save them, you sign in." "Info"
    }
    if (!(Test-ConnectionSetup)) {
        #The user has canceled the settings
        return
    }
    if (!(Test-OwnEntraApp)) {
        Show-Message $SignInMessage "The sign-in window from Microsoft opens in a moment. The first time, this takes longer because the module Microsoft.Graph.Authentication is installed for your user account." "Info"
    }
    if (Connect-Intune -Quiet) {
        Show-Message $SignInMessage
        Show-WizardPage $Wizard.PageAfterSignIn
    }
    else {
        Show-Message $SignInMessage "You are not signed in.`n$SignInError" "Warning"
    }
}

#Renew the sign-in if necessary, then create the app
function Start-AppCreation {

    Show-Message $ReviewMessage
    Update-WizardButton
    #The Intune module stops if the token expires within 10 minutes
    if (!(Test-IntuneConnection 20) -and !(Connect-Intune -Quiet)) {
        Show-Message $ReviewMessage "You are not signed in, so the app was not created. Your entries are still here.`n$SignInError" "Warning"
        Update-WizardButton
        return
    }

    $CreatingTitle.Text = "Creating $($NameBox.Text)"
    Show-CreationStatus $PrepareStatus "Running"
    Show-CreationStatus $UploadStatus "Waiting"
    Show-WizardPage "Creating"
    Start-BackgroundTask "Create" { param ($AppID) New-WingetInstallPackage $AppID } @{ AppID = $AppInfo.ID } {
        param ($Result, $ErrorText)
        $Package = @($Result)[-1]
        if (!$Package.IntuneWinFile) {
            Stop-AppCreation $ErrorText
            return
        }
        Show-CreationStatus $PrepareStatus "Done"
        Show-CreationStatus $UploadStatus "Running"
        $TaskParameters = @{
            Package       = $Package
            IconFile      = $AppInfo.Icon
            Win32AppArgs  = Get-Win32AppArgument
            Architectures = @(Get-SelectedArchitecture)
            Token         = Get-IntuneToken
        }
        Start-BackgroundTask "Create" {
            param ($Package, $IconFile, $Win32AppArgs, $Architectures, $Token)
            Set-IntuneToken $Token
            New-IntuneApp $Package $IconFile $Win32AppArgs $Architectures
        } $TaskParameters {
            param ($Result, $ErrorText)
            $CreatedApp = @($Result | Where-Object { $_.id })[-1]
            if ($CreatedApp) {
                Complete-AppCreation $CreatedApp $ErrorText
            }
            else {
                Stop-AppCreation "$ErrorText`nIf the app already appears in Intune, it is incomplete. Delete it there before you try again."
            }
        }
    }
}

function Show-CreationStatus ($TextBlock, $Status) {

    $TextBlock.Text = if ($Status -eq "Running") { "Running..." } else { $Status }
    $TextBlock.Foreground = @{ Done = "#FF0B6A0B"; Running = "#FF0058A6"; Waiting = "#FF595959" }[$Status]
}

#Back to the summary, all entries are kept
function Stop-AppCreation ($ErrorText) {

    Show-Message $ReviewMessage "The app was not created. Your entries are still here, so you can try again.`n$("$ErrorText".Trim())"
    Show-WizardPage "Review"
}

function Complete-AppCreation ($CreatedApp, $Warnings) {

    $Wizard.CreatedAppUrl = "https://intune.microsoft.com/#view/Microsoft_Intune_Apps/SettingsMenu/~/0/appId/$($CreatedApp.id)"
    $DoneTitle.Text = "$($NameBox.Text) is in Intune"
    $DoneName.Text = $NameBox.Text
    $DoneDetails.Text = "Created by $($Script:Connection.Account)"
    $DoneIcon.Source = $AppIcon.Source
    $DoneIcon.Visibility = if ($AppIcon.Source) { "Visible" } else { "Collapsed" }
    Show-Message $DoneMessage $Warnings "Warning"
    Show-WizardPage "Done"
}

### INTUNE CONNECTION ###

#Returns whether the sign-in is valid for at least the given time
function Test-IntuneConnection ($Minutes = 0) {

    $null -ne $Script:Connection -and $Script:Connection.ExpiresOn -gt [datetime]::UtcNow.AddMinutes($Minutes)
}

#Returns whether the connection settings are complete
function Test-ConnectionSetup {

    !$Script:ConnectionSettingsError -and !(Test-ConnectionSettings $Script:ConnectionSettings).Count
}

#Without a client ID, the sign-in uses the app that Microsoft provides
function Test-OwnEntraApp {

    [bool]$Script:ConnectionSettings.ClientId
}

#Show the account and what the user can do next
function Show-ConnectionStatus {

    $IsSetUp = Test-ConnectionSetup
    $IsSignedIn = $null -ne $Script:Connection
    $IsValid = Test-IntuneConnection
    $Account = $Script:Connection.Account
    if ($IsValid) {
        $AccountText.Text = $Account
        $AccountDot.Fill = "#FF0B6A0B"
        $AccountMenuTitle.Text = $Account
        $AccountMenuDetails.Text = "Signed in until $($Script:Connection.ExpiresOn.ToLocalTime().ToString('t'))"
        $ConnectionTitle.Text = "Ready to create"
        $ConnectionTitle.Foreground = "#FF0B6A0B"
        $ConnectionDetails.Text = "Signed in as $Account."
    }
    elseif ($IsSignedIn) {
        $AccountText.Text = "Sign-in expired"
        $AccountDot.Fill = "#FFC9A500"
        $AccountMenuTitle.Text = $Account
        $AccountMenuDetails.Text = "The sign-in has expired"
        $ConnectionTitle.Text = "Sign-in expired"
        $ConnectionTitle.Foreground = "#FF8A4B00"
        $ConnectionDetails.Text = "It is renewed when you select Create in Intune. You may have to sign in again."
    }
    elseif ($IsSetUp) {
        $AccountText.Text = "Not signed in"
        $AccountDot.Fill = "#FFC9A500"
        $AccountMenuTitle.Text = "Not signed in"
        $AccountMenuDetails.Text = "Sign in to continue"
        $SignInText.Text = if (Test-OwnEntraApp) {
            "Sign in with an account that has the permission to create apps in Intune. After that, you select the app."
        }
        else {
            "Sign in with an account that has the permission to create apps in Intune. After that, you select the app.`n`n" +
            "The sign-in uses the app Microsoft Graph Command Line Tools from Microsoft. The first time, an administrator may have to approve it for your organization. " +
            "If your organization does not allow this app, use your own Entra app. You can select or create it in the connection settings."
        }
    }
    else {
        $AccountText.Text = "Settings incomplete"
        $AccountDot.Fill = "#FF8A8A8A"
        $AccountMenuTitle.Text = "Connection settings incomplete"
        $AccountMenuDetails.Text = "Check the connection settings to continue"
        $SignInText.Text = "The connection settings are incomplete. Check them, then sign in."
    }
    $SignInMenuItem.Visibility = if ($IsSetUp -and !$IsValid) { "Visible" } else { "Collapsed" }
    $SwitchAccountMenuItem.Visibility = if ($IsSignedIn) { "Visible" } else { "Collapsed" }
    $SignOutMenuItem.Visibility = $SwitchAccountMenuItem.Visibility
}

#Open the settings dialog and use the saved values. Changed values require a new sign-in
function Edit-ConnectionSettings ($Message, $MessageType) {

    $NewSettings = Show-ConnectionSettings $WingetIntunePackagerForm $Script:ConnectionSettings $Message $MessageType
    if ($NewSettings) {
        $Changed = @("TenantId", "ClientId", "RedirectUri" | Where-Object { $NewSettings.$_ -cne $Script:ConnectionSettings.$_ })
        $Script:ConnectionSettings = $NewSettings
        $Script:ConnectionSettingsError = $null
        if ($Changed) {
            Disconnect-Intune
        }
    }
    Show-ConnectionStatus
    Update-WizardButton
}

#Sign in and return whether it worked. If the user cancels, an existing sign-in stays valid. Quiet does not show the
#error, the caller finds it in $SignInError
function Connect-Intune ([switch]$DifferentAccount, [switch]$Quiet) {

    #The sign-in blocks the window, so show the text before it starts
    $AccountText.Text = "Signing in..."
    $WingetIntunePackagerForm.Dispatcher.Invoke([action] {}, "Render")

    $Arguments = @{
        TenantID        = $Script:ConnectionSettings.TenantId
        ClientID        = $Script:ConnectionSettings.ClientId
        RedirectUri     = $Script:ConnectionSettings.RedirectUri
        WarningAction   = "SilentlyContinue"
        WarningVariable = "SignInWarning"
    }
    $Header = $null
    $Script:SignInError = ""
    try {
        if (!(Test-OwnEntraApp)) {
            $Header = if ($Script:Connection -and !$DifferentAccount) {
                Connect-MicrosoftGraph $Script:Connection.TenantId $Script:Connection.Account
            }
            else {
                Connect-MicrosoftGraph $Script:ConnectionSettings.TenantId
            }
        }
        elseif ($DifferentAccount) {
            #The module always renews the token of the first account it remembers
            Clear-MsalTokenCache
        }
        elseif ($Script:Connection) {
            #Get a token with the full lifetime, without asking the user
            $Header = Connect-MSIntuneGraph @Arguments -Refresh
        }
        if (!$Header -and (Test-OwnEntraApp)) {
            #Interactive shows the account selection
            $Interactive = $DifferentAccount -or $Script:AskForAccount -or (Test-IntuneConnection)
            $Header = Connect-MSIntuneGraph @Arguments -Interactive:$Interactive
        }
        $Script:SignInError = "$(@($SignInWarning)[-1])"
    }
    catch {
        $Script:SignInError = $_.Exception.Message
    }
    if ($Header.ExpiresOn) {
        $Script:Connection = @{ Account = $Global:AccessToken.Account.Username; TenantId = $Global:AccessTokenTenantID; ExpiresOn = $Header.ExpiresOn }
        $Script:AskForAccount = $false
        if ($AppInfo.ID) {
            Set-UnchangedField $OwnerBox $Script:Connection.Account
            if ($Wizard.Page -eq "Review") {
                Show-Review
            }
        }
    }
    elseif (!$Quiet -and $SignInError -and $SignInError -notmatch 'cancell?ed') {
        [System.Windows.MessageBox]::Show($WingetIntunePackagerForm, "The sign-in did not work.`n`n$SignInError", "Winget Intune Packager", "OK", "Warning") | Out-Null
    }
    Show-ConnectionStatus
    Update-WizardButton
    return [bool]$Header.ExpiresOn
}

#Sign in with the app from Microsoft and return the header for the Intune module. Throws if it does not work
function Connect-MicrosoftGraph ($TenantId, $Account) {

    $Result = Get-MicrosoftGraphToken $IntunePermission $TenantId $Account

    #The same variables that Connect-MSIntuneGraph sets
    $Token = (New-Object System.Net.NetworkCredential "", $Result.Token).Password
    $Global:AccessToken = [pscustomobject]@{
        AccessToken = $Token
        ExpiresOn   = [datetimeoffset]$Result.ExpiresOn
        Account     = [pscustomobject]@{ Username = $Result.Account }
    }
    $Global:AccessTokenTenantID = $Result.TenantId
    $Global:AuthenticationHeader = @{
        "Content-Type"  = "application/json"
        "Authorization" = "Bearer $Token"
        "ExpiresOn"     = $Result.ExpiresOn
    }
    $Global:AuthenticationHeader
}

#Sign in with the app from Microsoft and return the account, the tenant and the token as secure string. Scopes are separated
#by spaces. Window is locked until the sign-in ends. Throws if it does not work.
#Microsoft's module needs newer libraries than the Intune module, so it runs in its own process
function Get-MicrosoftGraphToken ($Scopes, $TenantId, $Account, $Window = $WingetIntunePackagerForm) {

    $Folder = Join-Path ([System.IO.Path]::GetTempPath()) "WingetIntunePackager.$([guid]::NewGuid())"
    New-Item -ItemType Directory -Path $Folder -ErrorAction Stop | Out-Null
    try {
        $ScriptFile = Join-Path $Folder "SignIn.ps1"
        $ResultFile = Join-Path $Folder "Result.xml"
        $Values = foreach ($Value in $ResultFile, $GraphModuleVersion, $Scopes, $TenantId, $Account) {
            "'$("$Value".Replace("'", "''"))'"
        }
        $Script = "function Get-GraphToken {$((Get-Item Function:Get-GraphToken).Definition)}`nGet-GraphToken $($Values -join ' ')"
        [System.IO.File]::WriteAllText($ScriptFile, $Script, (New-Object System.Text.UTF8Encoding $true))

        #The sign-in needs a console window as owner, so the window is hidden instead of not created
        $PowerShell = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        $Script:SignInProcess = Start-Process $PowerShell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File ""$ScriptFile""" -WindowStyle Hidden -PassThru -ErrorAction Stop
        Wait-SignInProcess $Window
        if (!(Test-Path -LiteralPath $ResultFile)) {
            throw "The sign-in was canceled."
        }
        $Result = Import-Clixml -LiteralPath $ResultFile
    }
    finally {
        $Script:SignInProcess = $null
        Remove-Item -LiteralPath $Folder -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($Result.Error) {
        throw $Result.Error
    }
    $Result
}

#Keep the window responsive but locked until the sign-in process ends
function Wait-SignInProcess ($Window) {

    $Window.Content.IsEnabled = $false
    try {
        while (!$Script:SignInProcess.WaitForExit(50)) {
            $Window.Dispatcher.Invoke([action] {}, "Background")
        }
    }
    finally {
        $Window.Content.IsEnabled = $true
    }
}

#The user closes the window during the sign-in
function Stop-SignInProcess {

    if (!$Script:SignInProcess.HasExited) {
        $Script:SignInProcess.Kill()
    }
}

#Runs in its own Windows PowerShell process, so it cannot use anything else from this script. The result file contains
#the error or the account and the token, which only the same user can decrypt
function Get-GraphToken ($ResultFile, $ModuleVersion, $Scopes, $TenantId, $Account) {

    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"
    $Result = @{ Error = "" }
    #The module remembers the last account of the user here. Restore it, so that Connect-MgGraph outside of this tool does not change
    $RecordFile = Join-Path ([Environment]::GetFolderPath("UserProfile")) ".mg\mg.authrecord.json"
    $Record = $null
    try {
        #Windows can block the documents folder, where modules of the user usually are, so the tool has its own folder
        $ModuleFolder = Join-Path ([Environment]::GetFolderPath("LocalApplicationData")) "WingetIntunePackager\Modules"
        #PowerShell 7 passes on its own module paths
        $env:PSModulePath = @(
            $ModuleFolder
            Join-Path ([Environment]::GetFolderPath("MyDocuments")) "WindowsPowerShell\Modules"
            [Environment]::GetEnvironmentVariable("PSModulePath", "Machine")
        ) -join ";"
        if (!(Get-Module "Microsoft.Graph.Authentication" -ListAvailable | Where-Object { $_.Version -ge [version]$ModuleVersion })) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            #These functions do not see $ErrorActionPreference
            try {
                New-Item -ItemType Directory -Path $ModuleFolder -Force | Out-Null
                Install-PackageProvider "NuGet" -MinimumVersion "2.8.5.201" -Scope CurrentUser -Force -ErrorAction Stop | Out-Null
                Save-Module "Microsoft.Graph.Authentication" -Path $ModuleFolder -MinimumVersion $ModuleVersion -Repository "PSGallery" -Force -ErrorAction Stop
            }
            catch {
                throw "The module Microsoft.Graph.Authentication could not be installed in $ModuleFolder.`n$($_.Exception.GetBaseException().Message)"
            }
        }
        Import-Module "Microsoft.Graph.Authentication" -MinimumVersion $ModuleVersion

        if (Test-Path -LiteralPath $RecordFile) {
            $Record = [System.IO.File]::ReadAllBytes($RecordFile)
            Remove-Item -LiteralPath $RecordFile -Force
        }
        $Arguments = @{
            Scopes       = $Scopes.Split(" ")
            TenantId     = if ($TenantId) { $TenantId } else { "organizations" }
            ContextScope = "Process"
            NoWelcome    = $true
        }
        if ($Account) {
            $Arguments.LoginHint = $Account
        }
        Connect-MgGraph @Arguments -WarningAction SilentlyContinue

        #The module does not return the token, but every response contains the request with its header. The status does not matter
        $Response = Invoke-MgGraphRequest -Uri 'https://graph.microsoft.com/v1.0/deviceAppManagement/mobileApps?$top=1&$select=id' -OutputType HttpResponseMessage -SkipHttpErrorCheck
        $Token = $Response.RequestMessage.Headers.Authorization.Parameter
        if (!$Token) {
            throw "The Microsoft Graph module did not return a token."
        }
        $Payload = $Token.Split(".")[1].Replace("-", "+").Replace("_", "/")
        $Payload = $Payload.PadRight([Math]::Ceiling($Payload.Length / 4) * 4, "=")
        $Claims = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Payload)) | ConvertFrom-Json
        $Context = Get-MgContext
        $Result.Account = $Context.Account
        $Result.TenantId = $Context.TenantId
        $Result.ExpiresOn = [datetimeoffset]::FromUnixTimeSeconds($Claims.exp).UtcDateTime
        $Result.Token = ConvertTo-SecureString $Token -AsPlainText -Force
    }
    catch {
        $Result.Error = $_.Exception.GetBaseException().Message
    }
    finally {
        if ($Record) {
            [System.IO.File]::WriteAllBytes($RecordFile, $Record)
        }
        elseif ($Arguments) {
            Remove-Item -LiteralPath $RecordFile -Force -ErrorAction SilentlyContinue
        }
    }
    [pscustomobject]$Result | Export-Clixml -LiteralPath $ResultFile
}

#Forget the account and the token. The wizard can only be used again after a new sign-in
function Disconnect-Intune {

    Clear-MsalTokenCache
    $Global:AccessToken = $null
    $Global:AuthenticationHeader = $null
    $Global:AccessTokenTenantID = $null
    $Script:Connection = $null
    $Script:AskForAccount = $true
    if ($Wizard.Page -ne "SignIn") {
        #The result of a loading app must not open the next page
        Stop-BackgroundTask "AppInfo"
        $Wizard.PageAfterSignIn = if ($Wizard.Page -eq "Loading") { "Select" } else { $Wizard.Page }
        Show-Message $SignInMessage
        Show-WizardPage "SignIn"
    }
}

#The Intune module keeps the token in global variables, which a background task cannot see
function Get-IntuneToken {

    @{
        AccessToken          = $Global:AccessToken
        AuthenticationHeader = $Global:AuthenticationHeader
        AccessTokenTenantID  = $Global:AccessTokenTenantID
    }
}

function Set-IntuneToken ($Token) {

    foreach ($Name in $Token.Keys) {
        Set-Variable -Name $Name -Value $Token[$Name] -Scope Global
    }
}

### BACKGROUND TASKS ###

#Run a script block in its own runspace, so that the window stays responsive. OnCompleted runs in the window with the
#output and the errors and warnings as text. A new task replaces a running task with the same name
function Start-BackgroundTask ($Name, [scriptblock]$ScriptBlock, [hashtable]$Parameters, [scriptblock]$OnCompleted) {

    #An empty list is also $false
    if ($null -eq $Script:BackgroundTasks) {
        $Script:BackgroundTasks = New-Object System.Collections.ArrayList
        $Script:BackgroundTimer = New-Object System.Windows.Threading.DispatcherTimer
        $BackgroundTimer.Interval = [timespan]::FromMilliseconds(100)
        $BackgroundTimer.add_Tick({
                Complete-BackgroundTask
            })
    }
    Stop-BackgroundTask $Name

    #A new runspace does not know the functions and variables of this script
    $SessionState = [initialsessionstate]::CreateDefault()
    $SessionState.ExecutionPolicy = Get-ExecutionPolicy
    foreach ($Function in $BackgroundFunctions) {
        $Definition = (Get-Item "Function:$Function").Definition
        $SessionState.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry $Function, $Definition))
    }
    $Variables = @{ ProgressPreference = "SilentlyContinue" }
    foreach ($Variable in "Winget", "Location", "WingetIntunePackager", "IconDatabaseUrl", "IconCache", "WIGithubLink", "IntuneWin32AppVers", "DefaultRedirectUri", "IntunePermission", "IntunePermissionId") {
        $Variables[$Variable] = Get-Variable $Variable -ValueOnly
    }
    foreach ($Variable in $Variables.Keys) {
        $SessionState.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry $Variable, $Variables[$Variable], ""))
    }
    $Runspace = [runspacefactory]::CreateRunspace($SessionState)
    $Runspace.ApartmentState = "STA"
    $Runspace.Open()
    $PowerShell = [powershell]::Create()
    $PowerShell.Runspace = $Runspace
    $PowerShell.AddScript("Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase").AddStatement() | Out-Null
    $PowerShell.AddScript($ScriptBlock.ToString()).AddParameters($Parameters) | Out-Null
    $BackgroundTasks.Add(@{
            Name        = $Name
            PowerShell  = $PowerShell
            Handle      = $PowerShell.BeginInvoke()
            OnCompleted = $OnCompleted
        }) | Out-Null
    $BackgroundTimer.Start()
}

#Ignore the result of a running task. The task itself ends in the background
function Stop-BackgroundTask ($Name) {

    foreach ($Task in $BackgroundTasks | Where-Object { $_.Name -eq $Name }) {
        $Task.OnCompleted = $null
        $Task.PowerShell.BeginStop($null, $null) | Out-Null
    }
}

function Complete-BackgroundTask {

    foreach ($Task in @($BackgroundTasks | Where-Object { $_.Handle.IsCompleted })) {
        $BackgroundTasks.Remove($Task)
        $Result = $null
        $Messages = @()
        try {
            $Result = $Task.PowerShell.EndInvoke($Task.Handle)
        }
        catch {
            $Messages += $_.Exception.GetBaseException().Message
        }
        $Messages += $Task.PowerShell.Streams.Error | ForEach-Object { $_.Exception.Message }
        $Messages += $Task.PowerShell.Streams.Warning | ForEach-Object { $_.Message }
        $Task.PowerShell.Runspace.Dispose()
        $Task.PowerShell.Dispose()
        if ($Task.OnCompleted) {
            & $Task.OnCompleted $Result (($Messages | Select-Object -Unique) -join "`n")
        }
    }
    if (!$BackgroundTasks.Count) {
        $BackgroundTimer.Stop()
    }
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
    #Both are optional, but an own Entra app is only found in its tenant
    if (!$Settings.TenantId) {
        if ($Settings.ClientId) {
            $Errors.TenantId = "Enter the tenant ID of your Entra app."
        }
    }
    elseif ($Settings.TenantId -notmatch $Guid -and $Settings.TenantId -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') {
        $Errors.TenantId = "This is not a tenant ID. Enter the ID or a domain like contoso.onmicrosoft.com."
    }
    if ($Settings.ClientId -and $Settings.ClientId -notmatch $Guid) {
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
            <TextBlock Text="You only need these settings to sign in with your own Entra app. Leave the tenant ID and the client ID empty to use the app from Microsoft." TextWrapping="Wrap" Margin="0,0,0,12"/>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,16">
                <Button Name="EntraAppButton" Content="Select or create an app..." Width="170" Height="24"/>
                <TextBlock Text="Fills in the values below." VerticalAlignment="Center" Margin="12,0,0,0"/>
            </StackPanel>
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
            <TextBlock Name="ApprovalText" TextWrapping="Wrap" Margin="0,12,0,0" Visibility="Collapsed">An administrator has to approve your app once for the organization: <Hyperlink Name="ApprovalLink">Open approval page</Hyperlink> or <Hyperlink Name="CopyApprovalLink">copy the link</Hyperlink> to pass it on.</TextBlock>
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
        Show-Message $Dialog.FindName("MessageBorder") $Text $Type
    }
    $ShowSettings = {
        param ($Values)
        foreach ($Field in $Fields) {
            $Dialog.FindName("${Field}Box").Text = $Values.$Field
        }
    }

    $GetEntered = {
        #Do not use New-ConnectionSettings here, because it replaces an empty redirect URI
        $Entered = [pscustomobject]@{}
        foreach ($Field in $Fields) {
            $Entered | Add-Member -NotePropertyName $Field -NotePropertyValue $Dialog.FindName("${Field}Box").Text.Trim()
        }
        $Entered
    }

    #Each text box keeps its error text block in Tag. The error disappears when the value changes
    foreach ($Field in $Fields) {
        $Box = $Dialog.FindName("${Field}Box")
        $Box.Tag = $Dialog.FindName("${Field}Error")
        $Box.add_TextChanged({
                $this.Tag.Visibility = "Collapsed"
                $this.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty)
                $Entered = & $GetEntered
                $CanApprove = $Entered.ClientId -and !(Test-ConnectionSettings $Entered).Count
                $Dialog.FindName("ApprovalText").Visibility = if ($CanApprove) { "Visible" } else { "Collapsed" }
            })
    }

    $Dialog.FindName("TenantHelpLink").add_Click({
            Open-Url "https://learn.microsoft.com/entra/fundamentals/how-to-find-tenant"
        })
    $Dialog.FindName("DefaultUriLink").add_Click({
            $Dialog.FindName("RedirectUriBox").Text = $DefaultRedirectUri
        })
    $Dialog.FindName("EntraAppButton").add_Click({
            #An invalid tenant ID would only make the sign-in fail
            $Tenant = New-ConnectionSettings $Dialog.FindName("TenantIdBox").Text
            if ((Test-ConnectionSettings $Tenant).Count) {
                $Tenant.TenantId = ""
            }
            $App = Show-EntraAppSelection $Dialog $Tenant.TenantId
            if ($App) {
                & $ShowSettings $App
                $Text = if ($App.IsNew) {
                    "The app $($App.Name) was created in Entra. Wait about a minute until it is available everywhere, then select Save and sign in."
                }
                else {
                    "You selected the app $($App.Name). Select Save, then sign in."
                }
                if (!$App.IsApproved) {
                    $Text += "`nIf you are an administrator, you can approve the app when you sign in. Otherwise, pass on the link to the approval page below."
                }
                & $ShowMessage $Text "Info"
            }
        })
    $Dialog.FindName("ApprovalLink").add_Click({
            Open-Url (Get-ApprovalUrl (& $GetEntered))
        })
    $Dialog.FindName("CopyApprovalLink").add_Click({
            Set-Clipboard -Value (Get-ApprovalUrl (& $GetEntered))
            & $ShowMessage "The link to the approval page was copied." "Info"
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
            $Entered = & $GetEntered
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

### OWN ENTRA APP ###

#Page from Microsoft where an administrator approves the permissions of the app for the whole organization
function Get-ApprovalUrl ($Settings) {

    "https://login.microsoftonline.com/$($Settings.TenantId)/v2.0/adminconsent?client_id=$($Settings.ClientId)" +
    "&scope=$([uri]::EscapeDataString("https://graph.microsoft.com/.default"))&redirect_uri=$([uri]::EscapeDataString($Settings.RedirectUri))"
}

#Send a request to Microsoft Graph. Throws the message from Entra if it fails
function Invoke-EntraRequest ([securestring]$Token, $Uri, $Body) {

    if ($Uri -notlike "https://*") {
        $Uri = "https://graph.microsoft.com/v1.0/$Uri"
    }
    $PlainToken = (New-Object System.Net.NetworkCredential "", $Token).Password
    $Request = @{
        Uri         = $Uri
        Headers     = @{ Authorization = "Bearer $PlainToken" }
        ErrorAction = "Stop"
    }
    if ($Body) {
        $Request.Method = "Post"
        $Request.ContentType = "application/json"
        #Windows PowerShell does not send text as UTF-8
        $Request.Body = [System.Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 5))
    }
    try {
        Invoke-RestMethod @Request
    }
    catch {
        $ErrorText = $_.Exception.Message
        try {
            $Details = ($_.ErrorDetails.Message | ConvertFrom-Json -ErrorAction Stop).error.message
        }
        catch {
            $Details = $null
        }
        if ($Details) {
            $ErrorText = $Details
        }
        throw $ErrorText
    }
}

#Returns what an app registration needs so that the tool can use it, or nothing if it is suitable
function Test-EntraApp ($App) {

    if ($App.signInAudience -ne "AzureADMyOrg") {
        "It has to be a single tenant app."
    }
    if (!($App.publicClient.redirectUris | Where-Object { $_ -in $DefaultRedirectUri, "http://localhost" })) {
        "The redirect URI $DefaultRedirectUri is missing (platform: mobile and desktop applications)."
    }
    $Permissions = $App.requiredResourceAccess | Where-Object { $_.resourceAppId -eq "00000003-0000-0000-c000-000000000000" } | ForEach-Object { $_.resourceAccess }
    if (!($Permissions | Where-Object { $_.id -eq $IntunePermissionId -and $_.type -eq "Scope" })) {
        "The delegated permission $IntunePermission is missing."
    }
}

#List the apps that the tool can use, then the apps that need exactly one change. Does not change anything
function Get-EntraApp ([securestring]$Token) {

    $Uri = 'applications?$select=appId,displayName,signInAudience,publicClient,requiredResourceAccess&$top=999'
    $Apps = while ($Uri) {
        $Page = Invoke-EntraRequest $Token $Uri
        $Page.value
        $Uri = $Page.'@odata.nextLink'
    }
    $Found = foreach ($App in $Apps) {
        $Missing = @(Test-EntraApp $App)
        if ($Missing.Count -gt 1) {
            continue
        }
        $IsApproved = $false
        $Status = "$Missing"
        if (!$Missing) {
            $Status = "Suitable. An administrator still has to approve it."
            try {
                #An app without service principal has never been used or approved
                $Principal = (Invoke-EntraRequest $Token "servicePrincipals?`$filter=appId%20eq%20'$($App.appId)'&`$select=id,accountEnabled").value | Select-Object -First 1
                if ($Principal) {
                    $Grants = (Invoke-EntraRequest $Token "oauth2PermissionGrants?`$filter=clientId%20eq%20'$($Principal.id)'").value
                    $IsApproved = [bool]($Grants | Where-Object { $_.consentType -eq "AllPrincipals" -and $_.scope -and $_.scope.Trim().Split(" ") -contains $IntunePermission })
                }
                if ($Principal.accountEnabled -eq $false) {
                    $Missing = @("The sign-in is turned off for this app.")
                    $Status = "$Missing"
                }
                elseif ($IsApproved) {
                    $Status = "Suitable and approved for the organization."
                }
            }
            catch {
                $Status = "Suitable. The tool could not check whether an administrator has approved it."
            }
        }
        [pscustomobject]@{
            Name        = $App.displayName
            ClientId    = $App.appId
            RedirectUri = if ($App.publicClient.redirectUris -contains $DefaultRedirectUri) { $DefaultRedirectUri } else { "http://localhost" }
            IsSuitable  = !$Missing
            IsApproved  = $IsApproved
            Status      = $Status
        }
    }
    $Found | Sort-Object @{ Expression = "IsSuitable"; Descending = $true }, @{ Expression = "IsApproved"; Descending = $true }, Name
}

#Create an app registration with everything that the tool needs, without a secret. Entra allows several apps with the same
#name, so nothing is created and IsDuplicate is set if there is one, unless AllowDuplicate is used
function New-EntraApp ([securestring]$Token, $Name, [switch]$AllowDuplicate) {

    if (!$AllowDuplicate) {
        $Filter = [uri]::EscapeDataString("displayName eq '$($Name.Replace("'", "''"))'")
        if ((Invoke-EntraRequest $Token "applications?`$filter=$Filter&`$select=appId").value) {
            return [pscustomobject]@{ IsDuplicate = $true }
        }
    }
    $App = Invoke-EntraRequest $Token "applications" @{
        displayName            = $Name
        signInAudience         = "AzureADMyOrg"
        publicClient           = @{ redirectUris = @($DefaultRedirectUri, "http://localhost") }
        requiredResourceAccess = @(
            @{
                resourceAppId  = "00000003-0000-0000-c000-000000000000"
                resourceAccess = @(@{ id = $IntunePermissionId; type = "Scope" })
            }
        )
    }
    [pscustomobject]@{ IsDuplicate = $false; ClientId = $App.appId }
}

#Dialog to select an existing Entra app or to create one. Returns the values for the connection settings, or nothing if the
#user cancels. The token is only used here and is forgotten when the dialog closes
function Show-EntraAppSelection ($Owner, $TenantId) {

    [xml]$XAML = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    Title="Select or create an Entra app" Width="620" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner" Background="#FFF0F0F0">
    <DockPanel>
        <Border DockPanel.Dock="Bottom" BorderBrush="#FFD0D0D0" BorderThickness="0,1,0,0" Padding="20,10">
            <DockPanel LastChildFill="False">
                <Button Name="CancelButton" DockPanel.Dock="Right" Content="Cancel" Width="90" Height="24" Margin="5,0,0,0" IsCancel="True"/>
                <Button Name="SelectButton" DockPanel.Dock="Right" Content="Select" Width="90" Height="24" IsDefault="True" IsEnabled="False"/>
            </DockPanel>
        </Border>
        <ScrollViewer Name="Scroller" VerticalScrollBarVisibility="Auto" Focusable="False">
            <StackPanel Margin="20,16,20,18">
                <Border Name="MessageBorder" BorderThickness="1" Padding="10,8" Margin="0,0,0,12" Visibility="Collapsed">
                    <TextBlock Name="MessageText" TextWrapping="Wrap"/>
                </Border>
                <TextBlock Text="Select an existing app" FontSize="14" FontWeight="SemiBold"/>
                <TextBlock Text="Sign in to list the app registrations of your organization that this tool can use. Nothing is changed. The sign-in uses the app Microsoft Graph Command Line Tools with the permissions Application.Read.All and Directory.Read.All. An administrator may have to approve them." TextWrapping="Wrap" Margin="0,4,0,8"/>
                <Button Name="FindButton" Content="Sign in and list apps" Width="150" Height="24" HorizontalAlignment="Left"/>
                <ListBox Name="AppList" AutomationProperties.Name="Entra apps" MaxHeight="230" Margin="0,8,0,0" HorizontalContentAlignment="Stretch" ScrollViewer.HorizontalScrollBarVisibility="Disabled" Visibility="Collapsed">
                    <ListBox.ItemContainerStyle>
                        <Style TargetType="ListBoxItem">
                            <Setter Property="IsEnabled" Value="{Binding IsSuitable}"/>
                            <Setter Property="AutomationProperties.Name" Value="{Binding Name}"/>
                        </Style>
                    </ListBox.ItemContainerStyle>
                    <ListBox.ItemTemplate>
                        <DataTemplate>
                            <StackPanel Margin="4,4">
                                <TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                <TextBlock Text="{Binding ClientId}"/>
                                <TextBlock Text="{Binding Status}" TextWrapping="Wrap"/>
                            </StackPanel>
                        </DataTemplate>
                    </ListBox.ItemTemplate>
                </ListBox>
                <TextBlock Text="Create a new app" FontSize="14" FontWeight="SemiBold" Margin="0,18,0,0"/>
                <TextBlock Text="Registers an app in Entra with the delegated permission DeviceManagementApps.ReadWrite.All and without a secret. You need the permission to register apps. The sign-in also requests AppRegistration.Create for this." TextWrapping="Wrap" Margin="0,4,0,8"/>
                <DockPanel>
                    <Button Name="CreateButton" DockPanel.Dock="Right" Content="Create app" Width="100" Height="24" Margin="8,0,0,0"/>
                    <TextBox Name="NameBox" AutomationProperties.Name="Name of the new app" MaxLength="120" Height="24" VerticalContentAlignment="Center"/>
                </DockPanel>
                <TextBlock TextWrapping="Wrap" Margin="0,18,0,0">Does your organization block the app from Microsoft? <Hyperlink Name="ManualLink">Register an app in the Entra admin center</Hyperlink></TextBlock>
            </StackPanel>
        </ScrollViewer>
    </DockPanel>
</Window>
'@
    $Dialog = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $XAML))
    $Dialog.Icon = $IconBase64
    $Dialog.Owner = $Owner
    #A list with a long message is too high for small screens. Then the content scrolls
    $Dialog.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height
    $AppList = $Dialog.FindName("AppList")
    $NameBox = $Dialog.FindName("NameBox")
    $NameBox.Text = "WingetIntunePackager"
    #Shared with the event handlers. DuplicateName is the name that the user has been warned about
    $State = @{ Result = $null; SignIn = $null; Scopes = ""; DuplicateName = $null; IsCreating = $false; IsClosed = $false }
    $ManualText = "Register an app in the Entra admin center with these values, then enter its tenant ID and client ID in the connection settings:`n" +
    "- Supported account types: single tenant only`n" +
    "- Redirect URI for public client/native: $DefaultRedirectUri`n" +
    "- API permission: Microsoft Graph, delegated, $IntunePermission, with admin consent"

    $ShowMessage = {
        param ($Text, $Type)
        Show-Message $Dialog.FindName("MessageBorder") $Text $Type
        $Dialog.FindName("Scroller").ScrollToTop()
    }
    #Sign in, unless there is already a token for these permissions. Returns whether there is one
    $SignIn = {
        param ($Scopes)
        if ($State.SignIn -and $State.Scopes -eq $Scopes -and $State.SignIn.ExpiresOn -gt [datetime]::UtcNow.AddMinutes(5)) {
            return $true
        }
        & $ShowMessage "The sign-in window from Microsoft opens in a moment. The first time, this takes longer because the module Microsoft.Graph.Authentication is installed for your user account." "Info"
        try {
            #After the first sign-in, stay in the same tenant with the same account
            $Tenant = if ($State.SignIn) { $State.SignIn.TenantId } else { $TenantId }
            $State.SignIn = Get-MicrosoftGraphToken $Scopes $Tenant $State.SignIn.Account $Dialog
            $State.Scopes = $Scopes
            & $ShowMessage
            return !$State.IsClosed
        }
        catch {
            $Text = "The sign-in did not work.`n$($_.Exception.Message)"
            if ($Text -notmatch 'cancell?ed') {
                $Text += "`n`nIf your organization blocks the app Microsoft Graph Command Line Tools: $ManualText"
            }
            & $ShowMessage $Text "Warning"
            return $false
        }
    }
    $Close = {
        param ($Values)
        $State.Result = [pscustomobject](@{ TenantId = $State.SignIn.TenantId } + $Values)
        $Dialog.DialogResult = $true
    }
    $SelectApp = {
        $App = $AppList.SelectedItem
        if ($App.IsSuitable) {
            & $Close @{ Name = $App.Name; ClientId = $App.ClientId; RedirectUri = $App.RedirectUri; IsApproved = $App.IsApproved; IsNew = $false }
        }
    }

    $Dialog.FindName("FindButton").add_Click({
            if (!(& $SignIn "Application.Read.All Directory.Read.All")) {
                return
            }
            & $ShowMessage "Loading the apps of $($State.SignIn.Account)..." "Info"
            $Dialog.Content.IsEnabled = $false
            Start-BackgroundTask "EntraApp" { param ($Token) Get-EntraApp $Token } @{ Token = $State.SignIn.Token } {
                param ($Result, $ErrorText)
                $Dialog.Content.IsEnabled = $true
                if ($ErrorText) {
                    & $ShowMessage "The apps could not be listed.`n$ErrorText" "Error"
                    return
                }
                $Apps = [object[]]@($Result | Where-Object { $_ })
                $AppList.ItemsSource = $Apps
                $AppList.Visibility = if ($Apps) { "Visible" } else { "Collapsed" }
                if ($Apps | Where-Object { $_.IsSuitable }) {
                    & $ShowMessage
                    $AppList.SelectedIndex = 0
                    $AppList.Focus() | Out-Null
                }
                elseif ($Apps) {
                    & $ShowMessage "There is no suitable app. The apps in the list need one change, which you can make in the Entra admin center. You can also create a new app." "Info"
                }
                else {
                    & $ShowMessage "There is no suitable app. You can create a new one." "Info"
                }
            }
        })
    $AppList.add_SelectionChanged({
            $Dialog.FindName("SelectButton").IsEnabled = [bool]$AppList.SelectedItem.IsSuitable
        })
    $AppList.add_MouseDoubleClick({
            & $SelectApp
        })
    $Dialog.FindName("SelectButton").add_Click({
            & $SelectApp
        })
    $Dialog.FindName("CreateButton").add_Click({
            $Name = $NameBox.Text.Trim()
            if (!$Name) {
                & $ShowMessage "Enter a name for the new app." "Error"
                $NameBox.Focus() | Out-Null
                return
            }
            if (!(& $SignIn "AppRegistration.Create Application.Read.All")) {
                return
            }
            & $ShowMessage "Creating the app $Name..." "Info"
            $Dialog.Content.IsEnabled = $false
            $State.IsCreating = $true
            $State.NewName = $Name
            $Parameters = @{ Token = $State.SignIn.Token; Name = $Name; AllowDuplicate = $Name -eq $State.DuplicateName }
            Start-BackgroundTask "EntraApp" { param ($Token, $Name, $AllowDuplicate) New-EntraApp $Token $Name -AllowDuplicate:$AllowDuplicate } $Parameters {
                param ($Result, $ErrorText)
                $Dialog.Content.IsEnabled = $true
                $State.IsCreating = $false
                $NewApp = @($Result)[0]
                if ($NewApp.ClientId) {
                    & $Close @{ Name = $State.NewName; ClientId = $NewApp.ClientId; RedirectUri = $DefaultRedirectUri; IsApproved = $false; IsNew = $true }
                }
                elseif ($NewApp.IsDuplicate) {
                    $State.DuplicateName = $State.NewName
                    & $ShowMessage "There is already an app with the name $($State.NewName). Nothing was created. Change the name, or select Create app again to create another app with this name." "Warning"
                }
                else {
                    & $ShowMessage "The app could not be created.`n$ErrorText" "Error"
                }
            }
        })
    $Dialog.FindName("ManualLink").add_Click({
            & $ShowMessage $ManualText "Info"
            Open-Url "https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade"
        })
    #The window would only grow downwards, out of the screen
    $Dialog.add_SizeChanged({
            if ($Dialog.IsLoaded) {
                $Dialog.Top = [Math]::Max(0, $Dialog.Top - ($_.NewSize.Height - $_.PreviousSize.Height) / 2)
            }
        })
    $Dialog.add_Closing({
            #Closing now would lose the client ID of the new app
            if ($State.IsCreating) {
                $_.Cancel = $true
                return
            }
            $State.IsClosed = $true
            if ($Script:SignInProcess) {
                Stop-SignInProcess
            }
        })

    $Dialog.ShowDialog() | Out-Null
    Stop-BackgroundTask "EntraApp"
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

#Wait for an installation, but let the pop-up answer Windows. Otherwise the compiled EXE often crashes after a long wait
function Wait-Installer ($Process) {

    #The user has declined the admin rights
    if (!$Process) {
        return
    }
    #Without this, PowerShell cannot read the exit code later
    $null = $Process.Handle
    while (!$Process.WaitForExit(50)) {
        $PopUpWindow.Dispatcher.Invoke([action] {}, "Background")
    }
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

#Run winget with the given arguments and return its output
function Invoke-Winget {

    foreach ($Try in 1..3) {
        $Output = & $Winget @args
        #winget sometimes ends with this internal error if it runs several times at once
        if ($LASTEXITCODE -ne -1978335231) {
            break
        }
        Start-Sleep -Milliseconds 500
    }
    $Output
}

#Search winget and return name, ID and version of each app
function Get-WingetAppList ($SearchApp) {

    #Search for winget apps
    $AppResult = Invoke-Winget search $SearchApp --accept-source-agreements --source winget

    #Start Convertion of winget format to an array. Check if "-----" exists
    if (!($AppResult -match "-----")) {
        #winget returns this code if there is no match
        if ($LASTEXITCODE -notin 0, -1978335212) {
            throw "winget reported: $(@($AppResult | Where-Object { $_.Trim() })[-1])"
        }
        return
    }

    #Split winget output to lines
    #East Asian characters are two columns wide in the output, so add a placeholder after each of them
    $wide = '[\u1100-\u115F\u2E80-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE6F\uFF00-\uFF60\uFFE0-\uFFE6]'
    $lines = $AppResult -split "\r?\n" | Where-Object { $_ } | ForEach-Object { $_ -replace $wide, "`$0$([char]0)" }

    # Find the line that starts with "------"
    $fl = 0
    while (-not $lines[$fl].StartsWith("-----")) {
        $fl++
    }

    #The titles depend on the language of winget, so use the column positions: Name, ID, Version and sometimes more.
    #There may be only one space between two titles, so a column also needs a space in front of it in every line
    $rows = @($lines | Select-Object -Skip ($fl + 1))
    $columns = @([regex]::Matches($lines[$fl - 1], '\S+') | ForEach-Object { $_.Index } | Where-Object {
            $start = $_
            $start -eq 0 -or !($rows | Where-Object { $_.Length -ge $start -and $_[$start - 1] -ne ' ' })
        })
    $idStart = $columns[1]
    $versionStart = $columns[2]

    # Now cycle in real package and split accordingly
    foreach ($line in $rows) {
        if ($line.Length -gt $versionStart) {
            $versionEnd = if ($columns.Count -gt 3) { [Math]::Min($columns[3], $line.Length) } else { $line.Length }
            [pscustomobject]@{
                Name    = $line.Substring(0, $idStart).Replace("$([char]0)", "").TrimEnd()
                Id      = $line.Substring($idStart, $versionStart - $idStart).TrimEnd()
                Version = $line.Substring($versionStart, $versionEnd - $versionStart).TrimEnd()
            }
        }
    }
}

#Get all versions of an app, newest first
function Get-WingetAppVersion ($AppID) {

    $AppResult = Invoke-Winget show --id $AppID --exact --versions --source winget --accept-source-agreements
    $InList = $false
    foreach ($Line in $AppResult -split "\r?\n" | Where-Object { $_.Trim() }) {
        if ($InList) {
            $Line.Trim()
        }
        elseif ($Line.StartsWith("---")) {
            $InList = $true
        }
    }
}

#Get the details and the icon of an app. Returns nothing if winget does not find the app or the version
function Get-WingetAppInfo ($AppID, $AppVersion) {

    #Find-AppIcon adds the icon to this table
    $AppInfo = @{}

    #Search for winget apps
    if ($AppVersion) {
        $AppResult = Invoke-Winget show --id $AppID --exact --source winget --version $AppVersion --accept-source-agreements
    }
    else {
        $AppResult = Invoke-Winget show --id $AppID --exact --source winget --accept-source-agreements
    }

    #Check if App and Version exists
    if (!($AppResult -match [regex]::Escape("[$AppID]"))) {
        return
    }

    #Split winget output to lines
    $lines = $AppResult -split "\r?\n" | Where-Object { $_ }

    #Find the line that contains AppID (should be 1st line)
    $fl = 0
    while ($lines[$fl] -notmatch [regex]::Escape("[$AppID]")) {
        $fl++
    }

    #Get App ID
    $AppInfo.ID = ($lines[$fl] -split "[\[\]]")[-2]

    #Get App Version
    if (!$AppVersion) {
        $AppVersion = $lines[$fl + 1].Split(":", 2)[1].Trim()
    }
    $AppInfo.Version = $AppVersion

    #Get Other App info from online yaml (and in local if exists)
    $AppUrl = ($AppInfo.ID).Replace(".", "/")
    $AppFirstChar = $AppID.Substring(0, 1).ToLower()
    $url = "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/$($AppFirstChar)/$($AppUrl)/$($AppVersion)/$($AppInfo.ID)"
    #Localized manifests can be incomplete, so read en-US first and let the localized values override it
    $OtherInfo = @()
    foreach ($Locale in @("en-US", (Get-UICulture).Name) | Select-Object -Unique) {
        try {
            $Manifest = Invoke-WebRequest -UseBasicParsing -Uri "$url.locale.$Locale.yaml"
            $OtherInfo += $Manifest.Content -split "\r?\n" | Where-Object { $_ }
        }
        catch {
            Write-Verbose "No $Locale manifest: $_"
        }
    }
    #Some apps only have a manifest in another language
    if (!$OtherInfo) {
        try {
            $Manifest = Invoke-WebRequest -UseBasicParsing -Uri "$url.yaml"
            if ($Manifest.Content -match '(?m)^DefaultLocale:\s*(\S+)') {
                $Manifest = Invoke-WebRequest -UseBasicParsing -Uri "$url.locale.$($Matches[1]).yaml"
                $OtherInfo = @($Manifest.Content -split "\r?\n" | Where-Object { $_ })
            }
        }
        catch {
            Write-Verbose "No manifest: $_"
        }
    }

    #Get App info from manifest
    for ($i = 0; $i -lt $OtherInfo.Count; $i++) {
        if ($OtherInfo[$i] -match '^(Publisher|PackageName|ShortDescription|Description|PackageUrl|PrivacyUrl|Author):(.*)$') {
            $Key = $Matches[1]
            $Value = $Matches[2].Trim()
            #A block like "Description: |-" starts in the next line. Only "|" keeps the line breaks
            $Separator = " "
            if ($Value -match '^([|>])[+-]?\d*$') {
                $Separator = if ($Matches[1] -eq "|") { "`r`n" } else { " " }
                $Value = ""
            }
            while ($i + 1 -lt $OtherInfo.Count -and $OtherInfo[$i + 1].StartsWith(" ")) {
                $Value += $Separator + $OtherInfo[$i + 1].Trim()
                $i++
            }
            $Value = $Value.Trim()
            #Remove quotes around the value
            if ($Value -match "^'(.*)'$") {
                $Value = $Matches[1] -replace "''", "'"
            }
            elseif ($Value -match '^"(.*)"$') {
                $Value = $Matches[1] -replace '\\"', '"'
            }
            $AppInfo[$Key] = $Value
        }
    }

    if (!$AppInfo.PackageName) {
        $AppInfo.PackageName = $AppInfo.ID
    }

    #Get the requirements
    try {
        $Manifest = Invoke-WebRequest -UseBasicParsing -Uri "$url.installer.yaml"
        $AppInfo.Requirement = Get-ManifestRequirement ($Manifest.Content -split "\r?\n")
    }
    catch {
        Write-Verbose "No installer manifest: $_"
    }

    #Get app icon
    Find-AppIcon @(Get-ManifestIcon $OtherInfo)
    return $AppInfo
}

#Get the device architectures and the minimum Windows build from a winget installer manifest
function Get-ManifestRequirement ($ManifestLines) {

    #Values at the root apply to all installers that do not have their own value
    $Root = @{}
    $Installers = @()
    $Current = $Root
    $InstallerIndent = $null
    $InUnsupported = $false
    foreach ($Line in $ManifestLines) {
        if ($Line -match '^Installers:') {
            #The first list item shows how far the installers are indented
            $InstallerIndent = -1
        }
        elseif ($Line -match '^[A-Za-z]') {
            $InstallerIndent = $null
            $InUnsupported = $false
            $Current = $Root
        }
        elseif ($null -ne $InstallerIndent -and $Line -match '^(\s*)-\s') {
            if ($InstallerIndent -eq -1) {
                $InstallerIndent = $Matches[1].Length
            }
            if ($Matches[1].Length -eq $InstallerIndent) {
                $InUnsupported = $false
                $Current = @{}
                $Installers += $Current
            }
        }

        if ($Line -match '^[\s-]*(Architecture|MinimumOSVersion):\s*(\S+)') {
            $Current[$Matches[1]] = $Matches[2].Trim("'", '"')
            $InUnsupported = $false
        }
        elseif ($Line -match '^[\s-]*UnsupportedOSArchitectures:') {
            $Current.Unsupported = @()
            $InUnsupported = $true
        }
        elseif ($InUnsupported -and $Line -match '^\s*-\s+(\w+)\s*$') {
            $Current.Unsupported += $Matches[1]
        }
        elseif ($Line -match ':') {
            $InUnsupported = $false
        }
    }
    if (!$Installers) {
        return
    }

    #x86 apps also run on x64 and ARM64 devices. x64 apps only run on ARM64 devices with Windows 11, so leave that to the user
    $Devices = @{ x86 = "x86", "x64", "arm64"; neutral = "x86", "x64", "arm64"; x64 = "x64"; arm = "arm64"; arm64 = "arm64" }
    $Architectures = foreach ($Installer in $Installers) {
        $Unsupported = if ($Installer.ContainsKey("Unsupported")) { $Installer.Unsupported } else { $Root.Unsupported }
        $Devices["$($Installer.Architecture)"] | Where-Object { $_ -and $_ -notin $Unsupported }
    }
    #winget selects an installer that fits, so the lowest version is enough
    $Builds = foreach ($Installer in $Installers) {
        $Version = if ($Installer.MinimumOSVersion) { $Installer.MinimumOSVersion } else { $Root.MinimumOSVersion }
        if ($Version -match '^10\.0\.(\d+)') { [int]$Matches[1] } else { 0 }
    }
    if ($Architectures) {
        @{
            Architectures = @("x86", "x64", "arm64" | Where-Object { $_ -in $Architectures })
            MinimumBuild  = ($Builds | Measure-Object -Minimum).Minimum
        }
    }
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
    if (!$IconCache.Database) {
        $Json = (Invoke-WebRequest -UseBasicParsing -Uri $IconDatabaseUrl -TimeoutSec 30).Content
        #Some keys only differ in case, which ConvertFrom-Json only supports with -AsHashtable (PowerShell 7)
        if ($PSVersionTable.PSEdition -eq "Core") {
            $IconCache.Database = ($Json | ConvertFrom-Json -AsHashtable)["icons_and_screenshots"]
        }
        else {
            $Serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
            $Serializer.MaxJsonLength = [int]::MaxValue
            $IconCache.Database = $Serializer.DeserializeObject($Json)["icons_and_screenshots"]
        }
    }

    #Generic entries use the ID without publisher, in lower case and with dashes
    $GenericID = ($AppID -replace '^[^.]+\.', '').ToLowerInvariant() -replace '[._ ]', '-'
    $IconDatabase = $IconCache.Database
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
    #A background task that is still running must not overwrite the current icon
    $IconFile = "$Location\AppIcon-$([guid]::NewGuid()).png"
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

#Create the package that installs the app with Winget-Install. Returns the paths that New-IntuneApp needs
function New-WingetInstallPackage ($AppID) {

    $ErrorActionPreference = "Stop"

    # Package .intunewin file
    if (!(Test-Path "$Location/Winget-Install*")) {
        Get-GithubRepository $WIGithubLink
    }
    $DetectionScriptPath = (Get-Item "$Location\Winget-Install*").FullName
    $DetectionScriptFile = "$DetectionScriptPath\winget-detect.ps1"
    $DetectionScriptContent = Get-Content $DetectionScriptFile
    $DetectionScriptContent[1] = '$AppToDetect = "' + $AppID + '"'
    $DetectionScriptContent | Set-Content -Path $DetectionScriptFile -Force
    $IntuneWinFile = "$DetectionScriptPath\winget-install.intunewin"
    if (!(Test-Path $IntuneWinFile)) {
        New-IntuneWinFile $DetectionScriptPath "winget-install.ps1"
        if (!(Test-Path $IntuneWinFile)) {
            throw "The .intunewin package could not be created."
        }
    }
    [pscustomobject]@{
        IntuneWinFile   = $IntuneWinFile
        DetectionScript = $DetectionScriptFile
    }
}

#Create the app in Intune and return it. The Intune module reports errors as warnings
function New-IntuneApp ($Package, $IconFile, $Win32AppArgs, $Architectures) {

    Import-Module -Name IntuneWin32App -RequiredVersion $IntuneWin32AppVers

    $Win32AppArgs.FilePath = $Package.IntuneWinFile
    # Create MSI detection rule
    $Win32AppArgs.DetectionRule = New-IntuneWin32AppDetectionRuleScript -ScriptFile $Package.DetectionScript
    # Convert image file to icon
    if ($IconFile) {
        $Win32AppArgs.Icon = New-IntuneWin32AppIcon -FilePath $IconFile
    }

    #The module sends the token expiry date as HTTP header. In PowerShell 7, some cultures (e.g. ko-KR) format it with
    #non-ASCII characters, which makes every request fail
    [cultureinfo]::CurrentCulture = [cultureinfo]::InvariantCulture
    #The output can also contain a renewed token, so only return the app
    $App = Add-IntuneWin32App @Win32AppArgs | Where-Object { $_.id } | Select-Object -Last 1
    if ($App) {
        Set-IntuneAppArchitecture $App.id $Architectures
        $App
    }
}

#Set the device architectures of an app in Intune. The Intune module only knows x86 and x64
function Set-IntuneAppArchitecture ($AppID, $Architectures) {

    $Request = @{
        Method      = "Patch"
        Uri         = "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppID"
        Headers     = @{ Authorization = $Global:AuthenticationHeader.Authorization }
        ContentType = "application/json"
        Body        = @{ "@odata.type" = "#microsoft.graph.win32LobApp"; allowedArchitectures = $Architectures -join "," } | ConvertTo-Json
    }
    foreach ($Try in 1..3) {
        try {
            Invoke-RestMethod @Request | Out-Null
            return
        }
        catch {
            $ErrorText = $_.Exception.Message
        }
        #Intune may still be processing the upload
        Start-Sleep -Seconds 3
    }
    Write-Warning "The app was created, but the device architectures ($($Architectures -join ', ')) could not be set. Set them in Intune in the requirements of the app. $ErrorText"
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
        $SP = Start-Process "powershell.exe" -Verb RunAs -ArgumentList "-ExecutionPolicy ByPass -Command ""$ResetModulePath Install-PackageProvider -Name nuget -Force""" -PassThru
        Wait-Installer $SP
        if ($SP.ExitCode -ne "0") {
            $PopUpLabel.Foreground = "red"
            Start-PopUp "NuGet is not installed. Closing..."
            Start-Sleep 3
            Close-PopUp
            Exit 1
        }
    }
    Start-PopUp "Installing IntuneWin32App... (Admin rights needed)"
    $SP = Start-Process "powershell.exe" -Verb RunAs -ArgumentList "-ExecutionPolicy ByPass -Command ""$ResetModulePath Install-Module -Name IntuneWin32App -RequiredVersion $($IntuneWin32AppVers) -Force""" -PassThru
    Wait-Installer $SP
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