# Sunshine to Apollo

Switch a Windows game-streaming PC from [Sunshine](https://github.com/LizardByte/Sunshine) to
[Apollo](https://github.com/ClassicOldSong/Apollo) without setting everything up again.

The script downloads and installs the latest Apollo, then copies your Sunshine setup into it:

- your **apps** (Desktop, Steam Big Picture, your own games and commands, cover images)
- your **settings** (`sunshine.conf`)
- your **paired Moonlight devices** and **pairing keys**, so your phone, tablet, Steam Deck and so on connect
  without pairing again
- your **web UI username and password**

It can also set up two optional **streaming extras** (it asks first):

- **Window-mover hotkeys**: move every open window to the screen you're streaming, or back.
- **AutoHotkey v2**, installed if you don't have it yet.

Apollo and the hotkeys start on their own after every reboot. Works on Windows 10 and Windows 11.

## How to use it

1. Download this repo (green **Code** button → **Download ZIP**) and unzip it anywhere.
2. Double-click **`Sunshine-to-Apollo.cmd`**.
3. Click **Yes** when Windows asks for administrator rights.
4. **First folder picker:** choose the folder where Sunshine is installed. It's usually
   `C:\Program Files\Sunshine`, and the picker starts there if it finds it.
5. **Second folder picker:** choose where Apollo should go. If you pick a folder like `C:\Program Files` or
   `D:\Apps`, Apollo goes into an `Apollo` folder inside it.
6. **Extras:** click **Yes** to also install the window-mover hotkeys and AutoHotkey v2
   (see [Streaming extras](#streaming-extras)), or **No** to skip them.
7. Read the summary and click **Yes**.
8. Wait about a minute. When it's done, the Apollo web page opens at <https://localhost:47990>.
   Your browser warns about the certificate; that's normal for Sunshine and Apollo. Log in with your
   old Sunshine username and password.
9. Open Moonlight on a device you paired before and connect. It should work without pairing again.

## What it does, step by step

| Step | What happens |
|---|---|
| 1 | Asks for admin rights (needed to install software and manage services). |
| 2 | Asks where Sunshine is and where Apollo should go. |
| 3 | Backs up Sunshine's settings (and Apollo's, if Apollo is already there) to `Documents\SunshineToApollo-Backup-<date>`. |
| 4 | Stops Sunshine and sets its service to **Disabled**. Sunshine is **not** uninstalled. |
| 5 | Downloads the latest Apollo installer from its GitHub releases, checks its SHA-256 against the one GitHub lists, and installs it silently. |
| 6 | Copies `sunshine.conf`, `apps.json`, `sunshine_state.json`, `credentials\` and `covers\` into Apollo's `config` folder, changing any paths that pointed at the Sunshine folder so they point at Apollo instead. |
| 7 | Sets the Apollo service to start automatically with Windows, starts it, and opens the web page. |
| 8 | *(If you said yes to the extras)* Installs the window-mover hotkeys (set to start at every logon) and AutoHotkey v2. |

If Apollo is already installed in the folder you pick, it asks whether to install the latest version over
it or just copy your settings in.

## Streaming extras

### Window-mover hotkeys

When you stream, Apollo creates a virtual screen sized for your device. Your open windows stay on your
normal monitor, so you can't see them from the device. These hotkeys move every open window at once and
keep each window's size and its maximized/minimized state. The mouse moves to the middle of that screen too:

| Hotkey | Moves all windows to |
|---|---|
| **Ctrl+Alt+PgDn** | Apollo's virtual screen (only while streaming) |
| **Ctrl+Alt+PgUp** | your main screen |
| **Ctrl+Alt+Right** / **Ctrl+Alt+Left** | the next / previous screen (wraps around) |

From a Mac in Moonlight, press **Control + Option + fn + Up/Down arrow** for PgUp/PgDn.

The same moves work as commands in any new terminal:

```powershell
move-to apollo      # or: move-apollo
move-to main        # or: move-main
move-to next        # or prev, or a screen number like: move-to 2
move-to apollo -List   # only show what would move
```

### AutoHotkey v2

The script installs [AutoHotkey v2](https://www.autohotkey.com/) from its official GitHub releases if it
isn't already installed, and checks the download's SHA-256. It doesn't add any AutoHotkey scripts;
double-click any `.ahk` file of your own to run it.

### Where the hotkeys live and how they start

- Files: `%LOCALAPPDATA%\ApolloTools` (this folder is added to your PATH so `move-to` works).
- They start at every logon through **Task Scheduler** (folder **ApolloTools**, task **Move-Windows Hotkeys**).
  They run with admin rights, so there's no UAC prompt after a reboot, and they can also move admin apps.
- To turn them off: open **Task Scheduler** → **ApolloTools**, right-click the task → **Disable**.
- If you run the script while signed in as a standard user and type an admin's password at the UAC prompt,
  the extras get set up for that admin account instead. Run it from an admin account.

### Updating the extras (already moved to Apollo)

Download the latest version of this project and double-click **`Update-Extras.cmd`**. It copies the new
move-to scripts in, restarts the hotkeys so the new version works right away, and installs AutoHotkey v2 if
it's missing. Sunshine and Apollo aren't touched.

Don't run `Sunshine-to-Apollo.cmd` again just to update the extras: it redoes the whole move and copies
Sunshine's old settings over Apollo's, which undoes any apps, settings or paired devices you changed in Apollo since.

## Options

Run it from PowerShell for these:

```powershell
# See what it would do without changing anything
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -DryRun

# Skip the folder pickers
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -SunshineDir "C:\Program Files\Sunshine" -ApolloDir "C:\Program Files\Apollo"

# Don't download Apollo; copy settings into an Apollo you already installed
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -SkipInstall

# Install the extras without asking (or -SkipExtras to never ask)
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -Extras

# Only install or update the extras (same as double-clicking Update-Extras.cmd)
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -ExtrasOnly
```

| Option | Meaning |
|---|---|
| `-SunshineDir <folder>` | Sunshine's folder; skips the first picker. |
| `-ApolloDir <folder>` | Apollo's folder; skips the second picker. |
| `-SkipInstall` | Don't download or install Apollo, only migrate settings. |
| `-Extras` | Install the streaming extras without asking. |
| `-SkipExtras` | Don't install the extras and don't ask. |
| `-ExtrasOnly` | Only install or update the extras and restart the hotkeys. Sunshine and Apollo aren't touched. |
| `-DryRun` | Show every step without changing anything. |

## Going back to Sunshine

1. Open **Services** (Win+R → `services.msc`).
2. Stop **Apollo Service** and set it to **Disabled**.
3. Set **SunshineService** to **Automatic** and start it.

Sunshine's own settings were never changed. A copy is also in your `Documents\SunshineToApollo-Backup-<date>` folder.

## Once Apollo works

Uninstall Sunshine from **Settings → Apps** whenever you like. Apollo keeps its own copy of everything.

## Troubleshooting

- **"No Sunshine settings found"**: you picked the wrong folder. Pick the one that has `sunshine.exe` in it,
  or its `config` folder.
- **A device asks to pair again**: pair it once from Apollo's web page (PIN tab). That can happen if
  Sunshine's pairing files were stored outside its install folder.
- **A yellow NOTE about `sunshine.conf`**: your Sunshine config points at a file outside the Sunshine folder.
  The script left that path as it was, so make sure the file still exists.
- **Apollo's web page won't load**: open `services.msc` and check that **Apollo Service** is running.
- **A hotkey does nothing**: another program may already use that key combination. Check
  `%LOCALAPPDATA%\ApolloTools\hotkeys.log`. Ctrl+Alt+PgDn only works while a stream is running, because
  Apollo's virtual screen only exists then.
- **`move-to` isn't found**: open a *new* terminal (PATH changes only reach terminals opened afterwards).
- **Windows SmartScreen blocks the .cmd**: click **More info → Run anyway**, or right-click the file →
  **Properties** → tick **Unblock**.

## Notes

- Apollo is a fork of Sunshine, so it reads Sunshine's files directly. It adds its own fields (such as an ID per
  app) the first time it starts.
- Without the extras, the script only changes the Sunshine and Apollo services, the Apollo install folder and
  the backup folder. With them, it also adds `%LOCALAPPDATA%\ApolloTools`, a PATH entry, one scheduled task
  and AutoHotkey.
- This project isn't affiliated with Sunshine or Apollo.
