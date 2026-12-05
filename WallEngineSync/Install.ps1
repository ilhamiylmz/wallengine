<#
.SYNOPSIS
    WallEngine Sync Windows Kurulum Aracı
.DESCRIPTION
    WallEngine Sync uygulamasını yönetici izni gerektirmeden kullanıcının Windows ortamına kurar,
    Masaüstü ve Başlat Menüsü kısayollarını oluşturur ve Program Ekle/Kaldır listesine kaydeder.
#>
[CmdletBinding()]
param(
    [switch]$AutoStart,
    [switch]$NoAutoStart,
    [switch]$RunNow,
    [switch]$NoRun,
    [switch]$Unattended
)

$ErrorActionPreference = "Stop"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {}

$AppName = "WallEngine Sync"
$AppKey = "WallEngineSync"
$AppVersion = "1.0.0"
$InstallDir = Join-Path $env:LOCALAPPDATA $AppKey
$SourceDir = $PSScriptRoot

function New-WindowsShortcut {
    param(
        [string]$ShortcutPath,
        [string]$TargetPath,
        [string]$Arguments = "",
        [string]$WorkingDirectory = "",
        [string]$Description = "",
        [string]$IconLocation = ""
    )
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $TargetPath
    if (-not [string]::IsNullOrEmpty($Arguments)) {
        $shortcut.Arguments = $Arguments
    }
    if (-not [string]::IsNullOrEmpty($WorkingDirectory)) {
        $shortcut.WorkingDirectory = $WorkingDirectory
    }
    if (-not [string]::IsNullOrEmpty($Description)) {
        $shortcut.Description = $Description
    }
    if (-not [string]::IsNullOrEmpty($IconLocation)) {
        $shortcut.IconLocation = $IconLocation
    }
    $shortcut.Save()
}

function Get-AppIconLocation {
    $imageres = Join-Path $env:SystemRoot "System32\imageres.dll"
    if ([System.IO.File]::Exists($imageres)) {
        return "$imageres,67"
    }
    return "$env:SystemRoot\System32\shell32.dll,13"
}

Write-Host ""
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  $AppName v$AppVersion - Windows Kurulumu" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""

$requiredFiles = @(
    "WallEngineSync.ps1",
    "WallEngineSync.bat",
    "RunSilent.vbs",
    "Uninstall.ps1",
    "Uninstall.bat"
)

foreach ($fileName in $requiredFiles) {
    $srcPath = Join-Path $SourceDir $fileName
    if (-not [System.IO.File]::Exists($srcPath)) {
        throw "Gerekli kurulum dosyası bulunamadı: $srcPath"
    }
}

Write-Host "Kurulum dizini : $InstallDir" -ForegroundColor White

if (-not [System.IO.Directory]::Exists($InstallDir)) {
    [void][System.IO.Directory]::CreateDirectory($InstallDir)
}

foreach ($fileName in $requiredFiles) {
    $srcPath = Join-Path $SourceDir $fileName
    $dstPath = Join-Path $InstallDir $fileName
    [System.IO.File]::Copy($srcPath, $dstPath, $true)
    try {
        Unblock-File -LiteralPath $dstPath -ErrorAction SilentlyContinue
    } catch {}
}
Write-Host "[OK] Uygulama dosyaları kopyalandı." -ForegroundColor Green

$iconLocation = Get-AppIconLocation
$launcherPath = Join-Path $InstallDir "WallEngineSync.bat"
$uninstallPath = Join-Path $InstallDir "Uninstall.bat"
$silentVbsPath = Join-Path $InstallDir "RunSilent.vbs"

# Masaüstü kısayolu
$desktopDir = [Environment]::GetFolderPath("Desktop")
if (-not [string]::IsNullOrWhiteSpace($desktopDir) -and [System.IO.Directory]::Exists($desktopDir)) {
    $desktopShortcut = Join-Path $desktopDir "$AppName.lnk"
    New-WindowsShortcut `
        -ShortcutPath $desktopShortcut `
        -TargetPath $launcherPath `
        -WorkingDirectory $InstallDir `
        -Description "GitHub Papers klasörünü senkronize eder" `
        -IconLocation $iconLocation
    Write-Host "[OK] Masaüstü kısayolu oluşturuldu." -ForegroundColor Green
}

# Başlat Menüsü kısayolu
$programsDir = [Environment]::GetFolderPath("Programs")
if (-not [string]::IsNullOrWhiteSpace($programsDir) -and [System.IO.Directory]::Exists($programsDir)) {
    $startShortcut = Join-Path $programsDir "$AppName.lnk"
    New-WindowsShortcut `
        -ShortcutPath $startShortcut `
        -TargetPath $launcherPath `
        -WorkingDirectory $InstallDir `
        -Description "GitHub Papers klasörünü senkronize eder" `
        -IconLocation $iconLocation
    Write-Host "[OK] Başlat Menüsü kısayolu oluşturuldu." -ForegroundColor Green
}

# Windows Yüklü Uygulamalar (Program Ekle / Kaldır) kaydı (HKCU - yönetici izni gerekmez)
$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppKey"
if (-not (Test-Path -LiteralPath $regPath)) {
    [void](New-Item -Path $regPath -Force)
}
New-ItemProperty -Path $regPath -Name "DisplayName" -Value $AppName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "DisplayVersion" -Value $AppVersion -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "Publisher" -Value "ilhamiylmz" -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "InstallLocation" -Value $InstallDir -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "UninstallString" -Value "`"$uninstallPath`"" -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "DisplayIcon" -Value $iconLocation -PropertyType String -Force | Out-Null
New-ItemProperty -Path $regPath -Name "NoModify" -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $regPath -Name "NoRepair" -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty -Path $regPath -Name "EstimatedSize" -Value 50 -PropertyType DWord -Force | Out-Null
Write-Host "[OK] Windows Yüklü Uygulamalar kaydı oluşturuldu." -ForegroundColor Green

# Windows açılışında otomatik çalıştırma seçeneği
$enableStartup = $false
if ($AutoStart) {
    $enableStartup = $true
} elseif (-not $NoAutoStart -and -not $Unattended) {
    Write-Host ""
    $ansStartup = Read-Host "Windows açılışında arka planda otomatik senkronizasyon yapılsın mı? (E/H) [Varsayılan: H]"
    if ($ansStartup -match '^(e|evet|y|yes)$') {
        $enableStartup = $true
    }
}

$startupDir = [Environment]::GetFolderPath("Startup")
if (-not [string]::IsNullOrWhiteSpace($startupDir) -and [System.IO.Directory]::Exists($startupDir)) {
    $startupShortcut = Join-Path $startupDir "$AppName.lnk"
    if ($enableStartup) {
        $wscriptExe = Join-Path $env:SystemRoot "System32\wscript.exe"
        New-WindowsShortcut `
            -ShortcutPath $startupShortcut `
            -TargetPath $wscriptExe `
            -Arguments "`"$silentVbsPath`"" `
            -WorkingDirectory $InstallDir `
            -Description "WallEngine Sync başlangıç senkronizasyonu" `
            -IconLocation $iconLocation
        Write-Host "[OK] Windows başlangıcına eklendi." -ForegroundColor Green
    } else {
        if ([System.IO.File]::Exists($startupShortcut)) {
            [System.IO.File]::Delete($startupShortcut)
        }
    }
}

Write-Host ""
Write-Host "Kurulum başarıyla tamamlandı!" -ForegroundColor Green
Write-Host "Uygulamayı Masaüstü veya Başlat Menüsündeki '$AppName' kısayolundan çalıştırabilirsiniz." -ForegroundColor White

# İlk senkronizasyonu şimdi çalıştırma seçeneği
$shouldRunNow = $false
if ($RunNow) {
    $shouldRunNow = $true
} elseif (-not $NoRun -and -not $Unattended) {
    Write-Host ""
    $ansRun = Read-Host "İlk senkronizasyon şimdi başlatılsın mı? (E/H) [Varsayılan: E]"
    if ([string]::IsNullOrWhiteSpace($ansRun) -or $ansRun -match '^(e|evet|y|yes)$') {
        $shouldRunNow = $true
    }
}

if ($shouldRunNow) {
    $installedScript = Join-Path $InstallDir "WallEngineSync.ps1"
    & $installedScript -NoPause
}

if (-not $Unattended) {
    Write-Host ""
    Write-Host "Çıkmak için bir tuşa basın..." -ForegroundColor DarkGray
    try {
        [void][System.Console]::ReadKey($true)
    } catch {
        Read-Host "Çıkmak için Enter tuşuna basın"
    }
}

