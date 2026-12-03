# Contributing to ClaudeHop

Thanks for your interest in improving ClaudeHop! Bug reports, translations, documentation and code are all welcome.

## Reporting bugs and requesting features

Before opening an issue, search the existing [issues](https://github.com/AINNATE/ClaudeHop/issues). A good bug report includes:

- your OS and version, plus the ClaudeHop and Claude Desktop versions;
- what you did, what you expected, and what happened;
- relevant log output, with tokens, emails and account IDs removed.

Security issues should **not** be reported as issues. See [SECURITY.md](SECURITY.md).

## Development setup

```bash
git clone https://github.com/AINNATE/ClaudeHop.git
cd ClaudeHop
swift build
./scripts/test.sh
```

`./scripts/test.sh` points ClaudeHop at a temporary fake Claude data folder through `CLAUDEHOP_CLAUDE_DATA_DIR`. Always run the tests this way, never against your real Claude data. When you test by hand, set both `CLAUDEHOP_CLAUDE_DATA_DIR` and `CLAUDEHOP_DATA_DIR` to scratch folders.

| Platform | Extra checks |
|---|---|
| macOS | `./scripts/build-app.sh` must build. |
| Linux | `./scripts/linux-smoke-test.sh` runs the full CLI flow against a fake Claude. |
| Windows | See `scripts/windows/` for the build and smoke-test scripts. |

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Keep each pull request focused on one change. Add or update tests for any behavior change.
3. Make sure `./scripts/test.sh` passes and the app or CLI still builds on the platforms you touched.
4. Describe what changed and why, and how you tested it.
5. Every pull request must pass CI before it is merged. The [CI workflow](.github/workflows/ci.yml) builds and tests on macOS, Linux and Windows, and runs the Linux and Windows smoke tests against fake Claude data.

## Code guidelines

- Write identifiers, log messages, error strings and commit messages in English.
- Keep `Sources/ClaudeHopCore/` free of platform UI frameworks: Foundation only, so it builds on macOS, Linux and Windows. Put platform-specific code behind protocols such as `ClaudeAppController`.
- Route every user-facing string through `L("<English text>")`, and add a Vietnamese translation to `Resources/vi.lproj/Localizable.strings`. The test suite fails when a translation is missing or has a mismatched placeholder.
- Be careful with sync code. It edits Claude Desktop's data, so any change must preserve backups and must never copy credentials or identity keys between accounts.

## Adding a language

1. Create `Resources/<lang>.lproj/Localizable.strings`, using the Vietnamese file as a template.
2. Register the language in `Sources/ClaudeHopCore/Localization.swift`.
3. Run `./scripts/test.sh` to check that every string is translated.

## License

By contributing to ClaudeHop, you agree that your contributions will be licensed under the [Apache License, Version 2.0](LICENSE).
