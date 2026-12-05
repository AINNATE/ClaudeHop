# Changelog

All notable changes to ClaudeHop are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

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

[Unreleased]: https://github.com/AINNATE/ClaudeHop/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/AINNATE/ClaudeHop/releases/tag/v1.1.0
