<#
.SYNOPSIS
  Moves a Sunshine game-stream host to Apollo on Windows 10/11, keeping your setup.

.DESCRIPTION
  1. Asks (folder pickers) where Sunshine is installed and where Apollo should go.
  2. Backs up the Sunshine config (and any existing Apollo config) to Documents.
  3. Stops Sunshine and sets its service to Disabled (Sunshine stays installed, so you can go back).
  4. Downloads the latest Apollo release from GitHub, checks its SHA-256, installs it silently.
  5. Copies sunshine.conf, apps.json, sunshine_state.json (paired devices), credentials and covers
     into Apollo, fixing any paths that pointed at the Sunshine folder.
  6. Starts Apollo (set to start with Windows) and opens its web page.
  7. Optional extras (it asks): window-mover commands and hotkeys (move-to, Ctrl+Alt+PgUp/PgDn), which
     start at every logon as admin through a scheduled task (no UAC prompt after a reboot), and AutoHotkey v2.

  Paired Moonlight devices keep working because the pairing keys (credentials) and the
  paired-device list (sunshine_state.json) are copied as they are.

.PARAMETER SunshineDir   Skip the first picker.
.PARAMETER ApolloDir     Skip the second picker.
.PARAMETER SkipInstall   Don't download/install Apollo; only migrate into an existing install.
.PARAMETER Extras        Install the extras without asking.
.PARAMETER SkipExtras    Don't install the extras and don't ask.
.PARAMETER ExtrasOnly    Only install or update the extras and restart the hotkeys. Sunshine and Apollo aren't touched.
.PARAMETER DryRun        Show what would happen without changing anything.

.EXAMPLE
  Double-click Sunshine-to-Apollo.cmd
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File Sunshine-to-Apollo.ps1 -DryRun
.EXAMPLE
  Double-click Update-Extras.cmd   (same as -ExtrasOnly)
#>
[CmdletBinding()]
param(
    [string]$SunshineDir,
    [string]$ApolloDir,
    [switch]$SkipInstall,
    [switch]$Extras,
    [switch]$SkipExtras,
    [switch]$ExtrasOnly,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms

function Say($msg, $color = 'Gray') { Write-Host $msg -ForegroundColor $color }
function Step($msg) { Write-Host ''; Write-Host "== $msg" -ForegroundColor Cyan }
function Fail($msg) {
    Write-Host ''; Write-Host "ERROR: $msg" -ForegroundColor Red
    [void][System.Windows.Forms.MessageBox]::Show($msg, 'Sunshine to Apollo', 'OK', 'Error')
    exit 1
}
function Ask-YesNo($msg) {
    ([System.Windows.Forms.MessageBox]::Show($msg, 'Sunshine to Apollo', 'YesNo', 'Question')) -eq 'Yes'
}
function Do-It($what, [scriptblock]$action) {
    if ($DryRun) { Say "  [dry run] $what" 'Yellow' } else { Say "  $what"; & $action }
}

# ---- Admin check (installing, services and Program Files need it) ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
    IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $DryRun) {
    Say 'Restarting as administrator...' 'Yellow'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"")
    if ($SunshineDir) { $argList += @('-SunshineDir', "`"$SunshineDir`"") }
    if ($ApolloDir)   { $argList += @('-ApolloDir', "`"$ApolloDir`"") }
    if ($SkipInstall) { $argList += '-SkipInstall' }
    if ($Extras)      { $argList += '-Extras' }
    if ($SkipExtras)  { $argList += '-SkipExtras' }
    if ($ExtrasOnly)  { $argList += '-ExtrasOnly' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit
}

# ---- Helpers ----
function Get-InstallDir($displayName) {
    # Sunshine/Apollo installers leave InstallLocation empty, so use the folder of Uninstall.exe.
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $entry = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -eq $displayName } | Select-Object -First 1
    if (-not $entry) { return $null }
    if ($entry.InstallLocation) { return $entry.InstallLocation.TrimEnd('\') }
    if ($entry.UninstallString) { return (Split-Path ($entry.UninstallString.Trim('"'))) }
    return $null
}

function Pick-Folder($description, $startPath, [bool]$allowNew) {
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = $description
    $dlg.ShowNewFolderButton = $allowNew
    if ($startPath) {
        $p = $startPath
        while ($p -and -not (Test-Path $p)) { $p = Split-Path $p }   # nearest existing parent
        if ($p) { $dlg.SelectedPath = $p }
    }
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    $result = $dlg.ShowDialog($owner)
    $owner.Dispose()
    if ($result -ne 'OK') { return $null }
    return $dlg.SelectedPath
}

function Find-SunshineConfig($dir) {
    # Accept the install folder or its config folder. Old Sunshine kept files in the root.
    foreach ($c in @((Join-Path $dir 'config'), $dir)) {
        if ((Test-Path (Join-Path $c 'sunshine_state.json')) -or (Test-Path (Join-Path $c 'apps.json'))) { return $c }
    }
    return $null
}

function Set-ServiceSafe($name, $startType, [bool]$stop, [bool]$start) {
    $svc = Get-Service $name -ErrorAction SilentlyContinue
    if (-not $svc) { return $false }
    if ($stop -and $svc.Status -ne 'Stopped') {
        Do-It "Stopping $name" { Stop-Service $name -Force; (Get-Service $name).WaitForStatus('Stopped', '00:00:30') }
    }
    if ($startType) { Do-It "Setting $name to $startType" { Set-Service $name -StartupType $startType } }
    if ($start) { Do-It "Starting $name" { Start-Service $name } }
    return $true
}

# ---- Extras: window mover + AutoHotkey (step 8, or all of -ExtrasOnly) ----
$extrasDir = Join-Path $env:LOCALAPPDATA 'ApolloTools'

function Find-AutoHotkeyV2 {
    foreach ($p in @("$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe", "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe")) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Register-LogonTask($name, $exe, $arguments, $workDir) {
    # Runs at this user's logon, as admin (no UAC prompt), with no time limit and on battery too.
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute $exe -Argument $arguments -WorkingDirectory $workDir
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $name -TaskPath '\ApolloTools\' -Action $action -Trigger $trigger `
        -Principal $principal -Settings $settings -Force | Out-Null
}

function Install-Extras {
    Step "$(if (-not $ExtrasOnly) { 'Step 8: ' })Extras (move-to hotkeys and AutoHotkey)"
    $here = Join-Path $PSScriptRoot 'extras'
    if (-not (Test-Path (Join-Path $here 'Move-Windows.ps1'))) { Fail "The extras folder is missing next to this script ($here). Download the whole project, not just the .ps1." }

    # Window mover: copy, put on PATH, start at logon and now.
    Do-It "Copying move-to scripts to $extrasDir" {
        New-Item -ItemType Directory -Force $extrasDir | Out-Null
        Copy-Item "$here\*" $extrasDir -Force
    }
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($userPath -split ';') -notcontains $extrasDir) {
        Do-It "Adding $extrasDir to your PATH (so 'move-to' works in any new terminal)" {
            [Environment]::SetEnvironmentVariable('Path', ($(if ($userPath) { $userPath.TrimEnd(';') + ';' }) + $extrasDir), 'User')
        }
    }
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $hotkeyArgs = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$extrasDir\Move-Windows.ps1`" -Hotkeys"
    Do-It 'Scheduling the move-to hotkeys to start at every logon (task ApolloTools\Move-Windows Hotkeys)' {
        Register-LogonTask 'Move-Windows Hotkeys' $ps $hotkeyArgs $extrasDir
    }
    # (Re)start the hotkeys so the copy just installed is the one running. A listener started from
    # another folder is left alone: two can't hold the same hotkeys.
    $running = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*Move-Windows.ps1*-Hotkeys*' })
    $ours   = @($running | Where-Object { $_.CommandLine.IndexOf($extrasDir, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    $others = @($running | Where-Object { $_.CommandLine.IndexOf($extrasDir, [StringComparison]::OrdinalIgnoreCase) -lt 0 })
    if ($ours) {
        Do-It 'Stopping the running move-to hotkeys so the new version starts' {
            Stop-ScheduledTask -TaskPath '\ApolloTools\' -TaskName 'Move-Windows Hotkeys' -ErrorAction SilentlyContinue
            $ours | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
            # The task ignores a new start while it still counts as running.
            for ($i = 0; $i -lt 20 -and (Get-ScheduledTask -TaskPath '\ApolloTools\' -TaskName 'Move-Windows Hotkeys').State -eq 'Running'; $i++) {
                Start-Sleep -Milliseconds 250
            }
        }
    }
    if ($others) {
        Say "  Move-to hotkeys are already running from another folder: $($others[0].CommandLine)" 'Yellow'
        Say "  Left that one running. Stop it and run this again to use the copy in $extrasDir." 'Yellow'
    } else { Do-It 'Starting the move-to hotkeys now' { Start-ScheduledTask -TaskPath '\ApolloTools\' -TaskName 'Move-Windows Hotkeys' } }

    # AutoHotkey v2: install if missing (from its GitHub releases, SHA-256 checked).
    $ahk = Find-AutoHotkeyV2
    if ($ahk) { Say "  AutoHotkey v2 is already installed ($ahk)." }
    else {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Invoke-RestMethod 'https://api.github.com/repos/AutoHotkey/AutoHotkey/releases/latest' -Headers @{ 'User-Agent' = 'sunshine-to-apollo' }
        $a = $rel.assets | Where-Object { $_.name -match '^AutoHotkey_2.*_setup\.exe$' } | Select-Object -First 1
        if (-not $a) { Fail "Couldn't find the AutoHotkey v2 installer in release $($rel.tag_name)." }
        Say "  Latest AutoHotkey: $($rel.tag_name)"
        $ahkSetup = Join-Path $env:TEMP $a.name
        Do-It "Downloading and installing $($a.name)" {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest $a.browser_download_url -OutFile $ahkSetup -UseBasicParsing
            if ($a.digest -match '^sha256:(.+)$' -and (Get-FileHash $ahkSetup -Algorithm SHA256).Hash -ne $Matches[1]) {
                Remove-Item $ahkSetup -Force; Fail "AutoHotkey download check failed (SHA-256 doesn't match GitHub's). Nothing installed."
            }
            $p = Start-Process $ahkSetup -ArgumentList '/silent' -Wait -PassThru
            Remove-Item $ahkSetup -Force -ErrorAction SilentlyContinue
            if ($p.ExitCode -ne 0) { Fail "AutoHotkey installer exited with code $($p.ExitCode)." }
        }
        if (-not (Find-AutoHotkeyV2) -and -not $DryRun) { Fail 'AutoHotkey installed but AutoHotkey64.exe was not found.' }
    }
}

function Show-ExtrasSummary {
    Say '  Hotkeys: Ctrl+Alt+PgUp = all windows to main screen, Ctrl+Alt+PgDn = to Apollo screen, Ctrl+Alt+Left/Right = next screen.'
    Say '           The mouse moves to that screen too.'
    Say '  Commands (in a new terminal): move-to main | apollo | next | prev | <number>, move-main, move-apollo'
    Say '  The hotkeys start every time you log in (Task Scheduler > ApolloTools).'
    Say '  AutoHotkey v2 is installed: double-click any .ahk script to run it.'
}

if ($ExtrasOnly) {
    # Update only the extras (for people who already moved to Apollo). Sunshine and Apollo aren't touched.
    Say 'Sunshine to Apollo: update the streaming extras' 'Green'
    if ($DryRun) { Say 'DRY RUN: nothing will be changed.' 'Yellow' }
    if (-not $DryRun -and -not (Ask-YesNo ("Update the streaming extras only?`n`n" +
        "- copy the latest move-to scripts into $extrasDir`n" +
        "- restart the move-to hotkeys so the new version runs now`n" +
        "- install AutoHotkey v2 if it's missing`n`nSunshine and Apollo aren't touched. Continue?"))) {
        Fail 'Cancelled. Nothing was changed.'
    }
    Install-Extras
    Write-Host ''
    Say 'Done.' 'Green'
    Show-ExtrasSummary
    exit 0
}

Say 'Sunshine to Apollo migration' 'Green'
if ($DryRun) { Say 'DRY RUN: nothing will be changed.' 'Yellow' }

# ---- 1. Where is Sunshine? ----
Step 'Step 1: Sunshine folder'
if (-not $SunshineDir) {
    $guess = Get-InstallDir 'Sunshine'
    if (-not $guess -or -not (Find-SunshineConfig $guess)) {
        $guess = @("$env:ProgramFiles\Sunshine", 'C:\Program Files\Sunshine') | Where-Object { Find-SunshineConfig $_ } | Select-Object -First 1
    }
    $SunshineDir = Pick-Folder 'Select the folder where Sunshine is installed (the one with sunshine.exe or its config folder).' $guess $false
    if (-not $SunshineDir) { Fail 'No Sunshine folder chosen. Nothing was changed.' }
}
$srcConfig = Find-SunshineConfig $SunshineDir
if (-not $srcConfig) { Fail "No Sunshine settings found in '$SunshineDir' (looked for apps.json / sunshine_state.json in it and in its config folder)." }
# The Sunshine root is the folder above "config" (used to fix paths inside the files).
$srcRoot = if ((Split-Path $srcConfig -Leaf) -eq 'config') { Split-Path $srcConfig } else { $srcConfig }
Say "  Sunshine settings: $srcConfig"

# ---- 2. Where should Apollo go? ----
Step 'Step 2: Apollo folder'
if (-not $ApolloDir) {
    $guess = Get-InstallDir 'Apollo'
    if (-not $guess) { $guess = "$env:ProgramFiles\Apollo" }
    $ApolloDir = Pick-Folder "Select where Apollo should be installed (suggested: $guess). You can make a new folder." $guess $true
    if (-not $ApolloDir) { Fail 'No Apollo folder chosen. Nothing was changed.' }
    # If they picked a parent like "C:\Program Files", install into an Apollo subfolder.
    if ((Split-Path $ApolloDir -Leaf) -ne 'Apollo' -and -not (Test-Path (Join-Path $ApolloDir 'sunshine.exe'))) {
        $ApolloDir = Join-Path $ApolloDir 'Apollo'
    }
}
$ApolloDir = $ApolloDir.TrimEnd('\')
if ($ApolloDir -eq $srcRoot) { Fail 'Apollo must go in a different folder from Sunshine.' }
$dstConfig = Join-Path $ApolloDir 'config'
Say "  Apollo folder: $ApolloDir"

$alreadyInstalled = Test-Path (Join-Path $ApolloDir 'sunshine.exe')   # Apollo's exe keeps the name sunshine.exe
if ($alreadyInstalled -and -not $SkipInstall) {
    if (-not (Ask-YesNo "Apollo is already installed in $ApolloDir.`n`nYes = download the latest Apollo and install it over the top.`nNo = keep it, just copy the Sunshine settings in.")) {
        $SkipInstall = $true
    }
}
if ($SkipInstall -and -not $alreadyInstalled -and -not $DryRun) { Fail "Apollo isn't installed in $ApolloDir, so it can't skip the install." }

if (-not $Extras -and -not $SkipExtras) {
    $Extras = Ask-YesNo ("Also install the streaming extras?`n`n" +
        "- move-to hotkeys: Ctrl+Alt+PgUp moves all windows to your main screen, Ctrl+Alt+PgDn to Apollo's " +
        "virtual screen, Ctrl+Alt+Left/Right to the next screen (plus 'move-to' terminal commands)`n" +
        "- AutoHotkey v2 (if it isn't installed yet)`n`n" +
        "The hotkeys start automatically every time you log in. Installed into $extrasDir.")
}
if ($SkipExtras) { $Extras = $false }

if (-not $DryRun -and -not (Ask-YesNo "Ready to:`n- back up Sunshine's settings to Documents`n- stop and disable Sunshine (it stays installed)`n$(if (-not $SkipInstall) { "- download and install Apollo into $ApolloDir`n" })- copy your apps, settings and paired devices into Apollo`n$(if ($Extras) { "- install the move-to hotkeys and AutoHotkey v2`n" })`nContinue?")) {
    Fail 'Cancelled. Nothing was changed.'
}

# ---- 3. Backup ----
Step 'Step 3: Backup'
$stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$backup = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "SunshineToApollo-Backup-$stamp"
Do-It "Copying Sunshine settings to $backup\Sunshine" {
    New-Item -ItemType Directory -Force "$backup\Sunshine" | Out-Null
    Copy-Item "$srcConfig\*" "$backup\Sunshine" -Recurse -Force
}
if (Test-Path $dstConfig) {
    Do-It "Copying existing Apollo settings to $backup\Apollo" {
        New-Item -ItemType Directory -Force "$backup\Apollo" | Out-Null
        Copy-Item "$dstConfig\*" "$backup\Apollo" -Recurse -Force
    }
}

# ---- 4. Stop Sunshine ----
Step 'Step 4: Stop Sunshine'
if (-not (Set-ServiceSafe 'SunshineService' 'Disabled' $true $false)) { Say '  No SunshineService found.' }
Get-Process sunshine -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -and $_.Path.StartsWith($srcRoot, [StringComparison]::OrdinalIgnoreCase) } |
    ForEach-Object { $p = $_; Do-It "Closing Sunshine process $($p.Id)" { Stop-Process -Id $p.Id -Force } }

# ---- 5. Download and install Apollo ----
if (-not $SkipInstall) {
    Step 'Step 5: Download and install Apollo'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $release = Invoke-RestMethod 'https://api.github.com/repos/ClassicOldSong/Apollo/releases/latest' -Headers @{ 'User-Agent' = 'sunshine-to-apollo' }
    $asset = $release.assets | Where-Object { $_.name -match '^Apollo.*\.exe$' } | Select-Object -First 1
    if (-not $asset) { Fail "Couldn't find a Windows installer in Apollo release $($release.tag_name)." }
    Say "  Latest Apollo: $($release.tag_name) ($([math]::Round($asset.size / 1MB, 1)) MB)"
    $installer = Join-Path $env:TEMP $asset.name
    Do-It "Downloading $($asset.name)" {
        $ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads very slow in PS 5.1
        Invoke-WebRequest $asset.browser_download_url -OutFile $installer -UseBasicParsing
        if ($asset.digest -match '^sha256:(.+)$') {
            $want = $Matches[1]
            $got = (Get-FileHash $installer -Algorithm SHA256).Hash
            if ($got -ne $want) { Remove-Item $installer -Force; Fail "Download check failed (SHA-256 doesn't match GitHub's). Nothing installed." }
            Say '  SHA-256 matches GitHub.' 'Green'
        } else { Say '  (GitHub gave no SHA-256 for this file, so it was not checked.)' 'Yellow' }
    }
    Do-It "Installing Apollo into $ApolloDir (this takes a minute)" {
        # NSIS installer: /S = silent, /D = install folder (must be last, no quotes).
        $p = Start-Process $installer -ArgumentList '/S', "/D=$ApolloDir" -Wait -PassThru
        if ($p.ExitCode -ne 0) { Fail "Apollo installer exited with code $($p.ExitCode)." }
        if (-not (Test-Path (Join-Path $ApolloDir 'sunshine.exe'))) { Fail "Installer finished but Apollo isn't in $ApolloDir." }
        Remove-Item $installer -Force -ErrorAction SilentlyContinue
    }
} else { Step 'Step 5: Install skipped (using the Apollo already in that folder)' }

# ---- 6. Copy settings ----
Step 'Step 6: Copy your settings into Apollo'
[void](Set-ServiceSafe 'ApolloService' $null $true $false)

function Fix-Paths($text) {
    # Point anything that referenced the Sunshine folder at the Apollo folder, in every slash style.
    foreach ($pair in @(
        @($srcRoot, $ApolloDir),
        @($srcRoot.Replace('\', '\\'), $ApolloDir.Replace('\', '\\')),
        @($srcRoot.Replace('\', '/'), $ApolloDir.Replace('\', '/'))
    )) { $text = $text.Replace($pair[0], $pair[1]) }   # case-sensitive is fine: paths come from the same install
    return $text
}

Do-It "Making $dstConfig" { New-Item -ItemType Directory -Force $dstConfig | Out-Null }
foreach ($f in 'sunshine.conf', 'apps.json', 'sunshine_state.json') {
    $src = Join-Path $srcConfig $f
    if (-not (Test-Path $src)) { Say "  (no $f in Sunshine, skipped)"; continue }
    Do-It "Copying $f" {
        $text = [IO.File]::ReadAllText($src)
        [IO.File]::WriteAllText((Join-Path $dstConfig $f), (Fix-Paths $text), (New-Object Text.UTF8Encoding $false))
    }
}
foreach ($d in 'credentials', 'covers') {
    $src = Join-Path $srcConfig $d
    if (-not (Test-Path $src)) { Say "  (no $d folder in Sunshine, skipped)"; continue }
    Do-It "Copying $d folder" {
        New-Item -ItemType Directory -Force (Join-Path $dstConfig $d) | Out-Null
        Copy-Item "$src\*" (Join-Path $dstConfig $d) -Recurse -Force
    }
}
# Covers: Sunshine 0.x stored them in the root and apps.json may say ./covers/ instead of ./config/covers/.
if (Test-Path (Join-Path $srcRoot 'covers')) {
    if ($srcRoot -ne $srcConfig) {
        Do-It 'Copying root covers folder' { Copy-Item (Join-Path $srcRoot 'covers') $dstConfig -Recurse -Force }
    }
}
# Keep the pairing keys readable only by admins (same as Apollo's own installer does).
if (Test-Path (Join-Path $dstConfig 'credentials')) {
    Do-It 'Locking down the credentials folder' {
        $c = Join-Path $dstConfig 'credentials'
        & icacls $c /inheritance:r | Out-Null
        & icacls $c /grant:r '*S-1-5-32-544:(OI)(CI)(F)' '*S-1-5-32-545:(R)' | Out-Null
    }
}

# Warn about settings that point somewhere outside the Sunshine folder (those weren't moved).
$conf = Join-Path $srcConfig 'sunshine.conf'
if (Test-Path $conf) {
    $odd = Select-String -Path $conf -Pattern '^\s*(file_apps|file_state|credentials_file|pkey|cert|log_path)\s*=' |
        Where-Object { $_.Line -notmatch [regex]::Escape($srcRoot) }
    foreach ($o in $odd) { Say "  NOTE: sunshine.conf has '$($o.Line.Trim())'. That file lives outside Sunshine's folder; check Apollo can reach it." 'Yellow' }
}

# ---- 7. Start Apollo ----
Step 'Step 7: Start Apollo'
if (-not (Set-ServiceSafe 'ApolloService' 'Automatic' $false $true)) {
    if (-not $DryRun) { Say '  ApolloService not found. Start Apollo from the Start menu.' 'Yellow' }
}

# ---- 8. Extras ----
if ($Extras) { Install-Extras }

Write-Host ''
Say 'Done.' 'Green'
Say "  Backup:   $backup"
Say "  Apollo:   $ApolloDir"
Say '  Web page: https://localhost:47990 (log in with your old Sunshine username and password)'
Say '  Sunshine is still installed but disabled. Uninstall it from Settings > Apps once Apollo works.'
Say '  Your Moonlight devices should connect without pairing again.'
Say '  Apollo starts with Windows (ApolloService, Automatic).'
if ($Extras) { Show-ExtrasSummary }
if (-not $DryRun) { Start-Process 'https://localhost:47990' }
