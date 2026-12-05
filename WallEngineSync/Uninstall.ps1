<#
.SYNOPSIS
    WallEngine Sync Windows Kaldırma Aracı
.DESCRIPTION
    WallEngine Sync uygulamasını, kısayollarını ve Windows kayıt defteri girdisini kaldırır.
    İndirilen duvar kağıtlarının bulunduğu Papers klasörüne dokunmaz.
#>
[CmdletBinding()]
param(
    [switch]$Unattended
)

$ErrorActionPreference = "Continue"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {}

$AppName = "WallEngine Sync"
$AppKey = "WallEngineSync"
$InstallDir = Join-Path $env:LOCALAPPDATA $AppKey

Write-Host ""
Write-Host "======================================================" -ForegroundColor Yellow
Write-Host "  $AppName - Kaldırma Aracı" -ForegroundColor Yellow
Write-Host "======================================================" -ForegroundColor Yellow
Write-Host ""

$shortcutDirs = @(
    [Environment]::GetFolderPath("Desktop"),
    [Environment]::GetFolderPath("Programs"),
    [Environment]::GetFolderPath("Startup")
)

foreach ($dir in $shortcutDirs) {
    if ([string]::IsNullOrWhiteSpace($dir)) { continue }
    $shortcutPath = Join-Path $dir "$AppName.lnk"
    if ([System.IO.File]::Exists($shortcutPath)) {
        try {
            [System.IO.File]::Delete($shortcutPath)
            Write-Host "[OK] Kısayol silindi: $shortcutPath" -ForegroundColor Green
        } catch {
            Write-Host "[UYARI] Kısayol silinemedi: $shortcutPath" -ForegroundColor Yellow
        }
    }
}

$regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppKey"
if (Test-Path -LiteralPath $regPath) {
    Remove-Item -LiteralPath $regPath -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[OK] Windows Yüklü Uygulamalar kaydı silindi." -ForegroundColor Green
}

$deferredDelete = $false
if ([System.IO.Directory]::Exists($InstallDir)) {
    $normInstall = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
    $normCurrent = [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')

    if ($normInstall.Equals($normCurrent, [System.StringComparison]::OrdinalIgnoreCase)) {
        $deferredDelete = $true
        Write-Host "[OK] Kurulum klasörü çıkışta temizlenecek: $InstallDir" -ForegroundColor Green
    } else {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "[OK] Kurulum klasörü silindi: $InstallDir" -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "Not: İndirdiğiniz duvar kağıtları (Papers klasörü) silinmedi." -ForegroundColor Cyan
Write-Host "Kaldırma işlemi tamamlandı." -ForegroundColor Green

if (-not $Unattended) {
    Write-Host ""
    Write-Host "Çıkmak için bir tuşa basın..." -ForegroundColor DarkGray
    try {
        [void][System.Console]::ReadKey($true)
    } catch {
        Read-Host "Çıkmak için Enter tuşuna basın"
    }
}

if ($deferredDelete) {
    $cleanupCmd = "ping 127.0.0.1 -n 3 >nul & rmdir /s /q `"$InstallDir`""
    Start-Process -FilePath "cmd.exe" -ArgumentList "/c", $cleanupCmd -WindowStyle Hidden
}
