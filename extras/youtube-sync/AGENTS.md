# AGENTS.md — PhoneBox YouTube Sync

Instructions for AI coding agents (Claude Code, Codex, Cursor, …) that set up, verify, repair or change the
YouTube sync extra of this fork on a user's Windows PC. Human-facing docs: [README.md](README.md) (Turkish).

## What it is

A YouTube tab in Brave / Chrome / Edge is "linked" with a toolbar button; the PhoneBox phone shows the same video at
the same second (muted by default; sound comes from the PC). The phone panel has ⏮ / ⏭ (previous / next video in
the linked tab) and 🔇/🔊 (phone sound) buttons.

```
Browser tab (YouTube) ── content.js ──> background.js ──POST /state──> phonebox-yt-server.ps1 (localhost:8766)
                                         ^   (answer: {cmd})                 │  GET /player, GET /state
                                         └── cmd next/prev ◄── POST /command ┤
                                                                             ▼  adb reverse tcp:8766 tcp:8766
PhoneBox agent (127.0.0.1:8765) ── page "youtube", Custom HTML widget (url = http://localhost:8766/player?v=N) ── phone
```

| File | Role |
|---|---|
| `install.ps1` | One-shot installer: PhoneBox (`../../setup.ps1`), sync files, autostart, Snip → Snagit, extension hints |
| `phonebox-yt-server.ps1` | HttpListener on `http://localhost:8766/`; serves `/player`, keeps the state, keeps `adb reverse` alive, creates the PhoneBox page on link |
| `extension/` | MV3 extension: `background.js` (link toggle, forwarding, commands, opens the extensions page), `content.js` (reads the player, runs next/prev), `phonebox-ui.js` (🧩 button in the PhoneBox settings page's top bar) |

Installed locations: `%LOCALAPPDATA%\PhoneBox\youtube-sync\` (server + `extension\`), autostart shortcut
`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\PhoneBox YouTube.lnk`.

## Full setup, non-interactive

Prerequisites the agent cannot do itself — ask the user, in this order:
1. On the phone: Developer options › **USB debugging** on (Samsung: Settings › About phone › Software information ›
   tap Build number 7×). Plug in with a data cable.
2. Approve "Allow USB debugging?" on the phone (tick "Always allow"). Poll `adb devices` until the state is
   `device` (not `unauthorized`).

Then run from a **non-elevated** PowerShell (PhoneBox's setup refuses an elevated one):

```powershell
$f = Join-Path $env:TEMP 'pb-yt-install.ps1'
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/fatihkaraguzel95/phonebox/main/extras/youtube-sync/install.ps1 -OutFile $f
powershell -NoProfile -ExecutionPolicy Bypass -File $f -Yes -NoOpen
```

Switches: `-Yes` (PhoneBox setup takes defaults: installs adb with winget, autostart, phone app), `-NoOpen` (no
browser / Explorer windows), `-SkipPhoneBox` (PhoneBox already installed), `-NoSnagit`, `-Branch <name>`.
Read `install.ps1` and `../../setup.ps1` before running them; both are short.

If the phone was not authorised in time, setup skips the app: authorise it, then run the installer again with
`-Yes -NoOpen` (it repairs / updates; settings in `%APPDATA%\PhoneBox` stay).

## Loading the browser extension (the only step not done by install.ps1)

Browsers do not let a script silently install an extension from outside their store (on a non-managed Windows PC,
`ExtensionInstallForcelist` policies only accept store extensions). Use one of these, in order of preference:

**A. Desktop automation (computer use / UI automation), recommended.**
1. Open `brave://extensions` (Chrome: `chrome://extensions`, Edge: `edge://extensions`). Chromium browsers **ignore**
   these addresses on the command line (`brave.exe brave://extensions` only opens a new tab): focus the browser
   and type the address into the omnibox (Ctrl+L). Once the extension is loaded, the 🧩 button left of the language
   menu on the PhoneBox settings page (`http://127.0.0.1:8765`) opens it.
   The browser window may be on another monitor: check `Screen.AllScreens` before taking screenshots.
2. Turn on **Developer mode** (top right).
3. **Load unpacked** → in the folder dialog type `%LOCALAPPDATA%\PhoneBox\youtube-sync\extension` in the path box,
   Enter, then **Select Folder**.
4. Pin it: puzzle icon → pin **PhoneBox YouTube Sync**.

**B. `--load-extension` command-line flag.** Recent Google Chrome builds ignore it; Brave and Edge may still honour
it. It only applies when the browser *starts*, so every browser process must be closed first — **ask the user before
closing their browser** (open tabs, unsaved forms). Then:
`brave.exe --load-extension="%LOCALAPPDATA%\PhoneBox\youtube-sync\extension"`. Always verify (below); fall back to A.

**C. Ask the user** to do the four steps in A (they take ~30 seconds).

Verify the extension is loaded (Brave; same layout for Chrome/Edge under their own `User Data`):

```powershell
Select-String -Path "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\*\Secure Preferences" -Pattern 'youtube-sync\\\\extension|phonebox-yt-extension' -List
```

After changing extension files, the user (or automation) must press the extension's reload ↻ on the extensions page,
then click the toolbar button again on the YouTube tab. `background.js` re-injects `content.js` into open YouTube
tabs on reload; the linked tab is kept in `chrome.storage.session`, which a reload clears.

## Verifying the whole chain

```powershell
$adb = (Invoke-RestMethod http://127.0.0.1:8765/api/info).adb          # PhoneBox agent up, adb path
& $adb devices                                                          # phone: "device"
& $adb reverse --list                                                   # must list tcp:8766 tcp:8766
Invoke-RestMethod http://localhost:8766/state                           # sync server up; linked/id/t/paused/rate/age
& $adb exec-out screencap -p > "$env:TEMP\phone.png"                    # look at the phone screen
```

With a tab linked and a video playing, `/state` shows `linked: true`, the video `id` and a growing `t`, with `age`
under ~1500 ms. Simulate the extension without a browser (testing only — it changes what the phone shows):

```powershell
$e = @{ Origin = 'chrome-extension://test' }
Invoke-RestMethod http://localhost:8766/link  -Method Post -Headers $e -ContentType 'application/json' -Body '{"on":true}'
Invoke-RestMethod http://localhost:8766/state -Method Post -Headers $e -ContentType 'application/json' -Body '{"id":"jNQXAC9IVRw","t":5,"paused":false,"rate":1}'
# end with {"on":false} — but NOT while the user has a real tab linked: it unlinks them too
```

## HTTP contract (phonebox-yt-server.ps1)

| Request | Who may send | Body / answer |
|---|---|---|
| `GET /player` | phone | the player page |
| `GET /state` | phone | `{linked,id,t,paused,rate,age}`; `age` = ms since the last report (no clock sync needed) |
| `POST /link` | Origin `chrome-extension://*` | `{on:bool}` → `{cmd:null}`; `on:true` also runs `adb reverse` and creates/opens the PhoneBox page |
| `POST /state` | Origin `chrome-extension://*` | `{id,t,paused,rate}` → `{cmd:"next"|"prev"|null}`; a report also restores `linked` after a server restart |
| `POST /command` | Origin `http://localhost:8766` (the player) | `{cmd:"next"|"prev"}`; held until the next `/state` report picks it up |

Other origins get 403. The phone reaches the server only over USB (`adb reverse`, re-applied every 10 s).

## PhoneBox facts an agent needs (agent 0.10.x)

- Settings API: `GET http://127.0.0.1:8765/api/settings` returns the config and header `X-Config-Version`;
  `PUT` the whole JSON back with that header (a stale version is refused). Saving reloads the phone panel.
  Requests carrying a foreign `Origin` get **403**, so a web page cannot call it; server-side code can.
- `POST /api/goto/<pageId>?countdown=0` shows a page; `POST /api/phone/open` wakes the phone over USB.
- The settings UI is embedded in `PhoneBoxAgent.exe`; it cannot be patched. Extend through settings + widgets.
- Panel buttons live in `shortcuts[]` (`{id,label,icon,color,cmd,args,cwd,toggle}`), shown in array order; `cmd` is
  started like Run (path, URI such as `ms-screenclip:`, or `builtin:*`) with `args`. `POST /api/run/<id>` runs one
  as if tapped on the phone (useful for testing).
- `install.ps1` points `snip` at Snagit and removes an `extensions` shortcut left by an earlier version; idempotent.
- The settings page cannot be patched, but a content script can add to it: `phonebox-ui.js` inserts a button before
  `#langSel` in the top bar (`header`: `#langSel`, `#openPhone`, `#revert`, `#save`).
- Custom HTML widget: `{type:"html", options:{url}}` shows `url` in an iframe with
  `sandbox="allow-scripts allow-same-origin allow-forms allow-modals allow-downloads"` and `allow="fullscreen; autoplay"`
  (Android 7+). Without `url`, `options.html` runs in a sandbox and gets data via `phonebox.on('state'|'push'|…)`.
- Grid is 12 × 6; the YouTube page uses one widget `x0 y0 w12 h6`, `transparent: true`.
- The phone caches the player page: when `/player` changes, bump `$PlayerUrl`'s `?v=` in the server — the server
  rewrites the widget URL on the next link, and the changed setting makes the panel reload.

## Pitfalls already hit

- Windows PowerShell 5.1 reads BOM-less files as ANSI: keep `.ps1` files that contain non-ASCII as **UTF-8 with
  BOM** (`.gitattributes` sets `eol=lf`, which 5.1 accepts).
- In PowerShell strings `"$id?"` is the variable `id?`; write `"${id}?"`.
- Set `[Console]::OutputEncoding = UTF8` before reading a child PowerShell's output, or Turkish letters break.
- `youtube.com/watch` pages refuse to be framed; only `youtube.com/embed/<id>` works (the IFrame API uses it).
- Videos whose owner disabled embedding do not play on the phone.
- Restarting the server: stop the process whose command line contains `phonebox-yt-server.ps1`, start it hidden
  (see `install.ps1`). A second copy exits at once because the port is taken.

## Changing the code

- Keep the repo copy (`extras/youtube-sync/`) as the source; `install.ps1 -SkipPhoneBox -Yes -NoOpen` from a clone
  copies it to `%LOCALAPPDATA%\PhoneBox\youtube-sync` and restarts the server.
- Bump `extension/manifest.json` `version` on extension changes and `?v=` in `$PlayerUrl` on player changes.
- Check before committing: `node --check extension/*.js`; PowerShell parse:
  `[Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$errors)`.
- `main` = upstream (`ersinkoc/phonebox`) + this extra; pull upstream changes into `main`, keep the extra under `extras/youtube-sync/`.
