<#
  Move-Windows.ps1
  Moves every open app window onto one display. Keeps each window's size (shrunk to fit)
  and its maximized/minimized state. The mouse moves to the middle of that display too.

  Installed by Sunshine-to-Apollo into %LOCALAPPDATA%\ApolloTools, which it adds to your PATH.
  Usage (from any terminal):
    move-to m | main      move everything to the main (primary) display
    move-to a | apollo    move everything to Apollo's virtual display
    move-to 3             move everything to display 3
    move-to next | prev   move everything one display right / left (wraps around)
    move-to a -List       only show what would move
    move-main             move everything to the main (primary) display
    move-apollo           move everything to Apollo's virtual display (only exists while streaming)
    move-main -List       only show what would move (works for move-apollo too)
  Or directly:
    powershell -ExecutionPolicy Bypass -File Move-Windows.ps1 -To main|apollo|<display number> [-List]
  Hotkeys (started at logon from the Startup folder):
    Ctrl+Alt+PgUp = move-to main     Ctrl+Alt+PgDn = move-to apollo
    Ctrl+Alt+Right = next display    Ctrl+Alt+Left = previous display  (cycles, left-to-right order)
    From a Mac in Moonlight: Control + Option + fn + Up arrow / Down arrow
  Run as admin to also move windows of apps that run as admin.
#>
param(
  [string]$To = 'main',
  [switch]$List,
  [switch]$Hotkeys,  # stay running: Ctrl+Alt+PgUp = main, PgDn = Apollo, Left/Right = cycle
  [switch]$Where     # show which display each window is on
)

Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class WinMover {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct MONITORINFOEX {
    public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string szDevice; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DISPLAY_DEVICE {
    public int cb;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceString;
    public int StateFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceID;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceKey; }

  public delegate bool EnumProc(IntPtr h, IntPtr l);
  public delegate bool MonProc(IntPtr m, IntPtr dc, ref RECT r, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, MonProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool EnumDisplayDevices(string dev, uint i, ref DISPLAY_DEVICE dd, uint flags);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int idx);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT p, uint flags);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromRect(ref RECT r, uint flags);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFOEX mi);
  [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int val, int size);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);

  // Put the mouse in the middle of a display.
  public static void CenterMouse(IntPtr mon) {
    SetThreadDpiAwarenessContext(new IntPtr(-4));
    RECT r = Info(mon).rcMonitor;
    SetCursorPos((r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2);
  }

  [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public POINT pt; }
  [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
  [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint min, uint max);

  // Ctrl+Alt+<vk>, no auto-repeat. False if another program already owns it.
  public static bool AddHotkey(int id, uint vk) { return RegisterHotKey(IntPtr.Zero, id, 0x0001 | 0x0002 | 0x4000, vk); }
  // Blocks until a registered hotkey is pressed; returns its id (or -1 when the loop is told to quit).
  public static int WaitHotkey() {
    MSG m;
    while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { if (m.message == 0x0312) return m.wParam.ToInt32(); }
    return -1;
  }

  static MONITORINFOEX Info(IntPtr m) { var mi = new MONITORINFOEX(); mi.cbSize = Marshal.SizeOf(mi); GetMonitorInfo(m, ref mi); return mi; }

  // Device name (\\.\DISPLAYn) of the first active display whose adapter name contains the text.
  public static string FindDisplayByAdapter(string text) {
    for (uint i = 0; ; i++) {
      var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(dd);
      if (!EnumDisplayDevices(null, i, ref dd, 0)) return null;
      if ((dd.StateFlags & 1) != 0 && dd.DeviceString.IndexOf(text, StringComparison.OrdinalIgnoreCase) >= 0) return dd.DeviceName;
    }
  }

  // Monitor handle: null/empty device = primary display.
  public static IntPtr FindMonitor(string device) {
    SetThreadDpiAwarenessContext(new IntPtr(-4));
    if (String.IsNullOrEmpty(device)) return MonitorFromPoint(new POINT(), 1);
    IntPtr found = IntPtr.Zero;
    EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (IntPtr m, IntPtr dc, ref RECT r, IntPtr l) => {
      if (String.Equals(Info(m).szDevice, device, StringComparison.OrdinalIgnoreCase)) { found = m; return false; }
      return true; }, IntPtr.Zero);
    return found;
  }

  // The display 'step' places away from the one the active window is on, in left-to-right order (wraps).
  public static string StepDisplay(int step) {
    SetThreadDpiAwarenessContext(new IntPtr(-4));
    var mons = new List<MONITORINFOEX>();
    EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (IntPtr m, IntPtr dc, ref RECT r, IntPtr l) => { mons.Add(Info(m)); return true; }, IntPtr.Zero);
    if (mons.Count < 2) return null;
    mons.Sort((a, b) => a.rcMonitor.Left != b.rcMonitor.Left ? a.rcMonitor.Left.CompareTo(b.rcMonitor.Left) : a.rcMonitor.Top.CompareTo(b.rcMonitor.Top));
    string cur = Info(MonitorFromWindow(GetForegroundWindow(), 2)).szDevice;
    int i = mons.FindIndex(x => String.Equals(x.szDevice, cur, StringComparison.OrdinalIgnoreCase));
    if (i < 0) i = 0;
    int n = mons.Count;
    return mons[((i + step) % n + n) % n].szDevice;
  }

  // Which display each app window is on (for -Where).
  public static List<string> Where() {
    SetThreadDpiAwarenessContext(new IntPtr(-4));
    var log = new List<string>();
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h) || GetWindow(h, 4) != IntPtr.Zero) return true;
      int ex = GetWindowLong(h, -20);
      if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true;
      int cloaked; if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
      var t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.Length == 0) return true;
      RECT r; GetWindowRect(h, out r);
      log.Add(Info(MonitorFromRect(ref r, 2)).szDevice + (IsIconic(h) ? " (min)" : "") + "  " + t.ToString());
      return true;
    }, IntPtr.Zero);
    return log;
  }

  public static List<string> Run(IntPtr targetMon, bool listOnly) {
    SetThreadDpiAwarenessContext(new IntPtr(-4));   // per-monitor DPI aware: real pixel coordinates
    var log = new List<string>();
    RECT tw = Info(targetMon).rcWork;
    var skipClasses = new HashSet<string> { "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd" };

    EnumWindows((h, l) => {
      if (!IsWindowVisible(h) || GetWindow(h, 4) != IntPtr.Zero) return true;          // hidden or owned (dialogs)
      int ex = GetWindowLong(h, -20);
      if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true;                          // tool window
      int cloaked; if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
      var cls = new StringBuilder(256); GetClassName(h, cls, 256);
      if (skipClasses.Contains(cls.ToString())) return true;
      var t = new StringBuilder(512); GetWindowText(h, t, 512);
      string title = t.ToString(); if (title.Length == 0) return true;

      bool wasMin = IsIconic(h), wasMax = IsZoomed(h);
      RECT r; GetWindowRect(h, out r);
      // "already there" = the target display holds most of the window
      if (!wasMin && MonitorFromRect(ref r, 2) == targetMon) return true;
      if (wasMin) {
        // a minimized window sits off-screen; find where it restores to
        ShowWindow(h, 4); GetWindowRect(h, out r);                                        // SW_SHOWNOACTIVATE
        if (MonitorFromRect(ref r, 2) == targetMon) { ShowWindow(h, 7); return true; }
        if (listOnly) ShowWindow(h, 7);
      }
      log.Add((listOnly ? "would move: " : "moved: ") + title);
      if (listOnly) return true;

      if (wasMax) { ShowWindow(h, 9); GetWindowRect(h, out r); }                         // SW_RESTORE
      var src = Info(MonitorFromRect(ref r, 2)).rcWork;                                   // display it is on now
      int w = Math.Min(r.Right - r.Left, tw.Right - tw.Left);
      int hgt = Math.Min(r.Bottom - r.Top, tw.Bottom - tw.Top);
      int x = tw.Left + (r.Left - src.Left), y = tw.Top + (r.Top - src.Top);              // same spot, other screen
      x = Math.Max(tw.Left, Math.Min(x, tw.Right - w));
      y = Math.Max(tw.Top, Math.Min(y, tw.Bottom - hgt));
      SetWindowPos(h, IntPtr.Zero, x, y, w, hgt, 0x0014);                                 // NOZORDER | NOACTIVATE
      if (wasMax) ShowWindow(h, 3);                                                       // SW_MAXIMIZE
      else if (wasMin) ShowWindow(h, 7);                                                  // SW_SHOWMINNOACTIVE
      return true;
    }, IntPtr.Zero);
    return log;
  }
}
"@

$script:LogFile = $null
function Write-Host([string]$m) {
  Microsoft.PowerShell.Utility\Write-Host $m
  if ($script:LogFile) { Add-Content -Path $script:LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $m) }
}

if ($Where) { [WinMover]::Where() | Sort-Object; exit 0 }

function Move-To([string]$Target, [bool]$ListOnly) {
  switch -Regex ($Target) {
    '^(m|main)$'   { $device = $null; $label = 'main display' }
    '^(a|apollo)$' {
      $device = [WinMover]::FindDisplayByAdapter('SudoMaker')
      if (-not $device) { Write-Host "Apollo's virtual display isn't on right now (it only exists during a stream)."; return $false }
      $label = "Apollo virtual display ($device)"
    }
    '^(n|next|p|prev)$' {
      $device = [WinMover]::StepDisplay($(if ($Target -match '^n') { 1 } else { -1 }))
      if (-not $device) { Write-Host "Only one display is on; nothing to cycle to."; return $false }
      $label = "display $($device -replace '.*DISPLAY','')"
    }
    '^\d+$'    { $device = "\\.\DISPLAY$Target"; $label = "display $Target" }
    default    { Write-Host "Unknown target '$Target'. Use m/main, a/apollo, next/prev, or a display number."; return $false }
  }
  $mon = [WinMover]::FindMonitor($device)
  if ($mon -eq [IntPtr]::Zero) { Write-Host "Couldn't find $label."; return $false }
  Write-Host "Target: $label"
  $result = [WinMover]::Run($mon, $ListOnly)
  if (-not $ListOnly) { [WinMover]::CenterMouse($mon) }   # the mouse follows the windows
  if ($result.Count -eq 0) { Write-Host "All windows are already on the $label." } else { $result | ForEach-Object { Write-Host $_ } }
  return $true
}

if ($Hotkeys) {
  # Ctrl+Alt+PgUp = main display, Ctrl+Alt+PgDn = Apollo virtual display,
  # Ctrl+Alt+Right/Left = next/previous display. Runs until logoff.
  $script:LogFile = Join-Path $PSScriptRoot 'hotkeys.log'
  if (-not [WinMover]::AddHotkey(1, 0x21) -or -not [WinMover]::AddHotkey(2, 0x22)) {
    Write-Host "Ctrl+Alt+PgUp/PgDn is already taken (is the hotkey listener already running?)."; exit 1
  }
  $cycle = [WinMover]::AddHotkey(3, 0x27) -and [WinMover]::AddHotkey(4, 0x25)
  if (-not $cycle) { Write-Host "Ctrl+Alt+Left/Right is taken by another program; cycling hotkeys are off." }
  Write-Host "Listening: Ctrl+Alt+PgUp = main, PgDn = Apollo, Right/Left = next/previous display."
  $names = @{ 1 = 'PgUp -> main'; 2 = 'PgDn -> apollo'; 3 = 'Right -> next'; 4 = 'Left -> prev' }
  $targets = @{ 1 = 'main'; 2 = 'apollo'; 3 = 'next'; 4 = 'prev' }
  while (($id = [WinMover]::WaitHotkey()) -ge 0) {
    Write-Host "hotkey $id pressed ($($names[$id]))"
    if ($targets.ContainsKey($id)) { [void](Move-To $targets[$id] $false) }
  }
  exit 0
}

if (-not (Move-To $To ([bool]$List))) { exit 1 }
