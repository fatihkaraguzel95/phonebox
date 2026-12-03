<#
  Opens the extensions page of the default browser (Brave, Chrome, Edge, Vivaldi, Opera): the "Extensions" shortcut on
  the PhoneBox panel runs it. Browsers ignore brave:// / chrome:// addresses given on the command line, so the
  browser is started (or brought to the front) and the address is typed into a new tab.
#>
$ErrorActionPreference = 'Stop'

$browsers = @{
    BraveHTML  = @{ exe = 'BraveSoftware\Brave-Browser\Application\brave.exe'; page = 'brave://extensions' }
    ChromeHTML = @{ exe = 'Google\Chrome\Application\chrome.exe'; page = 'chrome://extensions' }
    MSEdgeHTM  = @{ exe = 'Microsoft\Edge\Application\msedge.exe'; page = 'edge://extensions' }
    VivaldiHTM = @{ exe = 'Vivaldi\Application\vivaldi.exe'; page = 'vivaldi://extensions' }
    OperaStable = @{ exe = 'Programs\Opera\opera.exe'; page = 'opera://extensions' }
}
$progId = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue).ProgId
# Vivaldi and Opera add an install id to their ProgId (VivaldiHTM.XXXX)
$key = @($browsers.Keys) | Where-Object { $progId -like "$_*" } | Select-Object -First 1
$order = @($key) + @('BraveHTML', 'ChromeHTML', 'MSEdgeHTM') | Where-Object { $_ }

$exe = $null; $page = $null
foreach ($k in $order) {
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
        $path = Join-Path $root $browsers[$k].exe
        if ($root -and (Test-Path $path)) { $exe = $path; $page = $browsers[$k].page; break }
    }
    if ($exe) { break }
}
if (-not $exe) { exit 1 }

$name = [IO.Path]::GetFileNameWithoutExtension($exe)
$running = @(Get-Process $name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
# starting the browser again would open a second window: an open one is brought to the front instead
if (-not $running.Count) { Start-Process $exe }
$shell = New-Object -ComObject WScript.Shell
$window = $null
for ($i = 0; $i -lt 40 -and -not $window; $i++) {
    Start-Sleep -Milliseconds 250
    $window = Get-Process $name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
}
if (-not $window) { exit 1 }

Add-Type -Namespace PhoneBox -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
'@
$handle = $window.MainWindowHandle
if ([PhoneBox.Win]::IsIconic($handle)) { [void][PhoneBox.Win]::ShowWindow($handle, 9) }   # SW_RESTORE
# Windows lets a background program take the focus only right after a key press: a lone Alt (down, up) allows it
[PhoneBox.Win]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [PhoneBox.Win]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
[void][PhoneBox.Win]::SetForegroundWindow($handle)
[void]$shell.AppActivate($window.Id)
Start-Sleep -Milliseconds 600
# never type into another program: go on only when the browser has the focus
$foregroundPid = [uint32]0
[void][PhoneBox.Win]::GetWindowThreadProcessId([PhoneBox.Win]::GetForegroundWindow(), [ref]$foregroundPid)
if ((Get-Process -Id $foregroundPid -ErrorAction SilentlyContinue).ProcessName -ne $name) { exit 2 }
# a window that was already open gets a new tab; a fresh window already shows an empty one
if ($running.Count) { $shell.SendKeys('^t'); Start-Sleep -Milliseconds 400 }
$shell.SendKeys('^l')
Start-Sleep -Milliseconds 150
$shell.SendKeys($page + '{ENTER}')
