<div align="center">

<img src="Resources/Icon/AppIcon.svg" width="112" height="112" alt="ClaudeHop app icon: two overlapping Claude marks, one per account">

# ClaudeHop

**A Claude Desktop account switcher: switch between multiple Claude accounts in one click on macOS, Windows and Linux, while sharing Claude Code sessions, sidebar sections and settings across them.**

[**Download for macOS, Windows or Linux**](https://github.com/AINNATE/ClaudeHop/releases/latest) · [Install](#installation) · [Usage](#usage) · [Command line](#command-line) · [Changelog](CHANGELOG.md)

[![CI](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml/badge.svg)](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml)
![Platforms](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-blue)
![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange)
[![License](https://img.shields.io/badge/license-Apache%202.0-green)](LICENSE)

English · [Tiếng Việt](README.vi.md)

**Sponsored by**

<a href="https://snapgen.ai/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/snapgen.png" width="240" alt="Snapgen.ai: free unlimited AI video generator"></a>
<a href="https://vidogrid.ai/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/vidogrid.png" width="240" alt="VidoGrid.ai: AI video, image and voice studio"></a>
<a href="https://ainnate.com/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/ainnate.png" width="240" alt="AINNATE: from idea to product"></a>

<img src="docs/demo-switch-en.gif" width="720" alt="ClaudeHop demo: clicking Personal in the menu bar switches Claude Desktop from the Work account, and the same sessions are still there">

</div>

> [!NOTE]
> ClaudeHop is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic. "Claude" is a trademark of Anthropic.

## Why ClaudeHop?

Claude Desktop is signed in to one account at a time. If you use a personal and a work account, or several team accounts, switching means signing out and in again, and each account keeps its own sessions, sidebar and preferences.

ClaudeHop is a free, open-source menu bar and system tray app that keeps a saved sign-in for every account and swaps them for you, so you can use multiple Claude accounts on one computer without signing out. It can also keep your accounts in sync: the same Claude Code and Cowork sessions, the same sidebar sections and the same Claude preferences, everywhere.

## Features

- **One-click switching.** ClaudeHop quits Claude Desktop, loads the target account's sign-in and relaunches Claude. No signing out, no browser round-trips.
- **Sync from a master account.** Secondary accounts can share Claude Code / Cowork sessions, sidebar sections and Claude preferences (permission modes, auto mode, preferred editor…) with a master. You choose what each account syncs.
- **Safe by design.** Anything a sync replaces is backed up first. Deleted sessions stay deleted, and sign-in tokens never leave the machine.
- **Native on every platform.**
  - macOS: a menu bar app.
  - Linux and Windows: a system tray app.
  - Everywhere: a full `claudehop` command-line tool (included in the Linux and Windows packages; built from source on macOS).
- **English and Vietnamese UI.** The UI follows your system language by default.
- **Signed self-updates** on macOS, Linux and Windows, from releases built by GitHub Actions.

## Requirements

| Platform | Requirements |
|---|---|
| macOS | macOS 13 or later (Apple silicon or Intel). To build from source: Xcode Command Line Tools with Swift 5.10 or later. |
| Linux | Claude Desktop for Linux: Anthropic's official build (beta, Ubuntu 22.04+ or Debian 12+) or a community build such as [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian). The release package needs x86_64, glibc 2.38 or later (Ubuntu 24.04, Debian 13, Fedora 39 or newer) and libcurl 4; on older distributions, build from source with [Swift 5.10+](https://www.swift.org/install/linux/). For the tray: Python 3 with GTK 3 and AppIndicator bindings, and a panel that shows StatusNotifier icons (on GNOME, the AppIndicator extension). |
| Windows | Windows 10 or 11 (x64) with Claude Desktop for Windows. To build from source: [Swift for Windows](https://www.swift.org/install/windows/) and Visual Studio 2022 Build Tools (CI uses Swift 6.4.3). |

Anthropic ships Claude Desktop for Linux as a beta `.deb` for Ubuntu and Debian; install it with `sudo apt install claude-desktop` from Anthropic's APT repository, as described in [Claude Desktop on Linux](https://code.claude.com/docs/en/desktop-linux). ClaudeHop also works with community builds for other distributions. Any build works if it stores its data in `~/.config/Claude` (or `$XDG_CONFIG_HOME/Claude`).

## Installation

### Download

Get the package for your platform from the [latest release](https://github.com/AINNATE/ClaudeHop/releases/latest):

| Platform | Download |
|---|---|
| macOS (Apple silicon and Intel) | `ClaudeHop-<version>-macos.dmg` (signed and notarized), or `ClaudeHop-<version>-macos.zip` |
| Windows (x64) | `ClaudeHop-<version>-windows-x64-setup.exe` (installer), or `ClaudeHop-<version>-windows-x64.zip` |
| Linux (x86_64) | `ClaudeHop-<version>-linux-x86_64.tar.gz` |

Then follow the steps for your platform below. Installed packages keep themselves up to date (see [Updates](#updates)).

### macOS

Open `ClaudeHop-<version>-macos.dmg` and drag `ClaudeHop.app` to the **Applications** folder. The app in the DMG is signed with a Developer ID and notarized by Apple, so it opens like any other app.

The `.zip` package holds an ad-hoc signed copy of the same app (it is what installed copies use to update themselves). If you install from the zip, unzip it and move `ClaudeHop.app` to `/Applications`. macOS blocks this copy the first time you open it. On macOS 15 (Sequoia) and later:

1. Open `ClaudeHop.app`. macOS says it could not verify the app; click **Done**.
2. Open **System Settings ▸ Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to the message about ClaudeHop. Confirm with your password or Touch ID.
3. Open `ClaudeHop.app` again and click **Open Anyway**.

macOS remembers this choice, and updates installed by ClaudeHop open without asking. On macOS 13 and 14 you can instead Control-click the app, choose **Open**, then **Open** again. The **Open Anyway** button only appears for about an hour after macOS blocks the app: if it's gone, open the app again first.

Or build from source:

```bash
git clone https://github.com/AINNATE/ClaudeHop.git
cd ClaudeHop
./scripts/build-app.sh --install
```

This builds the app, installs it to `/Applications/ClaudeHop.app` and launches it. A copy you build yourself is not quarantined, so macOS opens it without the zip steps above.

### Linux

Download `ClaudeHop-<version>-linux-x86_64.tar.gz` from [Releases](https://github.com/AINNATE/ClaudeHop/releases), then:

```bash
tar -xzf ClaudeHop-*-linux-x86_64.tar.gz
./ClaudeHop-*-linux-x86_64/install.sh --autostart
```

Or build from source (needs [Swift](https://www.swift.org/install/linux/)):

```bash
git clone https://github.com/AINNATE/ClaudeHop.git
cd ClaudeHop
./scripts/install-linux.sh --autostart
```

Both install to `~/.local` (`claudehop` and `claudehop-tray` in `~/.local/bin`) and need no `sudo`. `--autostart` starts the tray when you log in. The tray icon also needs these packages (Debian, Ubuntu, Kali):

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1
```

ClaudeHop starts Claude Desktop with the first of these it finds: `claude-desktop`, `Claude`, `claude-desktop.AppImage` or `Claude.AppImage` on your `PATH`, in `~/.local/bin` or in `~/Applications`, or the `Exec=` line of a Claude `.desktop` file. If yours is elsewhere, set `CLAUDEHOP_CLAUDE_COMMAND` (for example `~/Apps/Claude.AppImage`) in your session environment.

To uninstall, run `install.sh --uninstall` from the extracted package, or `./scripts/install-linux.sh --uninstall` from a source checkout. Your saved accounts are kept in `~/.config/ClaudeHop`.

### Windows

The easiest way is the installer: download `ClaudeHop-<version>-windows-x64-setup.exe` from [Releases](https://github.com/AINNATE/ClaudeHop/releases), run it and follow the steps. It installs ClaudeHop for your Windows user only (no administrator rights needed), can start it when you sign in, and starts it in the system tray. ClaudeHop is not code-signed, so Microsoft Defender SmartScreen may show "Windows protected your PC": click **More info**, then **Run anyway**.

To install from the zip instead, download `ClaudeHop-<version>-windows-x64.zip` from [Releases](https://github.com/AINNATE/ClaudeHop/releases). ClaudeHop is not code-signed, so unblock the zip before you extract it, or Microsoft Defender SmartScreen stops the app with "Windows protected your PC": right-click the zip, choose **Properties**, tick **Unblock** and click **OK**. In PowerShell you can run `Unblock-File .\ClaudeHop-<version>-windows-x64.zip` instead.

Extract the zip and run this in PowerShell from the extracted folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -LaunchAtLogin
```

This installs to `%LOCALAPPDATA%\Programs\ClaudeHop`, adds a Start Menu shortcut and starts the tray. Admin rights are not needed. `-LaunchAtLogin` starts the tray when you sign in to Windows, and `-AddToPath` puts `claudehop` on your `PATH`.

If SmartScreen still shows "Windows protected your PC", click **More info**, then **Run anyway**. If Smart App Control is turned on, Windows may block unsigned apps such as ClaudeHop without that option.

To uninstall, run:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\ClaudeHop\uninstall.ps1"
```

Your saved accounts are kept unless you add `-RemoveData`.

To build from source, run `powershell -ExecutionPolicy Bypass -File scripts\windows\build.ps1`. It writes the zip to `build\windows\`.

## Usage

### Quick start

1. Open Claude Desktop and sign in to your first account.
2. In the ClaudeHop menu, choose **Save Current Account…** and give it a name, e.g. "Personal".
3. Choose **Add Account…**. Claude restarts on the sign-in screen. Sign in to your second account, then save it the same way.
4. From now on, click an account's name to switch to it.

The first account you save becomes the **master**.

### Managing accounts and sync

On macOS and Windows, open **Manage Accounts…** (⌘, on macOS). Each account has a row with a master selector and three sync options. On Linux, the tray menu has the same choices under **Master Account** and **What Each Account Syncs**.

| Option | What it does |
|---|---|
| **Sessions** | Shares Claude Code and Cowork sessions with the master. |
| **Sections** | Receives sidebar sections from the master. Section edits made on this account are merged back into the master. |
| **Settings** | Receives Claude preferences from the master. Changes you make on this account are kept unless the master changes the same setting. |

For example, one account can sync everything while another shares sessions but keeps its own sidebar. Changes take effect on the next switch. The same window lets you rename, delete and reorder accounts (drag the rows on macOS, use the ↑ and ↓ buttons on Windows), and **Stop Session Sync…** separates the accounts again. On Linux, use `claudehop rename` and `claudehop delete` for that.

### Command line

```bash
claudehop list                       # list saved accounts
claudehop switch Work                # switch by name, list number or UUID prefix
claudehop save Personal              # save the signed-in account
claudehop master Personal            # choose the master
claudehop sync-options Work --sidebar off
claudehop status                     # signed-in account, master and data folders
claudehop update                     # install a new release (asks first); --check only checks
claudehop help                       # all commands and flags
```

Add `--json` for machine-readable output (`list`, `status`, `sync-options`, `update`).

The Linux and Windows packages include `claudehop`. The macOS package contains only the menu bar app; to use the command line on macOS, build it from a source checkout and put it on your `PATH`:

```bash
swift build -c release --product claudehop-cli
cp .build/release/claudehop-cli /usr/local/bin/   # or any folder on your PATH
```

On macOS the command is named `claudehop-cli` so it doesn't clash with the app on case-insensitive volumes.

### Language

On macOS and Windows, choose **Settings ▸ Language**:

- **System Default** (default) uses your system language if it is supported, otherwise English. On Windows it follows your Windows display language.
- **English** or **Tiếng Việt** fixes the UI to that language.

On Windows the tray and the `claudehop` command share this choice (stored in `%LOCALAPPDATA%\ClaudeHop.plist`). On Linux the tray and the command always follow `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` and `LANG`.

### Updates

Releases are built by GitHub Actions from a version tag, not on anyone's computer. Each release has one package per platform, each with an Ed25519 signature (`<package>.sig`):

| Platform | Package |
|---|---|
| macOS (Apple silicon and Intel) | `ClaudeHop-<version>-macos.zip` |
| Linux (x86_64) | `ClaudeHop-<version>-linux-x86_64.tar.gz` |
| Windows (x64) | `ClaudeHop-<version>-windows-x64.zip` |

The menu bar app (macOS) and the tray (Linux, Windows) check [GitHub Releases](https://github.com/AINNATE/ClaudeHop/releases) once a day. On macOS and Windows you can turn this off under **Settings ▸ Check for Updates Automatically**; the Linux tray has no such switch yet. You can also choose **Check for Updates…**, or run `claudehop update --check`. When a new version is available, ClaudeHop tells you and installs it only after you confirm. `claudehop update` also asks first; add `--yes` to skip the question.

An update is installed only if all these checks pass:

- its signature matches the public key built into your copy of ClaudeHop;
- it is the version that was offered, and newer than the one you run;
- on macOS, its bundle identifier is ClaudeHop's and `codesign --verify` shows the bundle is intact.

The update replaces the whole install: `ClaudeHop.app` on macOS, `~/.local/lib/claudehop` on Linux, `%LOCALAPPDATA%\Programs\ClaudeHop` on Windows. On Windows the tray quits, a small PowerShell script swaps the folder once the files are free, and the tray reopens. Copies run from a source build (`.build/`) don't update themselves.

ClaudeHop downloads releases without signing in to GitHub, so the repository must be public for updates to work.

## How it works

Claude Desktop keeps everything in one data folder, and only a small part of it is sign-in state:

| Swapped per account | Shared by all accounts |
|---|---|
| `Cookies`, `Local Storage`, `Session Storage`, `IndexedDB`, `WebStorage` | Sessions (`claude-code-sessions/`, `local-agent-mode-sessions/`) |
| OAuth tokens and `lastKnownAccountUuid` in `config.json` | MCP servers (`claude_desktop_config.json`), extensions, other settings |

When you switch, ClaudeHop does the following, in order:

1. Quits Claude.
2. Saves the current sign-in, including any freshly refreshed token.
3. Restores the target account's sign-in.
4. Syncs with the master according to that account's options.
5. Relaunches Claude.

On Windows, closing Claude Desktop's window only hides it in the tray, so ClaudeHop asks it to close the way Windows does when you sign out. If Claude refuses, ClaudeHop asks before force-quitting it.

How each kind of data is synced:

- **Sessions** are copied both ways between the master and each account. When the same file differs, the most recently modified copy wins.
- **Sections** and **settings** live in Local Storage. ClaudeHop merges them three ways against the copy it applied last time. Identity keys, caches, analytics and credentials are never copied.

Saved tokens stay encrypted with the operating system's key store (Keychain, libsecret or DPAPI), so saved sign-ins only work on the machine that created them.

| | Claude data | ClaudeHop data |
|---|---|---|
| macOS | `~/Library/Application Support/Claude` | `~/Library/Application Support/ClaudeHop` |
| Linux | `~/.config/Claude` | `~/.config/ClaudeHop` |
| Windows | `%APPDATA%\Claude` | `%APPDATA%\ClaudeHop` |

On Linux both folders follow `$XDG_CONFIG_HOME` when it is set. On Windows, if Claude Desktop was installed as an MSIX package and `%APPDATA%\Claude` has no data, ClaudeHop uses `%LOCALAPPDATA%\Packages\Claude_…\LocalCache\Roaming\Claude` instead.

The ClaudeHop folder holds the saved sign-ins and the backups (`session-backups/`, `settings-backups/`, `sidebar-history/`). **Show Data Folder** in the menu opens it, and `claudehop status` prints both folders.

| Environment variable | Effect |
|---|---|
| `CLAUDEHOP_CLAUDE_DATA_DIR` | Use this folder as Claude Desktop's data folder (for tests or an unusual install). |
| `CLAUDEHOP_DATA_DIR` | Keep ClaudeHop's own data in this folder. |
| `CLAUDEHOP_CLAUDE_COMMAND` | Linux: the command that starts Claude Desktop. Windows: the full path of Claude's `.exe`. |

## Limitations

- **Switching restarts Claude Desktop.** Running tasks stop as if you had quit the app. Session history is kept.
- Sessions sync only when you switch, so a session created on one account appears on the others after the next switch.
- Instances started with their own `--user-data-dir` are left alone.
- ClaudeHop relies on Claude Desktop's internal storage layout, which can change between releases. If switching misbehaves after a Claude update, please [open an issue](https://github.com/AINNATE/ClaudeHop/issues).

## FAQ

**Can I use two Claude accounts in Claude Desktop?**
Claude Desktop itself signs in to one account at a time. ClaudeHop saves the sign-in of each account and switches between them in one click, so you don't sign out and in again.

**Do my Claude Code sessions follow me when I switch accounts?**
Yes, if you turn on **Sessions** sync for that account. Claude Code and Cowork sessions are shared with the master account, so the same history is there after you switch.

**Where are my sign-ins stored?**
Only on your computer, encrypted with the operating system's key store (Keychain, libsecret or DPAPI). ClaudeHop sends nothing to any server; it only downloads its own updates from GitHub Releases.

**Does it work with Claude Desktop on Linux?**
Yes. It works with Anthropic's official Claude Desktop for Linux (beta) and with community builds that store data in `~/.config/Claude`, such as [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian).

## Development

```bash
swift build
./scripts/test.sh          # runs the tests against a fake Claude data folder
```

The tests never touch your real Claude data.

On Windows, run `scripts\windows\test.ps1`, then `smoke-test.ps1` (CLI) and `tray-test.ps1` (tray) with `powershell -ExecutionPolicy Bypass -File`. They use a fake Claude data folder and a fake Claude Desktop. Run the tray test from a signed-in desktop session, not over SSH: windows opened from SSH are never visible.

| Path | Contents |
|---|---|
| `Sources/ClaudeHopCore/` | Platform-independent core (Foundation only): saved sign-ins, sync, account switching |
| `Sources/ClaudeHopCLI/`, `Sources/ClaudeHopCommand/` | The `claudehop` command-line tool |
| `Sources/ClaudeHop/` | macOS menu bar app |
| `linux/` | Linux tray app (the installer is `scripts/install-linux.sh`) |
| `Sources/ClaudeHopWindows/`, `Sources/ClaudeHopTray/`, `scripts/windows/` | Windows: quitting and launching Claude, the tray app, build, install and test scripts |
| `Tests/` | Unit and integration tests |

Quitting and launching Claude is platform-specific, behind the `ClaudeAppController` protocol. User-facing strings go through `L("<English text>")`. Translations live in `Resources/<lang>.lproj/Localizable.strings`, and a test fails when a Vietnamese translation is missing.

### Releasing

```bash
./scripts/release.sh 1.2.0 notes.md   # sets the version, runs the tests, commits and tags v1.2.0
git push origin HEAD v1.2.0           # starts the release workflow
```

Move the entries under "Unreleased" in [CHANGELOG.md](CHANGELOG.md) to the new version first; that section makes a good `notes.md`. `release.sh` builds nothing and pushes nothing. Pushing the tag starts `.github/workflows/release.yml`, which builds the three packages, signs each one with the `UPDATE_SIGNING_KEY` secret and creates the GitHub Release, using the tag's message as the release notes. Running the workflow by hand (**Actions ▸ Release ▸ Run workflow**) is a dry run: it builds the packages, signs them with a throwaway key (never the real one, which only tag runs receive), uploads them as artifacts, and creates no release.

The signing key is created once with `scripts/update-signing-key.sh generate` (needs OpenSSL 3; on macOS, `brew install openssl@3`). It writes the public key to `Resources/UpdatePublicKey.txt` (built into every package) and prints the command that stores the private key as the secret. Keep a backup of the private key: without it, installed copies can no longer verify and receive updates.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request. Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md). To report a security issue, follow [SECURITY.md](SECURITY.md) and do not open a public issue. Changes in each release are listed in [CHANGELOG.md](CHANGELOG.md).

## License

Copyright 2026 Xuan Linh Nguyen.

ClaudeHop is licensed under the [Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for attribution. By contributing, you agree that your contributions are licensed under the same terms.
