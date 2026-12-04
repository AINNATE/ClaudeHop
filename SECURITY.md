# Security Policy

ClaudeHop handles Claude Desktop sign-in data, so we take security reports seriously.

## Supported versions

Only the [latest release](https://github.com/AINNATE/ClaudeHop/releases/latest) receives security fixes. Installed copies update themselves after you confirm (see [Updates](README.md#updates)).

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Report privately through GitHub's [private vulnerability reporting](https://github.com/AINNATE/ClaudeHop/security/advisories/new). Include:

- a description of the issue and its impact;
- steps to reproduce, or a proof of concept;
- the affected platform and ClaudeHop version (`claudehop version`, or `claudehop-cli version` on macOS).

Remove real tokens, email addresses and account IDs from anything you send.

We aim to acknowledge reports within 7 days. We'll keep you updated while we work on a fix. With your permission, we'll credit you when the fix is released.

## Scope

The following are in scope:

- leaking or exposing saved sign-ins, tokens or other account data;
- syncing credentials or identity data between accounts;
- bypassing update signature verification, or making ClaudeHop install an older or different version than the one offered;
- any way for ClaudeHop, its installers or its updater to modify files outside the Claude and ClaudeHop data folders and ClaudeHop's own install location.

Out of scope:

- vulnerabilities in Claude Desktop itself, which should be reported to Anthropic;
- attacks that need malware already running as your user, or an unlocked computer: saved sign-ins are protected by the operating system's key store, like Claude Desktop's own;
- the fact that ClaudeHop is not notarized on macOS or code-signed on Windows. Release packages are signed with the update key instead (see below).

## Verifying a download

Every release package has an Ed25519 signature next to it (`<package>.sig`). The public key is [`Resources/UpdatePublicKey.txt`](Resources/UpdatePublicKey.txt). To check a package by hand, download it and its `.sig` into the same folder, then run this from a source checkout (needs OpenSSL 3):

```bash
./scripts/update-signing-key.sh verify Resources/UpdatePublicKey.txt ~/Downloads/ClaudeHop-<version>-macos.zip
```
