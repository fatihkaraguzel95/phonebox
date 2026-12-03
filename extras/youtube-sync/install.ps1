<#
.SYNOPSIS
  PhoneBox + YouTube sync, all in one: installs PhoneBox (agent, adb, phone app), the YouTube sync server and the
  Brave / Chrome extension, and points the Snip shortcut at Snagit when Snagit is installed.

.DESCRIPTION
  Run it from a normal PowerShell window (not "Run as administrator"):

    irm https://raw.githubusercontent.com/fatihkaraguzel95/phonebox/youtube-sync/extras/youtube-sync/install.ps1 | iex

  Or from a clone: .\extras\youtube-sync\install.ps1

  Steps:
    1. PhoneBox itself, with the repository's setup.ps1 (skipped with -SkipPhoneBox; it asks its own questions).
    2. The sync server and the extension to %LOCALAPPDATA%\PhoneBox\youtube-sync, started now and at every sign-in.
    3. The Snip shortcut on the panel opens Snagit, when Snagit is installed (skipped with -NoSnagit).
    4. Opens the browser's extensions page and the extension folder: the extension is loaded once by hand
       ("Load unpacked"), as browsers do not let a script install an extension that is not in their store.
#>
param(
    [switch]$SkipPhoneBox,
    [switch]$NoSnagit,
    [switch]$Yes,        # unattended: PhoneBox's setup takes its default answers (for agents and scripts)
    [switch]$NoOpen,     # do not open the browser's extensions page and the extension folder
    [string]$Branch = 'youtube-sync'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Raw = "https://raw.githubusercontent.com/fatihkaraguzel95/phonebox/$Branch"
$PhoneBox = 'http://127.0.0.1:8765'
$Target = Join-Path $env:LOCALAPPDATA 'PhoneBox\youtube-sync'
$Files = @('phonebox-yt-server.ps1', 'open-extensions.ps1', 'extension/manifest.json', 'extension/background.js', 'extension/content.js')

function Write-Step([string]$Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text) { Write-Host "    OK  $Text" -ForegroundColor Green }
function Write-Info([string]$Text) { Write-Host "    $Text" }
function Write-Caution([string]$Text) { Write-Host "    !   $Text" -ForegroundColor Yellow }

# 1. PhoneBox
if (-not $SkipPhoneBox) {
    Write-Step 'PhoneBox kuruluyor (setup.ps1)'
    $local = if ($PSScriptRoot) { Join-Path $PSScriptRoot '..\..\setup.ps1' }
    $setupArgs = @{}
    if ($Yes) { $setupArgs['Yes'] = $true }
    if ($local -and (Test-Path $local)) { & $local @setupArgs }
    else { & ([scriptblock]::Create((Invoke-RestMethod -UseBasicParsing "$Raw/setup.ps1"))) @setupArgs }
}

# 2. Sync server and extension
Write-Step "YouTube eşitleme dosyaları: $Target"
New-Item -ItemType Directory -Force (Join-Path $Target 'extension') | Out-Null
foreach ($file in $Files) {
    $to = Join-Path $Target ($file -replace '/', '\')
    $from = if ($PSScriptRoot) { Join-Path $PSScriptRoot ($file -replace '/', '\') }
    if ($from -and (Test-Path $from)) { Copy-Item $from $to -Force }
    else { Invoke-WebRequest -UseBasicParsing "$Raw/extras/youtube-sync/$file" -OutFile $to }
}
Write-Ok 'Sunucu ve eklenti kopyalandı'

$server = Join-Path $Target 'phonebox-yt-server.ps1'
$ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$server`""
$shell = New-Object -ComObject WScript.Shell
$link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) 'PhoneBox YouTube.lnk'))
$link.TargetPath = $ps
$link.Arguments = $arguments
$link.WindowStyle = 7
$link.Save()
Write-Ok 'Windows açılışında başlayacak (Başlangıç klasörü: PhoneBox YouTube)'

# a running copy keeps the old files: stop it before starting the new one
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*phonebox-yt-server.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Process $ps -ArgumentList $arguments -WindowStyle Hidden
$up = $false
for ($i = 0; $i -lt 10 -and -not $up; $i++) {
    Start-Sleep -Milliseconds 500
    try { Invoke-RestMethod -UseBasicParsing 'http://localhost:8766/state' -TimeoutSec 2 | Out-Null; $up = $true } catch { }
}
if ($up) { Write-Ok 'Eşitleme sunucusu çalışıyor: http://localhost:8766' } else { Write-Caution 'Eşitleme sunucusu yanıt vermedi.' }

# 3. Snip -> Snagit
if (-not $NoSnagit) {
    Write-Step 'Snip kısayolu'
    $snagit = Get-ChildItem 'C:\Program Files\TechSmith', 'C:\Program Files (x86)\TechSmith' -Recurse -Filter 'Snagit32.exe' -ErrorAction SilentlyContinue |
        Sort-Object { $_.VersionInfo.FileVersionRaw } -Descending | Select-Object -First 1
    if (-not $snagit) { Write-Info 'Snagit bulunamadı; Snip kısayolu olduğu gibi kaldı.' }
    else {
        try {
            $res = Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -TimeoutSec 5
            $cfg = [Text.Encoding]::UTF8.GetString($res.RawContentStream.ToArray()) | ConvertFrom-Json
            $snip = @($cfg.shortcuts) | Where-Object { $_.id -eq 'snip' } | Select-Object -First 1
            if (-not $snip) { Write-Info 'Panelde Snip kısayolu yok; atlandı.' }
            elseif ($snip.cmd -eq $snagit.FullName) { Write-Ok "Snip zaten Snagit'i açıyor" }
            else {
                $snip.cmd = $snagit.FullName
                $snip.label = 'Snagit'
                $headers = @{}
                if ($res.Headers['X-Config-Version']) { $headers['X-Config-Version'] = "$($res.Headers['X-Config-Version'])" }
                $body = [Text.Encoding]::UTF8.GetBytes(($cfg | ConvertTo-Json -Depth 50))
                Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -Method Put -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $body -TimeoutSec 10 | Out-Null
                Write-Ok "Snip artık Snagit'i açıyor: $($snagit.FullName)"
            }
        } catch { Write-Caution "PhoneBox ayarlarına ulaşılamadı ($($_.Exception.Message)); Snip değiştirilmedi." }
    }
}

# 3b. "Extensions" shortcut, first on the panel: opens the default browser's extensions page
Write-Step 'Eklentiler kısayolu'
try {
    $res = Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -TimeoutSec 5
    $cfg = [Text.Encoding]::UTF8.GetString($res.RawContentStream.ToArray()) | ConvertFrom-Json
    $opener = Join-Path $Target 'open-extensions.ps1'
    $shortcut = [pscustomobject]@{
        id = 'extensions'; label = 'Eklentiler'; icon = '🧩'; color = '#8b5cf6'; toggle = $false
        cmd = (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe')
        args = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$opener`""
    }
    $others = @(@($cfg.shortcuts) | Where-Object { $_.id -ne 'extensions' })
    $first = @($cfg.shortcuts)[0]
    if ($first.id -eq 'extensions' -and $first.args -eq $shortcut.args -and $first.cmd -eq $shortcut.cmd) { Write-Ok 'Eklentiler kısayolu zaten en başta' }
    else {
        $cfg.shortcuts = @($shortcut) + $others
        $headers = @{}
        if ($res.Headers['X-Config-Version']) { $headers['X-Config-Version'] = "$($res.Headers['X-Config-Version'])" }
        $body = [Text.Encoding]::UTF8.GetBytes(($cfg | ConvertTo-Json -Depth 50))
        Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -Method Put -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $body -TimeoutSec 10 | Out-Null
        Write-Ok 'Panelin Shortcuts sayfasına en başa "Eklentiler" eklendi'
    }
} catch { Write-Caution "PhoneBox ayarlarına ulaşılamadı ($($_.Exception.Message)); Eklentiler kısayolu eklenmedi." }

# 4. Extension
Write-Step 'Tarayıcı eklentisi'
$extension = Join-Path $Target 'extension'
$browser = $null; $page = $null
foreach ($candidate in @(
        @{ exe = "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe"; page = 'brave://extensions' },
        @{ exe = "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\Application\brave.exe"; page = 'brave://extensions' },
        @{ exe = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"; page = 'chrome://extensions' },
        @{ exe = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"; page = 'edge://extensions' })) {
    if (Test-Path $candidate.exe) { $browser = $candidate.exe; $page = $candidate.page; break }
}
Write-Info 'Eklentiyi bir kez elle yükleyin:'
Write-Info "  1. $(if ($page) { $page } else { 'Tarayıcının eklentiler sayfasını' }) açın, sağ üstte Geliştirici modu'nu açın."
Write-Info "  2. 'Paketlenmemiş öğe yükle' > $extension"
Write-Info '  3. PhoneBox YouTube Sync düğmesini araç çubuğuna sabitleyin.'
Write-Info "Güncellemeden sonra aynı sayfada eklentinin yenile düğmesine basın."
if (-not $NoOpen) {
    if ($browser) { try { Start-Process $browser $page } catch { } }
    try { Start-Process explorer.exe $extension } catch { }
}

Write-Step 'Hazır'
Write-Info 'Kullanım: bir YouTube sekmesinde PhoneBox YouTube Sync düğmesine basın (yeşil ON).'
Write-Info 'Telefon aynı videoyu aynı saniyede, sessiz gösterir; panelde ⏮ ⏭ önceki / sonraki video, 🔇/🔊 telefonun sesi.'
