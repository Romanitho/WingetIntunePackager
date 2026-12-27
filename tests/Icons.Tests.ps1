BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
}

Describe "Get-ManifestIcon" {
    It "returns the default theme first, then the highest resolution" {
        $Icons = @(Get-ManifestIcon @(
                "PackageName: App"
                "Icons:"
                "- IconUrl: https://example.com/dark.png"
                "  IconFileType: png"
                "  IconResolution: 256x256"
                "  IconTheme: dark"
                "- IconUrl: 'https://example.com/small.png'"
                "  IconResolution: 32x32"
                "  IconTheme: default"
                "- IconUrl: ""https://example.com/large.png"""
                "  IconResolution: 128x128"
                "  IconSha256: ABC"
                "- IconUrl: https://example.com/custom.ico"
                "  IconResolution: custom"
                "ManifestVersion: 1.10.0"
            ))
        $Icons.IconUrl | Should -Be "https://example.com/large.png", "https://example.com/small.png", "https://example.com/custom.ico", "https://example.com/dark.png"
        $Icons[0].IconSha256 | Should -Be "ABC"
    }

    It "ignores icon values outside of the list and entries without URL" {
        Get-ManifestIcon "IconUrl: https://example.com/a.png", "Icons:", "- IconFileType: png", "Tags:", "- IconUrl: https://example.com/b.png" | Should -BeNullOrEmpty
    }

    It "returns nothing without a manifest" {
        Get-ManifestIcon @() | Should -BeNullOrEmpty
    }
}

Describe "Get-IconDatabaseUrl" {
    BeforeEach {
        $Script:IconCache = @{}
        #"Case" and "case" only differ in case, like some keys in the real database
        $Database = @'
{ "icons_and_screenshots": {
    "Winget.Contoso.App": { "icon": "https://example.com/winget.png" },
    "Contoso.App": { "icon": "https://example.com/id.png" },
    "Contoso.Plain": { "icon": "https://example.com/plain.png" },
    "generic-app-name": { "icon": "https://example.com/generic.png" },
    "Winget.Contoso.Empty": { "icon": "" },
    "Case": { "icon": "https://example.com/1.png" },
    "case": { "icon": "https://example.com/2.png" },
    "wiki": { "icon": "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Logo.svg/1024px-Logo.svg.png" }
} }
'@
        Mock Invoke-WebRequest { [pscustomobject]@{ Content = $Database } }
    }

    It "finds <ID>" -ForEach @(
        @{ ID = "Contoso.App"; Url = "https://example.com/winget.png" }
        @{ ID = "Contoso.Plain"; Url = "https://example.com/plain.png" }
        @{ ID = "Contoso.Generic.App_Name"; Url = "https://example.com/generic.png" }
        @{ ID = "Contoso.Wiki"; Url = "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Logo.svg/330px-Logo.svg.png" }
    ) {
        Get-IconDatabaseUrl $ID | Should -BeExactly $Url
    }

    It "returns nothing for <_>" -ForEach "Contoso.Empty", "Contoso.Unknown" {
        Get-IconDatabaseUrl $_ | Should -BeNullOrEmpty
    }

    It "downloads the database only once" {
        Get-IconDatabaseUrl "Contoso.App" | Out-Null
        Get-IconDatabaseUrl "Contoso.Plain" | Out-Null
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
    }
}

Describe "Find-AppIcon" {
    BeforeEach {
        $Script:AppInfo = @{ ID = "Contoso.App" }
        Mock Get-ImageFromUrl { "image of $Url" }
        Mock Save-AppIcon { "saved $Image" }
        Mock Get-IconDatabaseUrl { "https://example.com/database.png" }
    }

    It "uses the first icon of the manifest" {
        Find-AppIcon @{ IconUrl = "https://example.com/1.png"; IconSha256 = "ABC" }, @{ IconUrl = "https://example.com/2.png" }
        $AppInfo.Icon | Should -Be "saved image of https://example.com/1.png"
        Should -Invoke Get-ImageFromUrl -Times 1 -Exactly -ParameterFilter { $Sha256 -eq "ABC" }
        Should -Invoke Get-IconDatabaseUrl -Times 0
    }

    It "tries the next icon if one cannot be loaded" {
        Mock Get-ImageFromUrl { throw "404" } -ParameterFilter { $Url -eq "https://example.com/1.png" }
        Find-AppIcon @{ IconUrl = "https://example.com/1.png" }, @{ IconUrl = "https://example.com/2.png" }
        $AppInfo.Icon | Should -Be "saved image of https://example.com/2.png"
    }

    It "uses the icon database if the manifest has no icon" {
        Find-AppIcon @()
        $AppInfo.Icon | Should -Be "saved image of https://example.com/database.png"
    }

    It "says that no icon was found" {
        Mock Get-IconDatabaseUrl {}
        Find-AppIcon @()
        $AppInfo.Icon | Should -BeNullOrEmpty
        $AppInfo.IconMessage | Should -BeLike "No icon found.*"
    }

    It "says that the icon could not be loaded" {
        Mock Get-ImageFromUrl { throw "404" }
        Find-AppIcon @{ IconUrl = "https://example.com/1.png" }
        $AppInfo.Icon | Should -BeNullOrEmpty
        $AppInfo.IconMessage | Should -BeLike "Icon could not be loaded.*"
    }
}

Describe "ConvertTo-Image" {
    It "reads a PNG" {
        $Image = ConvertTo-Image (New-TestPng 20 10)
        $Image.PixelWidth | Should -Be 20
        $Image.PixelHeight | Should -Be 10
    }

    It "returns the largest frame of an ICO" {
        (ConvertTo-Image (New-TestIco 16, 64, 32)).PixelWidth | Should -Be 64
    }

    It "rejects other data" {
        { ConvertTo-Image ([System.Text.Encoding]::ASCII.GetBytes("<html></html>")) } | Should -Throw "This is not a supported image.*"
    }
}

Describe "Get-ImageFromFile" {
    It "reads an image file" {
        $File = Join-Path $TestDrive "icon.png"
        [System.IO.File]::WriteAllBytes($File, (New-TestPng 24 24))
        (Get-ImageFromFile $File).PixelWidth | Should -Be 24
    }
}

Describe "Get-ImageFromUrl" {
    BeforeEach {
        $Png = New-TestPng 48 48
        $Response = [pscustomobject]@{ RawContentStream = New-Object System.IO.MemoryStream (, $Png) }
        $Requests = @{ Count = 0 }
        Mock Invoke-WebRequest { $Response }
    }

    It "loads an image" {
        (Get-ImageFromUrl " https://example.com/icon.png ").PixelWidth | Should -Be 48
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq "https://example.com/icon.png" }
    }

    It "rejects '<_>'" -ForEach "", "icon.png", "file:///C:/icon.png", "ftp://example.com/icon.png" {
        { Get-ImageFromUrl $_ } | Should -Throw "Please enter a valid http or https URL."
        Should -Invoke Invoke-WebRequest -Times 0
    }

    It "accepts the correct hash in any case" {
        $Hash = (Get-FileHash -InputStream (New-Object System.IO.MemoryStream (, $Png)) -Algorithm SHA256).Hash
        (Get-ImageFromUrl "https://example.com/icon.png" $Hash.ToLower()).PixelWidth | Should -Be 48
    }

    It "rejects a wrong hash" {
        { Get-ImageFromUrl "https://example.com/icon.png" ("0" * 64) } | Should -Throw "The icon does not match the hash*"
    }

    It "tries again after a timeout" {
        Mock Invoke-WebRequest {
            $Requests.Count++
            if ($Requests.Count -eq 1) {
                throw (New-Object System.TimeoutException)
            }
            $Response
        }
        (Get-ImageFromUrl "https://example.com/icon.png").PixelWidth | Should -Be 48
        $Requests.Count | Should -Be 2
    }

    It "does not try again after other errors" {
        Mock Invoke-WebRequest { throw "404 Not Found" }
        { Get-ImageFromUrl "https://example.com/icon.png" } | Should -Throw "404 Not Found"
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly
    }
}

Describe "Get-ImageFromDataObject" {
    BeforeEach {
        $Data = New-Object System.Windows.DataObject
    }

    It "uses the first dropped file" {
        Mock Get-ImageFromFile { "image of $Path" }
        $Data.SetData("FileDrop", [string[]]("C:\1.png", "C:\2.png"))
        Get-ImageFromDataObject $Data | Should -Be "image of C:\1.png"
    }

    It "uses a PNG stream" {
        $Data.SetData("PNG", (New-Object System.IO.MemoryStream (, (New-TestPng 40 40))))
        (Get-ImageFromDataObject $Data).PixelWidth | Should -Be 40
    }

    It "drops the alpha channel of a bitmap" {
        $Data.SetData([System.Windows.DataFormats]::Bitmap, (ConvertTo-Image (New-TestPng 30 30)))
        $Image = Get-ImageFromDataObject $Data
        $Image.PixelWidth | Should -Be 30
        $Image.Format | Should -Be ([System.Windows.Media.PixelFormats]::Bgr32)
    }

    It "loads an image URL" {
        Mock Get-ImageFromUrl { "image of $Url" }
        $Data.SetData("UnicodeText", "https://example.com/icon.png")
        Get-ImageFromDataObject $Data | Should -Be "image of https://example.com/icon.png"
    }

    It "rejects other data" {
        { Get-ImageFromDataObject $Data } | Should -Throw "No image or image URL found."
    }
}

Describe "Save-AppIcon" {
    It "saves <Width>x<Height> as a square with <Size> pixels" -ForEach @(
        @{ Width = 512; Height = 512; Size = 256 }
        @{ Width = 512; Height = 128; Size = 256 }
        @{ Width = 32; Height = 48; Size = 48 }
    ) {
        $File = Save-AppIcon (ConvertTo-Image (New-TestPng $Width $Height))
        Split-Path -Parent $File | Should -Be $Location
        $Saved = ConvertTo-Image ([System.IO.File]::ReadAllBytes($File))
        $Saved.PixelWidth | Should -Be $Size
        $Saved.PixelHeight | Should -Be $Size
    }

    It "never overwrites an older icon" {
        $Image = ConvertTo-Image (New-TestPng)
        Save-AppIcon $Image | Should -Not -Be (Save-AppIcon $Image)
    }

    It "fills the space around the image with transparent pixels" {
        $Saved = ConvertTo-Image ([System.IO.File]::ReadAllBytes((Save-AppIcon (ConvertTo-Image (New-TestPng 40 20)))))
        $Converted = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap $Saved, ([System.Windows.Media.PixelFormats]::Bgra32), $null, 0
        $Pixels = New-Object byte[] (40 * 40 * 4)
        $Converted.CopyPixels($Pixels, 40 * 4, 0)
        #Alpha value of the top left corner and of the center
        $Pixels[3] | Should -Be 0
        $Pixels[(20 * 40 + 20) * 4 + 3] | Should -Be 255
    }
}

Describe "Set-AppIcon" {
    BeforeAll {
        Add-Type -Namespace WingetIntunePackagerTests -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string className, string windowName);
[DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr dialog, int id);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr window, System.Text.StringBuilder text, int length);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
'@
    }

    BeforeEach {
        $Script:AppInfo = @{ Icon = "old.png" }
        Mock Save-AppIcon { "new.png" }
        Mock Show-AppIcon {}
    }

    It "saves and shows the new icon" {
        Set-AppIcon { "image" }
        $AppInfo.Icon | Should -Be "new.png"
        Should -Invoke Save-AppIcon -Times 1 -Exactly -ParameterFilter { $Image -eq "image" }
        Should -Invoke Show-AppIcon -Times 1 -Exactly
    }

    It "keeps the old icon and shows the reason on error" {
        $WingetIntunePackagerForm = New-Object System.Windows.Window
        $Seen = @{ Text = $null }
        #Read and close the message box while Set-AppIcon waits for it
        $Timer = New-Object System.Windows.Threading.DispatcherTimer
        $Timer.Interval = [timespan]::FromMilliseconds(100)
        $Timer.add_Tick({
                $MessageBox = [WingetIntunePackagerTests.NativeMethods]::FindWindow("#32770", "Winget Intune Packager")
                if ($MessageBox -ne [IntPtr]::Zero) {
                    $Text = New-Object System.Text.StringBuilder 1000
                    [WingetIntunePackagerTests.NativeMethods]::GetWindowText([WingetIntunePackagerTests.NativeMethods]::GetDlgItem($MessageBox, 0xFFFF), $Text, 1000) | Out-Null
                    $Seen.Text = $Text.ToString()
                    [WingetIntunePackagerTests.NativeMethods]::PostMessage($MessageBox, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
                }
            })
        $Timer.Start()
        try {
            Set-AppIcon { throw "Broken image" }
        }
        finally {
            $Timer.Stop()
        }
        $Seen.Text | Should -Match "^The icon could not be loaded\.\s+Broken image$"
        $AppInfo.Icon | Should -Be "old.png"
        Should -Invoke Show-AppIcon -Times 0
    }
}

Describe "Show-AppIcon" {
    BeforeEach {
        $AppIcon = [pscustomobject]@{ Source = "old" }
        $IconHintTextBlock = [pscustomobject]@{ Text = "old" }
    }

    It "shows the icon without locking the file" {
        $File = Join-Path $TestDrive "show.png"
        [System.IO.File]::WriteAllBytes($File, (New-TestPng 24 24))
        $Script:AppInfo = @{ Icon = $File }
        Show-AppIcon
        $AppIcon.Source.PixelWidth | Should -Be 24
        $IconHintTextBlock.Text | Should -BeNullOrEmpty
        { Remove-Item $File -ErrorAction Stop } | Should -Not -Throw
    }

    It "shows a hint if there is no icon" {
        $Script:AppInfo = @{}
        Show-AppIcon
        $AppIcon.Source | Should -BeNullOrEmpty
        $IconHintTextBlock.Text | Should -Be "Drop an image here."
        Show-AppIcon "No icon found."
        $IconHintTextBlock.Text | Should -Be "No icon found."
    }
}
