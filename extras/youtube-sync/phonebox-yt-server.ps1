<#
  PhoneBox YouTube sync server (http://localhost:8766).
  The Brave extension (phonebox-yt-extension) posts the linked tab's player state here; the PhoneBox "YouTube" page
  on the phone shows /player, which follows that state (same video, same second, muted unless the phone's speaker
  button is turned on). The phone reaches this server over USB through "adb reverse tcp:8766 tcp:8766".
#>
$Port = 8766
# the query changes with each player version, so that saving it makes PhoneBox reload the page on the phone
$PlayerUrl = "http://localhost:$Port/player?v=3"
$PhoneBox = 'http://127.0.0.1:8765'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$Player = @'
<!doctype html>
<html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>YouTube Sync</title>
<style>
html,body{margin:0;height:100%;background:#000;overflow:hidden;font-family:Roboto,"Segoe UI",system-ui,sans-serif;color:#9aa4b2}
#p,#p iframe{position:absolute;inset:0;width:100%;height:100%;border:0}
#msg{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;text-align:center;padding:24px;font-size:18px;line-height:1.5}
#snd,#next,#prev{position:absolute;bottom:12px;width:56px;height:56px;border-radius:50%;border:0;background:rgba(0,0,0,.6);color:#fff;font-size:26px;z-index:2}
#snd{right:12px}#next{right:80px}#prev{right:148px}#next:active,#prev:active{background:rgba(255,255,255,.3)}
</style></head><body>
<div id="p"></div>
<div id="msg">Brave'de bir YouTube sekmesini açıp araç çubuğundaki PhoneBox düğmesine basın.</div>
<button id="prev" aria-label="Önceki video" hidden>⏮</button>
<button id="next" aria-label="Sonraki video" hidden>⏭</button>
<button id="snd" aria-label="Telefonun sesi"></button>
<script>
const msg = document.getElementById('msg'), snd = document.getElementById('snd'), next = document.getElementById('next'), prev = document.getElementById('prev');
const command = (cmd) => fetch('/command', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ cmd }) }).catch(() => {});
next.onclick = () => command('next');
prev.onclick = () => command('prev');
let player = null, ready = false, current = null, lastSeek = 0;
let soundOn = false;
try { soundOn = localStorage.getItem('sound') === '1'; } catch (_) {}
const drawSound = () => { snd.textContent = soundOn ? '🔊' : '🔇'; };
drawSound();
const applySound = () => { if (!ready) return; if (soundOn) { player.unMute(); player.setVolume(100); } else player.mute(); };
snd.onclick = () => {
  soundOn = !soundOn;
  try { localStorage.setItem('sound', soundOn ? '1' : '0'); } catch (_) {}
  drawSound(); applySound();
};

const tag = document.createElement('script');
tag.src = 'https://www.youtube.com/iframe_api';
document.head.append(tag);
window.onYouTubeIframeAPIReady = () => {
  player = new YT.Player('p', {
    playerVars: { playsinline: 1, controls: 0, rel: 0, disablekb: 1, mute: 1, autoplay: 1, cc_load_policy: 0, iv_load_policy: 3 },
    events: { onReady: () => { ready = true; applySound(); } },
  });
};

async function tick() {
  let s;
  const sent = performance.now();
  try { s = await (await fetch('/state', { cache: 'no-store' })).json(); } catch (_) { msg.style.display = 'flex'; msg.textContent = 'PC\'deki eşitleme sunucusuna ulaşılamıyor.'; return; }
  const rtt = performance.now() - sent;
  next.hidden = prev.hidden = !(s.linked && s.id);
  if (!s.linked || !s.id) {
    msg.style.display = 'flex';
    msg.textContent = s.linked ? 'Bağlı sekmede bir YouTube videosu açın.' : 'Brave\'de bir YouTube sekmesini açıp araç çubuğundaki PhoneBox düğmesine basın.';
    if (ready && current) { player.stopVideo(); current = null; }
    return;
  }
  if (!ready) return;
  msg.style.display = 'none';
  // where the PC's player is now: its time when it reported, plus the time since then while it plays
  const playing = !s.paused && s.t !== null;
  const expected = s.t === null ? null : s.t + (playing ? ((s.age + rtt / 2) / 1000) * s.rate : 0);
  if (s.id !== current) {
    current = s.id;
    player.loadVideoById({ videoId: s.id, startSeconds: expected || 0 });
    applySound();
    lastSeek = performance.now();
    return;
  }
  if (expected === null) { if (player.getPlayerState() === YT.PlayerState.PLAYING) player.pauseVideo(); return; }
  if (player.getPlaybackRate() !== s.rate) player.setPlaybackRate(s.rate);
  const state = player.getPlayerState();
  const drift = player.getCurrentTime() - expected;
  const settling = performance.now() - lastSeek < 2500;
  if (!playing) {
    if (state === YT.PlayerState.PLAYING || state === YT.PlayerState.BUFFERING) player.pauseVideo();
    if (Math.abs(drift) > 0.3) { player.seekTo(expected, true); lastSeek = performance.now(); }
  } else {
    if (state !== YT.PlayerState.PLAYING && state !== YT.PlayerState.BUFFERING) player.playVideo();
    if (Math.abs(drift) > 0.8 && !(settling && state === YT.PlayerState.BUFFERING)) { player.seekTo(expected + 0.2, true); lastSeek = performance.now(); }
  }
}
setInterval(tick, 500);
</script></body></html>
'@

$Adb = $null
foreach ($candidate in @(
        (Get-Command adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source),
        (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Directory -Filter 'Google.PlatformTools*' -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName 'platform-tools\adb.exe' }),
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'))) {
    if ($candidate -and (Test-Path $candidate)) { $Adb = $candidate; break }
}

# Lets the phone reach this server over USB; adb drops the forwarding when the phone is unplugged.
function Update-Reverse {
    if (-not $Adb) { return }
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $phones = @(& $Adb devices 2>$null | Where-Object { $_ -match "^(\S+)`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] } |
            Where-Object { $_ -notmatch '^emulator-|:|\._tcp' })
        foreach ($serial in $phones) {
            $list = "$(& $Adb -s $serial reverse --list 2>$null)"
            if ($list -notmatch "tcp:$Port\s+tcp:$Port") { & $Adb -s $serial reverse "tcp:$Port" "tcp:$Port" 2>$null | Out-Null }
        }
    } finally { $ErrorActionPreference = $old }
}

# Points the PhoneBox "YouTube" page at the player (once) and shows that page on the phone.
function Show-PhonePage {
    try {
        $res = Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -TimeoutSec 5
        $cfg = [Text.Encoding]::UTF8.GetString($res.RawContentStream.ToArray()) | ConvertFrom-Json
        $page = $cfg.pages | Where-Object { $_.id -eq 'youtube' } | Select-Object -First 1
        if (-not $page) {
            $page = [pscustomobject]@{ id = 'youtube'; title = 'YouTube'; icon = '▶️'; enabled = $true; widgets = @() }
            $cfg.pages = @($cfg.pages) + $page
        }
        $widget = @($page.widgets) | Where-Object { $_.id -eq 'yt' } | Select-Object -First 1
        if (-not $widget) {
            $widget = [pscustomobject]@{ type = 'html'; id = 'yt'; x = 0; y = 0; w = 12; h = 6; options = [pscustomobject]@{ url = ''; transparent = $true } }
            $page.widgets = @($page.widgets) + $widget
        }
        if ($widget.options.url -ne $PlayerUrl -or $page.enabled -ne $true) {
            $widget.options.url = $PlayerUrl
            $page.enabled = $true
            $headers = @{}
            if ($res.Headers['X-Config-Version']) { $headers['X-Config-Version'] = "$($res.Headers['X-Config-Version'])" }
            $body = [Text.Encoding]::UTF8.GetBytes(($cfg | ConvertTo-Json -Depth 50))
            Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/settings" -Method Put -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $body -TimeoutSec 10 | Out-Null
        }
        try { Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/phone/open" -Method Post -TimeoutSec 5 | Out-Null } catch { }
        Invoke-WebRequest -UseBasicParsing "$PhoneBox/api/goto/youtube?countdown=0" -Method Post -TimeoutSec 5 | Out-Null
    } catch { }
}

function Send-Response($Context, [int]$Code, [string]$Type, [string]$Text) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
    $Context.Response.StatusCode = $Code
    $Context.Response.ContentType = $Type
    $Context.Response.Headers['Cache-Control'] = 'no-store'
    $Context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Context.Response.Close()
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
try { $listener.Start() } catch { exit 0 }   # already running

$state = @{ linked = $false; id = $null; t = $null; paused = $true; rate = 1 }
$clock = [Diagnostics.Stopwatch]::StartNew()
$receivedAt = 0
$command = $null   # a command from the phone for the linked tab (next / prev video)
$nextReverse = 0
$pending = $listener.GetContextAsync()
while ($listener.IsListening) {
    if ($clock.ElapsedMilliseconds -ge $nextReverse) { Update-Reverse; $nextReverse = $clock.ElapsedMilliseconds + 10000 }
    if (-not $pending.Wait(1000)) { continue }
    $ctx = $pending.Result
    $pending = $listener.GetContextAsync()
    try {
        $req = $ctx.Request
        $path = $req.Url.AbsolutePath
        if ($req.HttpMethod -eq 'GET' -and $path -eq '/player') {
            Send-Response $ctx 200 'text/html; charset=utf-8' $Player
        } elseif ($req.HttpMethod -eq 'GET' -and $path -eq '/state') {
            $out = @{ linked = $state.linked; id = $state.id; t = $state.t; paused = $state.paused; rate = $state.rate; age = $clock.ElapsedMilliseconds - $receivedAt }
            Send-Response $ctx 200 'application/json' ($out | ConvertTo-Json -Compress)
        } elseif ($req.HttpMethod -eq 'POST' -and $path -eq '/command') {
            # from the player page on the phone; held until the extension's next state report picks it up
            if ("$($req.Headers['Origin'])" -ne "http://localhost:$Port") { Send-Response $ctx 403 'text/plain' 'forbidden'; continue }
            $body = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
            if ($body.cmd -in 'next', 'prev' -and $state.linked) { $command = "$($body.cmd)" }
            Send-Response $ctx 204 'text/plain' ''
        } elseif ($req.HttpMethod -eq 'POST' -and ($path -eq '/state' -or $path -eq '/link')) {
            # only the extension sends these; a web page in a browser carries its own http(s) Origin
            if ("$($req.Headers['Origin'])" -notmatch '^chrome-extension://') { Send-Response $ctx 403 'text/plain' 'forbidden'; continue }
            $body = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
            Send-Response $ctx 200 'application/json' (@{ cmd = $command } | ConvertTo-Json -Compress)
            $command = $null
            if ($path -eq '/link') {
                $state = @{ linked = [bool]$body.on; id = $null; t = $null; paused = $true; rate = 1 }
                $receivedAt = $clock.ElapsedMilliseconds
                if ($body.on) { Update-Reverse; Show-PhonePage }
            } else {
                # the extension reports only a linked tab, so a report also restores the link after this server restarts
                $state = @{ linked = $true; id = $body.id; t = $body.t; paused = [bool]$body.paused; rate = [double]$body.rate }
                $receivedAt = $clock.ElapsedMilliseconds
            }
        } else {
            Send-Response $ctx 404 'text/plain' 'not found'
        }
    } catch {
        try { $ctx.Response.Close() } catch { }
    }
}
