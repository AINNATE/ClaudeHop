#!/usr/bin/env bash
# Tạo thêm hai gói tải tay cho một GitHub Release đã có: ClaudeHop-<version>-macos.dmg và
# ClaudeHop-<version>-windows-x64-setup.exe. Cả hai dựng lại từ gói zip mà workflow release đã build
# và ký (kiểm chữ ký bằng Resources/UpdatePublicKey.txt trước), nên app bên trong giống hệt bản zip.
# Tự cập nhật vẫn dùng các gói .zip / .tar.gz; hai gói này chỉ để người dùng tải lần đầu cho tiện.
# Chạy trên macOS (hdiutil), cần gh, makensis (brew install makensis) và OpenSSL 3.
#
#   scripts/make-download-packages.sh 1.1.0            build vào dist/downloads/
#   scripts/make-download-packages.sh 1.1.0 --upload   build rồi đính kèm vào release v1.1.0
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || { echo "usage: $0 <version> [--upload]" >&2; exit 2; }
UPLOAD="${2:-}"
REPO="$(sed -n 's/.*static let updateRepository = "\(.*\)".*/\1/p' Sources/ClaudeHopCore/BuildInfo.swift)"
TAG="v$VERSION"
OUT="dist/downloads"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
command -v makensis >/dev/null || { echo "makensis not found (brew install makensis)" >&2; exit 1; }

MAC_ZIP="ClaudeHop-$VERSION-macos.zip"
WIN_ZIP="ClaudeHop-$VERSION-windows-x64.zip"
gh release download "$TAG" -R "$REPO" -D "$WORK" -p "$MAC_ZIP" -p "$MAC_ZIP.sig" -p "$WIN_ZIP" -p "$WIN_ZIP.sig"
./scripts/update-signing-key.sh verify Resources/UpdatePublicKey.txt "$WORK/$MAC_ZIP" "$WORK/$WIN_ZIP"

rm -rf "$OUT"; mkdir -p "$OUT"

# DMG: ClaudeHop.app + lối tắt tới /Applications để kéo thả.
mkdir -p "$WORK/dmg"
ditto -x -k "$WORK/$MAC_ZIP" "$WORK/dmg"
[[ -d "$WORK/dmg/ClaudeHop.app" ]] || { echo "ClaudeHop.app missing from $MAC_ZIP" >&2; exit 1; }
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname "ClaudeHop $VERSION" -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO -ov \
  "$OUT/ClaudeHop-$VERSION-macos.dmg"

# Setup.exe: bộ cài NSIS bọc nội dung zip Windows (xem scripts/windows/installer.nsi). makensis cần
# locale UTF-8 để đọc comment tiếng Việt trong .nsi (không có LANG thì báo "Bad text encoding").
mkdir -p "$WORK/win"
ditto -x -k "$WORK/$WIN_ZIP" "$WORK/win"
[[ -f "$WORK/win/ClaudeHopTray.exe" && -f "$WORK/win/install.ps1" ]] || { echo "unexpected $WIN_ZIP layout" >&2; exit 1; }
LC_ALL=en_US.UTF-8 makensis -V2 -DVERSION="$VERSION" -DSRCDIR="$WORK/win" -DOUTFILE="$PWD/$OUT/ClaudeHop-$VERSION-windows-x64-setup.exe" \
  scripts/windows/installer.nsi

(cd "$OUT" && shasum -a 256 ClaudeHop-* | tee "ClaudeHop-$VERSION-downloads.sha256")

if [[ "$UPLOAD" == "--upload" ]]; then
  gh release upload "$TAG" -R "$REPO" --clobber "$OUT"/ClaudeHop-*
  echo "Uploaded to https://github.com/$REPO/releases/tag/$TAG"
fi
