# Runs the real manager program on this machine, clicks through the bottom bar
# one tab at a time and keeps a picture of the window each time, so the office
# can see the tab it asked for as it actually looks.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hWnd, int x, int y, int w, int h, bool repaint);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
New-Item -ItemType Directory -Force shots | Out-Null
# The screen program runs for as long as this step does: a process started in
# an earlier step is gone by the time the program opens.
$dart = (Get-Command dart).Source
$fake = Start-Process -FilePath $dart -ArgumentList 'run','tooling/fake_screen_shot.dart' -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 6
Write-Host "fake screen process: $($fake.Id)"

# The program asks for the device's name on its first run. The office machine
# has one already, and this picture is of a machine that is set up, so the
# identity file is written before the program opens instead of answering a
# dialog with a keyboard.
$docs = Join-Path $env:USERPROFILE 'Documents\KayanAssistant'
New-Item -ItemType Directory -Force $docs | Out-Null
$identity = @'
{"deviceId":"dev-shot-manager","name":"مدير كيان","named":true,"permissionsSeen":true,"backupFolder":null,"chosenServerId":null,"chosenServerName":null,"tvScreenId":"127.0.0.1:47800","tvScreenName":"شاشة الريسبشن","tvToken":"shot-token","kioskExitHash":null}
'@
[System.IO.File]::WriteAllText((Join-Path $docs 'manager-settings.json'), $identity, (New-Object System.Text.UTF8Encoding($false)))
Write-Host 'identity written'

$exe = 'build\windows\x64\runner\Release\kayan_assistant.exe'
$p = Start-Process -FilePath $exe -PassThru
$deadline = (Get-Date).AddSeconds(45)
while ($p.MainWindowHandle -eq 0 -and (Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 500
  $p.Refresh()
}
$h = $p.MainWindowHandle
Write-Host "window handle: $h"
Start-Sleep -Seconds 12
[Win32]::SetForegroundWindow($h) | Out-Null
# The window opens at its own size, which on this machine is taller than the
# desktop: the bar at the bottom would sit under the taskbar and never be in
# the picture. It is brought inside the screen first.
[Win32]::MoveWindow($h, 0, 0, 1010, 650, $true) | Out-Null
Start-Sleep -Seconds 2
function Capture([string]$path) {
  [Win32]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 300
  $r = New-Object Win32+RECT
  [Win32]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left
  $ht = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap $w, $ht
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, $bmp.Size)
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose()
  $bmp.Dispose()
  Write-Host "saved $path ($w x $ht)"
}
Capture 'shots\0-start.png'
for ($i = 0; $i -lt 6; $i++) {
  $r = New-Object Win32+RECT
  [Win32]::GetWindowRect($h, [ref]$r) | Out-Null
  $x = [int]($r.Left + ($r.Right - $r.Left) * (($i + 0.5) / 6))
  $y = [int]($r.Bottom - 40)
  [Win32]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 200
  [Win32]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  [Win32]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 1600
  Capture ("shots\tab-{0}.png" -f $i)
  if ($i -eq 2) {
    # The screen tab: the address of the screen is typed in and connected to,
    # the same line a person in the office uses when the search finds nothing.
    [Win32]::SetCursorPos(545, 326) | Out-Null
    Start-Sleep -Milliseconds 300
    [Win32]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    [Win32]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 800
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.SendKeys]::SendWait('127.0.0.1')
    Start-Sleep -Milliseconds 500
    Capture 'shots\screen-typed.png'
    [Win32]::SetCursorPos(80, 326) | Out-Null
    Start-Sleep -Milliseconds 300
    [Win32]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    [Win32]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Seconds 4
    Capture 'shots\screen-connected.png'
  }
}
Stop-Process -Id $p.Id -Force
Stop-Process -Id $fake.Id -Force -ErrorAction SilentlyContinue
Write-Host 'done'
