# Changelog

All notable changes to ClaudeHop are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.1] - 2026-12-05

### Added

- Windows installer, `ClaudeHop-<version>-windows-x64-setup.exe`, next to the
  zip in each release. It installs ClaudeHop for the current user only, can
  start it at sign-in, and runs the same `install.ps1` as the zip.

### Fixed

- Windows: switching accounts and **Add Account…** now change the claude.ai
  sign-in too. Claude Desktop for Windows keeps its cookies in `Network\Cookies`,
  which ClaudeHop did not save or swap, so Claude stayed signed in to the
  account that was open. Accounts saved with 1.1.0 on Windows have no cookies
  in their saved sign-in: after updating, switch to each one, sign in again if
  Claude asks, and choose **Save Current Account…**.
- Windows tray and macOS app: changes made with the `claudehop` command while
  the tray or app is running (accounts saved, renamed or deleted, sync options,
  master account) now show up in the menu and are no longer overwritten. The
  tray kept the account list it read at startup and wrote it back at the next
  switch, so a renamed account got its old name back and an account saved from
  the command line disappeared from the list.
- Two accounts can no longer have the same name. Renaming or saving an account
  with the name of another one (ignoring case) now shows an error, because
  `claudehop switch <name>` and the other commands always picked the first of
  them. Saving a new account with a name already in use no longer quits Claude
  first.
- Linux: switching or saving an account no longer leaves Claude Desktop stuck
  while quitting. ClaudeHop took every Chromium helper process (GPU, renderer,
  zygote) for Claude's main process and stopped them all at once, so Claude
  kept restarting its GPU process and never exited. It now asks only the main
  process to quit.
- Linux tray: **Force Quit** after **Save Current Account…** now force quits
  Claude. Before, the retry saved nothing and showed the "did not quit in time"
  error again.
- `claudehop sync` without a master account no longer quits and reopens
  Claude Desktop before saying there is nothing to sync.

## [1.1.0] - 2026-12-05

First public release. ClaudeHop is now open source under the Apache License 2.0,
with builds for macOS, Windows and Linux.

### Added

- One-click switching between saved Claude Desktop accounts: ClaudeHop quits
  Claude, saves the current sign-in (including freshly refreshed tokens),
  restores the target account's sign-in and relaunches Claude.
- Master account and per-account sync options: each account can share
  Claude Code and Cowork sessions, receive sidebar sections and receive Claude
  preferences from the master. Sections and settings are merged three ways, and
  identity keys, caches, analytics and credentials are never copied.
- Backups of everything a sync replaces, kept in ClaudeHop's data folder.
- **Manage Accounts** window on macOS and Windows to choose the master and
  sync options, and to rename, delete or reorder accounts. On Linux the tray
  menu offers the same choices under **Master Account** and **What Each
  Account Syncs**. **Stop Session Sync** separates shared sessions again.
- macOS menu bar app, with **Launch at Login** and **Show Account Name in Menu
  Bar** options.
- Linux tray app (GTK 3 and AppIndicator) and installer, for community builds of
  Claude Desktop that store data in `~/.config/Claude`.
- Windows tray app with install and uninstall scripts. Claude Desktop is asked
  to close the way Windows does at sign-out, and ClaudeHop asks before
  force-quitting it.
- `claudehop` command-line tool: `list`, `status`, `switch`, `save`, `add`,
  `rename`, `delete`, `master`, `sync-options`, `sync`, `update` and
  `version`, with `--json` output. It is included in the Linux and Windows
  packages; on macOS, build it from source (as `claudehop-cli`).
- English and Vietnamese UI. The language follows the system by default; on
  macOS and Windows it can be fixed under **Settings ▸ Language**.
- Signed self-updates on macOS, Linux and Windows: release packages are built by
  GitHub Actions from a version tag and signed with Ed25519, and an update is
  installed only after its signature, version and (on macOS) bundle are
  verified and you confirm it. The app and trays check for updates once a day;
  on macOS and Windows this can be turned off.
- Continuous integration that builds and tests on macOS, Linux and Windows and
  runs CLI and tray smoke tests against a fake Claude Desktop.
- README, contributing guide, security policy, code of conduct, issue forms and
  a pull request template.

[Unreleased]: https://github.com/AINNATE/ClaudeHop/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/AINNATE/ClaudeHop/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/AINNATE/ClaudeHop/releases/tag/v1.1.0
