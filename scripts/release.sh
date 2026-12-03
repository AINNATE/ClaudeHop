#!/usr/bin/env bash
# Phát hành một bản ClaudeHop lên GitHub Releases để bản đã cài tự cập nhật.
#
#   ./scripts/release.sh 1.2.0 [file-ghi-chu.md]
#
# Các bước: đặt version vào Info.plist → tạo khoá ký (lần đầu) → build → nén zip → ký Ed25519 →
# gh release create v<version> với ClaudeHop-<version>.zip và .zip.sig. Repo lấy từ
# CHUpdateRepository trong Resources/Info.plist; repo phải public để app tải được không cần đăng nhập.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTES="${2:-}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,3}$ ]] || { echo "usage: $0 <version, e.g. 1.2.0> [notes.md]" >&2; exit 1; }
PLIST=Resources/Info.plist
REPO="$(/usr/libexec/PlistBuddy -c 'Print :CHUpdateRepository' "$PLIST")"
CURRENT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"

gh repo view "$REPO" --json visibility --jq '.visibility' | grep -qx PUBLIC \
  || { echo "$REPO must exist and be public so the app can download releases" >&2; exit 1; }
if gh release view "v$VERSION" --repo "$REPO" >/dev/null 2>&1; then
  echo "release v$VERSION already exists in $REPO" >&2; exit 1
fi

# Khoá ký: tạo một lần, khoá công khai được commit cùng mã nguồn.
swift scripts/update-signing.swift generate > Resources/UpdatePublicKey.txt

if [[ "$VERSION" != "$CURRENT" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
fi

./scripts/test.sh
./scripts/build-app.sh

mkdir -p dist
ZIP="dist/ClaudeHop-$VERSION.zip"
rm -f "$ZIP" "$ZIP.sig"
ditto -c -k --keepParent build/ClaudeHop.app "$ZIP"
swift scripts/update-signing.swift sign "$ZIP" > "$ZIP.sig"

ARGS=(--repo "$REPO" --title "ClaudeHop $VERSION")
if [[ -n "$NOTES" ]]; then ARGS+=(--notes-file "$NOTES"); else ARGS+=(--generate-notes); fi
gh release create "v$VERSION" "$ZIP" "$ZIP.sig" "${ARGS[@]}"
echo "Released ClaudeHop $VERSION to https://github.com/$REPO/releases/tag/v$VERSION"
