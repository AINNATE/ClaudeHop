<!-- Thanks for contributing to ClaudeHop! Please read CONTRIBUTING.md first. -->

## What and why

<!-- What does this pull request change, and why? Link the issue it fixes, e.g. "Fixes #123". -->

## How it was tested

<!-- Commands you ran and what you checked by hand. Never test against your real Claude data. -->

Platforms tested:

- [ ] macOS
- [ ] Linux
- [ ] Windows

## Checklist

- [ ] `./scripts/test.sh` passes (on Windows: `scripts\windows\test.ps1`).
- [ ] The app or CLI still builds on the platforms I touched (`./scripts/build-app.sh` on macOS, `./scripts/linux-smoke-test.sh` on Linux, `scripts/windows/` on Windows).
- [ ] I added or updated tests for any behavior change.
- [ ] Identifiers, log messages, error strings and commit messages are in English.
- [ ] New user-facing strings go through `L("...")` and have a Vietnamese translation in `Resources/vi.lproj/Localizable.strings`.
- [ ] `Sources/ClaudeHopCore/` still uses Foundation only.
- [ ] Sync changes keep backups and never copy credentials or identity keys between accounts.
- [ ] I updated the documentation (README, `CHANGELOG.md` under "Unreleased") if users will notice the change.
- [ ] Logs, screenshots and test data in this pull request contain no tokens, emails or account IDs.
