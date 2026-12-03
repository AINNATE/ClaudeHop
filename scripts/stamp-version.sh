#!/usr/bin/env bash
# Ghi version (và khoá công khai cập nhật) vào mọi bản build:
#   Resources/Info.plist                  CFBundleShortVersionString (app macOS)
#   Sources/ClaudeHopCore/BuildInfo.swift version + khoá công khai (CLI, tray Linux/Windows)
# Khoá công khai lấy từ Resources/UpdatePublicKey.txt (không có file thì để trống: bản build đó báo
# bản mới nhưng không tự cài). Chạy bởi scripts/release.sh và workflow release (.github/workflows/release.yml).
#
#   scripts/stamp-version.sh <version>     vd 1.2.0
#   scripts/stamp-version.sh               giữ version trong Info.plist, chỉ ghi lại BuildInfo.swift
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="$ROOT/Resources/Info.plist"
OUT="$ROOT/Sources/ClaudeHopCore/BuildInfo.swift"
KEY_FILE="$ROOT/Resources/UpdatePublicKey.txt"

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
  VERSION="$(perl -0ne 'print $1 if /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/' "$PLIST")"
fi
# Giống SoftwareUpdate.isValidVersion: 1–4 nhóm chữ số, mỗi nhóm tối đa 6 chữ số.
[[ "$VERSION" =~ ^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$ ]] || { echo "Invalid version: '$VERSION' (expected e.g. 1.2.0)" >&2; exit 2; }

KEY=""
if [[ -s "$KEY_FILE" ]]; then
  KEY="$(tr -d '[:space:]' < "$KEY_FILE")"
  [[ "$KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo "$KEY_FILE is not a base64 Ed25519 public key" >&2; exit 1; }
fi

perl -0pi -e "s|(<key>CFBundleShortVersionString</key>\\s*<string>)[^<]*(</string>)|\${1}$VERSION\${2}|" "$PLIST"
REPO="$(perl -0ne 'print $1 if /<key>CHUpdateRepository<\/key>\s*<string>([^<]*)<\/string>/' "$PLIST")"

cat > "$OUT" <<SWIFT
// Tạo bởi scripts/stamp-version.sh: đừng sửa tay. BuildInfoTests kiểm tra file này khớp với
// Resources/Info.plist và Resources/UpdatePublicKey.txt.
public enum BuildInfo {
    public static let version = "$VERSION"
    // Repository GitHub chứa các bản release (Info.plist CHUpdateRepository).
    public static let updateRepository = "$REPO"
    // Khoá công khai Ed25519 (base64 của 32 byte) xác thực bản cập nhật; rỗng = không tự cài được.
    public static let updatePublicKey = "$KEY"
}
SWIFT
echo "Stamped version $VERSION${KEY:+ with update key $KEY}"
