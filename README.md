<div align="center">

# Winget Intune Packager
[![GitHub release (latest by date including pre-releases)](https://img.shields.io/github/v/release/Romanitho/WingetIntunePackager?include_prereleases&label=Latest%20Version&style=flat-square)](https://github.com/Romanitho/WingetIntunePackager/releases)<br>
[![GitHub all releases](https://img.shields.io/github/downloads/Romanitho/WingetIntunePackager/total?label=Total%20downloads&style=flat-square)](https://somsubhra.github.io/github-release-stats/?username=Romanitho&repository=WingetIntunePackager&page=1&per_page=1000)

</div>

Winget Intune app packager

![The step App details with 7-Zip](images/wizard.png)

This tool auto create Intune app package from Winget app repository using https://github.com/Romanitho/Winget-Install

## How it works

1. **Sign in**: Sign in to Intune. You do not have to set up anything in Entra first (see below).
1. **Select app**: Search the winget repository and select an app.
1. **App details**: The tool loads the details and the icon from winget. Change anything you want to look different in Intune, and select the version and the installation options. The device architectures and the minimum Windows version also come from winget. Without a minimum version, Windows 10 1607 is used. ARM64 devices are included if there is an ARM64 or an x86 installer. x64 apps also run on ARM64 devices with Windows 11, so select **ARM64** yourself if you want that.
1. **Create in Intune**: Check the summary and click **Create in Intune**.

The app is created without assignments. You assign it to groups in Intune. The owner is the account you are signed in with, unless you change it. The notes of the app say which version of the tool created it.

The button at the top right shows the account you are signed in with. Use it at any time to sign in with a different account, to sign out or to open the connection settings.

## Prerequisites

The tool runs on Windows only, in Windows PowerShell 5.1 or in PowerShell 7. macOS and Linux are not supported.

## Sign-in

By default, you sign in with the app *Microsoft Graph Command Line Tools* (client ID `14d82eec-204b-4c2f-b7e8-296a70dab67e`), which Microsoft provides in every organization. The tool uses Microsoft's PowerShell module `Microsoft.Graph.Authentication` for this and installs it at the first sign-in, in `%LOCALAPPDATA%\WingetIntunePackager\Modules`. If a suitable version (2.39.0 or later) is already installed, the tool uses that one.

- The tool requests the delegated permission `DeviceManagementApps.ReadWrite.All`. An administrator, at least a *Cloud Application Administrator*, has to approve it once. If you are one, the sign-in window asks you. You can approve it only for yourself or for the whole organization.
- The app only gets the permissions that your account has in Intune.
- The approval applies to the app, not to this tool. Other tools that use the same app, such as Microsoft Graph PowerShell, then have the permission too, and the tool also gets permissions that were approved for the app before.

If your organization blocks this app or you want to keep the permissions separate, use your own Entra app.

### Your own Entra app

To sign in with your own app from PowerShell 7, you need the [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/), which is part of Windows 11. Without it, the sign-in opens in your browser, and you have to use **http://localhost** as redirect URI, both in the app registration below and in the tool.

#### Select or create an app in the tool

Click the account button at the top right, then **Connection settings...** > **Select or create an app...**:

- **Sign in and list apps** shows the app registrations of your organization that the tool can use, and whether an administrator has approved them. Apps that need exactly one change are listed too, with what is missing. The tool never changes existing apps.
- **Create app** registers a new single tenant app with both redirect URIs and the delegated permission `DeviceManagementApps.ReadWrite.All`, without a secret.

The tool then fills in the connection settings. Click **Save** and sign in. An administrator, at least a *Cloud Application Administrator*, has to approve the app once. If you are one, you can do it when you sign in. Otherwise, pass on the link to the approval page from the connection settings. After the approval, the browser shows an empty page or, with **http://localhost**, an error page. You can close it.

Both ways sign in with *Microsoft Graph Command Line Tools* once and request additional permissions, which an administrator may have to approve for this app:

| Action | Delegated permissions | Role in Entra |
| --- | --- | --- |
| List apps | `Application.Read.All`, `Directory.Read.All` | None. To check the approval, for example *Global Reader* or *Application Developer* |
| Create app | `AppRegistration.Create`, `Application.Read.All` | None, unless your organization restricts app registrations. Then *Application Developer* |

If your organization blocks *Microsoft Graph Command Line Tools*, the tool cannot list or create apps. Register the app manually instead.

#### Register an app manually

1. Open the **Microsoft Entra admin center**
1. In Microsoft Entra admin center, click **App registrations**.
1. In App registrations, click **New registration**.
1. In Register an application, enter a **Name**, e.g., *WingetIntunePackager*. Leave **Supported account types** set to **Single tenant only**. Under **Redirect URI (optional)**, select **Public client/native (mobile & desktop)** and enter **https://login.microsoftonline.com/common/oauth2/nativeclient**. Click **Register**
1. Under **API permissions**, add the delegated **Microsoft Graph** permission **DeviceManagementApps.ReadWrite.All** and grant admin consent.

On the **Overview** page, you will find the tenant ID and the client ID. Enter them in the connection settings (see below).

## Connection settings
You only need these settings for your own Entra app. Without a client ID, the tool uses the app from Microsoft. If you enter only a tenant ID, you sign in to this tenant, for example as a guest.

Click the account button at the top right, then **Connection settings...**, and enter the tenant ID, the client ID and the redirect URI. The tool saves them for your user account in `%APPDATA%\WingetIntunePackager\config.env` and loads them automatically the next time. If you save different values while you are signed in, you have to sign in again.

You can also provide a file with the name config.env, for example to hand out the settings together with the tool. Place it in the same folder as the executable. It should be in the following format:
```
tenant_id=
client_id=
redirect_uri=https://login.microsoftonline.com/common/oauth2/nativeclient
```

This file is used until you save the settings in the tool. If you change the file in use while the tool is running, click **Reload config** in the settings and then **Save**.


## App icons
When you select an app, the tool looks for an icon by package ID: first in the winget manifest, then in the [UniGetUI](https://github.com/Devolutions/UniGetUI) icon database. If there is no icon or it does not fit, you can:

- drop an image file, an image or an image URL on the preview
- click **Change icon...** to load an icon from a file, a URL or the clipboard, or to search for one in the browser

PNG, JPG and ICO images are supported. Every icon is converted to a square PNG with up to 256x256 pixels before it is uploaded to Intune.

## Tests
The unit tests are in the folder `tests`. They run on Windows only and need [Pester](https://pester.dev) 5:
```powershell
Install-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99.99 -Scope CurrentUser -Force -SkipPublisherCheck
.\tests\Invoke-Tests.ps1
```

The tests do not sign in, do not upload anything and do not change your settings. GitHub runs them for every pull request, in Windows PowerShell 5.1 and in PowerShell 7.

Every change needs tests: the run fails if the tests cover less than 75 % of a function. To add tests, use the `Describe` block with the name of the function, or create a new file `tests\<Topic>.Tests.ps1` that loads `TestHelpers.ps1` in `BeforeAll`.
