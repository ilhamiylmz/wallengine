<#
.SYNOPSIS
    WallEngine Papers Senkronizasyon Uygulaması
.DESCRIPTION
    Belirtilen GitHub klasöründeki dosyaları işletim sistemi sürücüsündeki Papers klasörüne
    (ör. C:\Papers) indirir. Klasör yoksa oluşturur, aynı isimde zaten var olan dosyaları
    yeniden indirmeden yalnızca yeni dosyaları indirir.
#>
[CmdletBinding()]
param(
    [string]$RepoUrl = "https://github.com/ilhamiylmz/wallengine/tree/main/Papers",
    [string]$TargetDir = "",
    [switch]$Silent,
    [switch]$NoPause,
    [int]$Retries = 3
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # Non-interactive hostlarda yoksay
}

# TLS 1.2 (ve varsa TLS 1.3) etkinleştir - Windows PowerShell 5.1 için zorunlu
try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
} catch {}
try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 12288
} catch {}
[System.Net.ServicePointManager]::DefaultConnectionLimit = 16

$AppName = "WallEngine Sync"
$AppVersion = "1.0.0"
$UserAgent = "WallEngineSync/$AppVersion"
$LogDir = Join-Path $env:LOCALAPPDATA "WallEngineSync"
$LogFile = Join-Path $LogDir "sync.log"

function Write-Log {
    param(
        [string]$Message,
        [string]$Color = "Gray"
    )
    if (-not $Silent) {
        Write-Host $Message -ForegroundColor $Color
    }
    try {
        if (-not [System.IO.Directory]::Exists($LogDir)) {
            [void][System.IO.Directory]::CreateDirectory($LogDir)
        }
        $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        [System.IO.File]::AppendAllText($LogFile, "[$timestamp] $Message`r`n", [System.Text.Encoding]::UTF8)
    } catch {
        # Log yazılamazsa uygulamayı durdurma
    }
}

function Format-FileSize {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return ("{0:N2} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N2} MB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N1} KB" -f ($Bytes / 1KB)) }
    return "$Bytes B"
}

function Get-OsDriveRoot {
    $root = ""
    try {
        $root = [System.IO.Path]::GetPathRoot([System.Environment]::SystemDirectory)
    } catch {}
    if ([string]::IsNullOrWhiteSpace($root)) {
        if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) {
            $root = $env:SystemDrive.TrimEnd('\') + "\"
        } else {
            $root = "C:\"
        }
    }
    return $root
}

function Parse-GitHubTreeUrl {
    param([string]$Url)
    $trimmed = $Url.Trim().TrimEnd('/')
    if ($trimmed -match '^https?://github\.com/([^/]+)/([^/]+)/tree/([^/]+)(?:/(.*))?$') {
        $owner = $Matches[1]
        $repo = $Matches[2]
        $branch = $Matches[3]
        $subPath = ""
        if ($Matches.ContainsKey(4) -and $null -ne $Matches[4]) {
            $subPath = $Matches[4].Trim('/')
        }
        return @{
            Owner  = $owner
            Repo   = $repo
            Branch = $branch
            Path   = $subPath
        }
    }
    throw "Geçersiz GitHub klasör URL'si: $Url"
}

function Encode-GitHubPath {
    param([string]$PathText)
    if ([string]::IsNullOrEmpty($PathText)) { return "" }
    $segments = $PathText.Split('/')
    $encoded = New-Object System.Collections.Generic.List[string]
    foreach ($seg in $segments) {
        [void]$encoded.Add([System.Uri]::EscapeDataString($seg))
    }
    return ($encoded -join '/')
}

function Invoke-GitHubJson {
    param([string]$Url)

    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.Method = "GET"
    $request.UserAgent = $UserAgent
    $request.Accept = "application/vnd.github+json"
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 30000
    $request.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate

    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
        $request.Headers.Add("Authorization", "Bearer $($env:GITHUB_TOKEN.Trim())")
    }

    $response = $null
    $reader = $null
    try {
        $response = $request.GetResponse()
        $stream = $response.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
        $jsonText = $reader.ReadToEnd()
        return ($jsonText | ConvertFrom-Json)
    } catch [System.Net.WebException] {
        $httpResp = $_.Exception.Response
        if ($null -ne $httpResp) {
            $statusCode = [int]$httpResp.StatusCode
            $remaining = $httpResp.Headers["X-RateLimit-Remaining"]
            $resetEpoch = $httpResp.Headers["X-RateLimit-Reset"]
            $errBody = ""
            try {
                $errReader = New-Object System.IO.StreamReader($httpResp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                $errBody = $errReader.ReadToEnd()
                $errReader.Dispose()
            } catch {}

            if ($statusCode -eq 403 -and $remaining -eq "0") {
                $resetInfo = ""
                if (-not [string]::IsNullOrWhiteSpace($resetEpoch)) {
                    $epoch = New-Object System.DateTime(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
                    $resetTime = $epoch.AddSeconds([double]$resetEpoch).ToLocalTime().ToString("HH:mm:ss")
                    $resetInfo = " Limit $resetTime saatinde sıfırlanacak."
                }
                throw "GitHub API istek limiti aşıldı.$resetInfo (İsteğe bağlı olarak GITHUB_TOKEN ortam değişkeni tanımlayabilirsiniz.)"
            }
            if ($errBody -match '"code"\s*:\s*"too_large"') {
                throw "GITHUB_DIR_TOO_LARGE"
            }
            throw "GitHub API hatası (HTTP $statusCode): $Url"
        }
        throw "Bağlantı hatası: $($_.Exception.Message)"
    } finally {
        if ($null -ne $reader) { $reader.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}

function Get-RemoteFilesFromContentsApi {
    param(
        [hashtable]$RepoInfo,
        [string]$CurrentSubPath,
        [string]$BasePath
    )

    $results = New-Object System.Collections.Generic.List[object]
    $encodedPath = Encode-GitHubPath $CurrentSubPath
    $apiUrl = "https://api.github.com/repos/$($RepoInfo.Owner)/$($RepoInfo.Repo)/contents/${encodedPath}?ref=$([System.Uri]::EscapeDataString($RepoInfo.Branch))"

    $items = @(Invoke-GitHubJson -Url $apiUrl)
    foreach ($item in $items) {
        if ($null -eq $item) { continue }
        if ($item.type -eq "file") {
            $relPath = $item.path
            if (-not [string]::IsNullOrEmpty($BasePath)) {
                $prefix = $BasePath.TrimEnd('/') + "/"
                if ($relPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $relPath = $relPath.Substring($prefix.Length)
                }
            }
            $downloadUrl = $item.download_url
            if ([string]::IsNullOrWhiteSpace($downloadUrl)) {
                $encItemPath = Encode-GitHubPath $item.path
                $downloadUrl = "https://raw.githubusercontent.com/$($RepoInfo.Owner)/$($RepoInfo.Repo)/$([System.Uri]::EscapeDataString($RepoInfo.Branch))/$encItemPath"
            }
            [void]$results.Add([PSCustomObject]@{
                Name         = [string]$item.name
                RelativePath = [string]$relPath
                Size         = [long]$item.size
                DownloadUrl  = [string]$downloadUrl
            })
        } elseif ($item.type -eq "dir") {
            $subItems = @(Get-RemoteFilesFromContentsApi -RepoInfo $RepoInfo -CurrentSubPath $item.path -BasePath $BasePath)
            foreach ($sub in $subItems) {
                [void]$results.Add($sub)
            }
        }
    }
    return $results
}

function Get-RemoteFilesFromTreesApi {
    param([hashtable]$RepoInfo)

    $results = New-Object System.Collections.Generic.List[object]
    $branchEnc = [System.Uri]::EscapeDataString($RepoInfo.Branch)
    $apiUrl = "https://api.github.com/repos/$($RepoInfo.Owner)/$($RepoInfo.Repo)/git/trees/${branchEnc}?recursive=1"
    $treeResponse = Invoke-GitHubJson -Url $apiUrl

    $prefix = ""
    if (-not [string]::IsNullOrEmpty($RepoInfo.Path)) {
        $prefix = $RepoInfo.Path.TrimEnd('/') + "/"
    }

    foreach ($entry in @($treeResponse.tree)) {
        if ($null -eq $entry -or $entry.type -ne "blob") { continue }
        $entryPath = [string]$entry.path
        if (-not [string]::IsNullOrEmpty($prefix)) {
            if (-not $entryPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            $relPath = $entryPath.Substring($prefix.Length)
        } else {
            $relPath = $entryPath
        }
        $encPath = Encode-GitHubPath $entryPath
        $downloadUrl = "https://raw.githubusercontent.com/$($RepoInfo.Owner)/$($RepoInfo.Repo)/$branchEnc/$encPath"
        $fileName = [System.IO.Path]::GetFileName($relPath)
        $sizeVal = [long]0
        if ($null -ne $entry.size) { $sizeVal = [long]$entry.size }
        [void]$results.Add([PSCustomObject]@{
            Name         = $fileName
            RelativePath = $relPath
            Size         = $sizeVal
            DownloadUrl  = $downloadUrl
        })
    }
    return $results
}

function Get-SafeLocalPath {
    param(
        [string]$BaseDir,
        [string]$RelativePath
    )
    $winRel = $RelativePath.Replace('/', '\').TrimStart('\')
    $fullBase = [System.IO.Path]::GetFullPath($BaseDir).TrimEnd('\') + "\"
    $candidate = [System.IO.Path]::GetFullPath((Join-Path $BaseDir $winRel))
    if (-not $candidate.StartsWith($fullBase, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Güvenli olmayan dosya yolu engellendi: $RelativePath"
    }
    return $candidate
}

function Download-FileAtomic {
    param(
        [string]$Url,
        [string]$DestinationPath,
        [int]$MaxRetries = 3
    )

    $parentDir = [System.IO.Path]::GetDirectoryName($DestinationPath)
    if (-not [System.IO.Directory]::Exists($parentDir)) {
        [void][System.IO.Directory]::CreateDirectory($parentDir)
    }

    $tempPath = $DestinationPath + ".downloading"
    $lastError = $null

    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        $response = $null
        $inStream = $null
        $outStream = $null
        try {
            if ([System.IO.File]::Exists($tempPath)) {
                [System.IO.File]::Delete($tempPath)
            }

            $request = [System.Net.HttpWebRequest]::Create($Url)
            $request.Method = "GET"
            $request.UserAgent = $UserAgent
            $request.Timeout = 60000
            $request.ReadWriteTimeout = 60000

            if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
                $request.Headers.Add("Authorization", "Bearer $($env:GITHUB_TOKEN.Trim())")
            }

            $response = $request.GetResponse()
            $inStream = $response.GetResponseStream()
            $outStream = New-Object System.IO.FileStream($tempPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)

            $buffer = New-Object byte[] 65536
            while ($true) {
                $bytesRead = $inStream.Read($buffer, 0, $buffer.Length)
                if ($bytesRead -le 0) { break }
                $outStream.Write($buffer, 0, $bytesRead)
            }

            $outStream.Flush()
            $outStream.Dispose()
            $outStream = $null
            $inStream.Dispose()
            $inStream = $null
            $response.Dispose()
            $response = $null

            if ([System.IO.File]::Exists($DestinationPath)) {
                [System.IO.File]::Delete($tempPath)
                return
            }
            [System.IO.File]::Move($tempPath, $DestinationPath)
            return
        } catch {
            $lastError = $_
            if ($null -ne $outStream) { try { $outStream.Dispose() } catch {} }
            if ($null -ne $inStream) { try { $inStream.Dispose() } catch {} }
            if ($null -ne $response) { try { $response.Dispose() } catch {} }
            if ([System.IO.File]::Exists($tempPath)) {
                try { [System.IO.File]::Delete($tempPath) } catch {}
            }
            if ($attempt -lt $MaxRetries) {
                Start-Sleep -Seconds ($attempt * 2)
            }
        }
    }

    throw $lastError
}

function Remove-StaleTempFiles {
    param([string]$DirectoryPath)
    try {
        $staleFiles = [System.IO.Directory]::GetFiles($DirectoryPath, "*.downloading", [System.IO.SearchOption]::AllDirectories)
        foreach ($stale in $staleFiles) {
            try { [System.IO.File]::Delete($stale) } catch {}
        }
    } catch {}
}

$exitCode = 0
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

try {
    if ([string]::IsNullOrWhiteSpace($TargetDir)) {
        $osDrive = Get-OsDriveRoot
        $TargetDir = Join-Path $osDrive "Papers"
    }

    if (-not $Silent) {
        Write-Host ""
        Write-Host "======================================================" -ForegroundColor Cyan
        Write-Host "  $AppName v$AppVersion" -ForegroundColor Cyan
        Write-Host "======================================================" -ForegroundColor Cyan
    }

    Write-Log "Kaynak       : $RepoUrl" "White"
    Write-Log "Hedef klasör : $TargetDir" "White"

    # Hedef klasörü oluştur (yoksa)
    if (-not [System.IO.Directory]::Exists($TargetDir)) {
        try {
            [void][System.IO.Directory]::CreateDirectory($TargetDir)
            Write-Log "Hedef klasör oluşturuldu: $TargetDir" "Green"
        } catch [System.UnauthorizedAccessException] {
            throw "Hedef klasör oluşturulamadı ($TargetDir). İlk seferde Yönetici olarak çalıştırmayı deneyin."
        }
    }

    # Önceki yarım kalmış geçici dosyaları temizle
    Remove-StaleTempFiles -DirectoryPath $TargetDir

    $repoInfo = Parse-GitHubTreeUrl -Url $RepoUrl
    Write-Log "GitHub dosya listesi alınıyor..." "Yellow"

    $remoteFiles = @()
    try {
        $remoteFiles = @(Get-RemoteFilesFromContentsApi -RepoInfo $repoInfo -CurrentSubPath $repoInfo.Path -BasePath $repoInfo.Path)
    } catch {
        if ($_.Exception.Message -eq "GITHUB_DIR_TOO_LARGE") {
            Write-Log "Klasörde 1000+ dosya tespit edildi, Git Trees API kullanılıyor..." "Yellow"
            $remoteFiles = @(Get-RemoteFilesFromTreesApi -RepoInfo $repoInfo)
        } else {
            throw
        }
    }

    $totalRemote = $remoteFiles.Count
    $toDownload = New-Object System.Collections.Generic.List[object]
    $skippedCount = 0
    $totalDownloadBytes = [long]0

    foreach ($file in $remoteFiles) {
        $localPath = Get-SafeLocalPath -BaseDir $TargetDir -RelativePath $file.RelativePath
        if ([System.IO.File]::Exists($localPath)) {
            $skippedCount++
        } else {
            [void]$toDownload.Add([PSCustomObject]@{
                RelativePath = $file.RelativePath
                Size         = $file.Size
                DownloadUrl  = $file.DownloadUrl
                LocalPath    = $localPath
            })
            $totalDownloadBytes += $file.Size
        }
    }

    Write-Log ("Toplam dosya: {0} | Zaten mevcut: {1} | İndirilecek yeni: {2}" -f $totalRemote, $skippedCount, $toDownload.Count) "Cyan"

    $downloadedCount = 0
    $failedCount = 0

    if ($toDownload.Count -eq 0) {
        Write-Log "Tüm dosyalar güncel, indirilecek yeni dosya yok." "Green"
    } else {
        Write-Log ("Toplam indirilecek boyut: {0}" -f (Format-FileSize $totalDownloadBytes)) "Cyan"
        $index = 0
        foreach ($item in $toDownload) {
            $index++
            $sizeText = Format-FileSize $item.Size
            if (-not $Silent) {
                Write-Host ("  [{0}/{1}] İndiriliyor: {2} ({3})... " -f $index, $toDownload.Count, $item.RelativePath, $sizeText) -NoNewline -ForegroundColor White
            }
            try {
                Download-FileAtomic -Url $item.DownloadUrl -DestinationPath $item.LocalPath -MaxRetries $Retries
                $downloadedCount++
                if (-not $Silent) {
                    Write-Host "OK" -ForegroundColor Green
                }
            } catch {
                $failedCount++
                if (-not $Silent) {
                    Write-Host "HATA" -ForegroundColor Red
                }
                Write-Log ("  HATA ({0}): {1}" -f $item.RelativePath, $_.Exception.Message) "Red"
            }
        }
    }

    $stopwatch.Stop()
    $elapsed = "{0:00}:{1:00}" -f [int][Math]::Floor($stopwatch.Elapsed.TotalMinutes), $stopwatch.Elapsed.Seconds

    if (-not $Silent) {
        Write-Host ""
        Write-Host "======================================================" -ForegroundColor Cyan
    }
    Write-Log ("Senkronizasyon tamamlandı ({0}) -> Yeni: {1} | Atlanan: {2} | Hatalı: {3}" -f $elapsed, $downloadedCount, $skippedCount, $failedCount) "Green"
    if (-not $Silent) {
        Write-Host "======================================================" -ForegroundColor Cyan
    }

    if ($failedCount -gt 0) {
        $exitCode = 1
    }
} catch {
    $exitCode = 1
    Write-Log "HATA: $($_.Exception.Message)" "Red"
}

if (-not $Silent -and -not $NoPause) {
    Write-Host ""
    Write-Host "Çıkmak için bir tuşa basın..." -ForegroundColor DarkGray
    try {
        [void][System.Console]::ReadKey($true)
    } catch {
        Read-Host "Çıkmak için Enter tuşuna basın"
    }
}

exit $exitCode
