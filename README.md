# Sunshine to Apollo

Switch a Windows game-streaming PC from [Sunshine](https://github.com/LizardByte/Sunshine) to
[Apollo](https://github.com/ClassicOldSong/Apollo) without setting everything up again.

The script downloads and installs the latest Apollo, then copies your Sunshine setup into it:

- your **apps** (Desktop, Steam Big Picture, your own games and commands, cover images)
- your **settings** (`sunshine.conf`)
- your **paired Moonlight devices** and **pairing keys**, so your phone, tablet, Steam Deck and so on connect
  without pairing again
- your **web UI username and password**

Works on Windows 10 and Windows 11.

## How to use it

1. Download this repo (green **Code** button → **Download ZIP**) and unzip it anywhere.
2. Double-click **`Sunshine-to-Apollo.cmd`**.
3. Click **Yes** when Windows asks for administrator rights.
4. **First folder picker:** choose the folder where Sunshine is installed. It's usually
   `C:\Program Files\Sunshine`, and the picker starts there if it finds it.
5. **Second folder picker:** choose where Apollo should go. If you pick a folder like `C:\Program Files` or
   `D:\Apps`, Apollo goes into an `Apollo` folder inside it.
6. Read the summary and click **Yes**.
7. Wait about a minute. When it's done, the Apollo web page opens at <https://localhost:47990>.
   Your browser warns about the certificate; that's normal for Sunshine and Apollo. Log in with your
   old Sunshine username and password.
8. Open Moonlight on a device you paired before and connect. It should work without pairing again.

## What it does, step by step

| Step | What happens |
|---|---|
| 1 | Asks for admin rights (needed to install software and manage services). |
| 2 | Asks where Sunshine is and where Apollo should go. |
| 3 | Backs up Sunshine's settings (and Apollo's, if Apollo is already there) to `Documents\SunshineToApollo-Backup-<date>`. |
| 4 | Stops Sunshine and sets its service to **Disabled**. Sunshine is **not** uninstalled. |
| 5 | Downloads the latest Apollo installer from its GitHub releases, checks its SHA-256 against the one GitHub lists, and installs it silently. |
| 6 | Copies `sunshine.conf`, `apps.json`, `sunshine_state.json`, `credentials\` and `covers\` into Apollo's `config` folder, changing any paths that pointed at the Sunshine folder so they point at Apollo instead. |
| 7 | Sets the Apollo service to start automatically, starts it, and opens the web page. |

If Apollo is already installed in the folder you pick, it asks whether to install the latest version over
it or just copy your settings in.

## Options

Run it from PowerShell for these:

```powershell
# See what it would do without changing anything
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -DryRun

# Skip the folder pickers
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -SunshineDir "C:\Program Files\Sunshine" -ApolloDir "C:\Program Files\Apollo"

# Don't download Apollo; copy settings into an Apollo you already installed
powershell -ExecutionPolicy Bypass -File .\Sunshine-to-Apollo.ps1 -SkipInstall
```

| Option | Meaning |
|---|---|
| `-SunshineDir <folder>` | Sunshine's folder; skips the first picker. |
| `-ApolloDir <folder>` | Apollo's folder; skips the second picker. |
| `-SkipInstall` | Don't download or install Apollo, only migrate settings. |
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
- **Windows SmartScreen blocks the .cmd**: click **More info → Run anyway**, or right-click the file →
  **Properties** → tick **Unblock**.

## Notes

- Apollo is a fork of Sunshine, so it reads Sunshine's files directly. It adds its own fields (such as an ID per
  app) the first time it starts.
- The script only changes the Sunshine and Apollo services, the Apollo install folder and the backup folder.
- This project isn't affiliated with Sunshine or Apollo.
