#!/usr/bin/env bash
# Build và đóng gói bản Linux cho release: build/linux/ClaudeHop-<v>-linux-x86_64.tar.gz chứa thư mục
# ClaudeHop-<v>-linux-x86_64/ (claudehop với thư viện Swift nhúng tĩnh, claudehop-tray, bản dịch, icon,
# install.sh, version.txt). Giải nén rồi chạy ./install.sh là cài xong, không cần Swift.
# Version phải được ghi vào bản build trước (scripts/stamp-version.sh <v>); workflow release làm việc đó.
#
#   scripts/package-linux.sh [<version>]     mặc định: version trong BuildInfo.swift
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || { echo "Build the Linux package on Linux x86_64." >&2; exit 1; }

VERSION="${1:-$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/ClaudeHopCore/BuildInfo.swift)}"
swift build -c release --product claudehop --static-swift-stdlib
BUILT="$(swift build -c release --show-bin-path)/claudehop"
BUILT_VERSION="$("$BUILT" version | awk '{print $2}')"
[[ "$BUILT_VERSION" == "$VERSION" ]] || { echo "claudehop reports $BUILT_VERSION, expected $VERSION (run scripts/stamp-version.sh $VERSION first)" >&2; exit 1; }

NAME="ClaudeHop-$VERSION-linux-x86_64"
OUT="$ROOT/build/linux"
STAGE="$OUT/$NAME"
rm -rf "$STAGE" "$OUT/$NAME.tar.gz"
mkdir -p "$STAGE/icons"
install -m 755 "$BUILT" "$STAGE/claudehop"
install -m 755 linux/claudehop-tray "$STAGE/claudehop-tray"
cp -R Resources/*.lproj "$STAGE/"
install -m 644 Resources/Icon/AppIcon.svg "$STAGE/icons/claudehop.svg"
install -m 755 scripts/install-linux.sh "$STAGE/install.sh"
echo "$VERSION" > "$STAGE/version.txt"
tar -C "$OUT" --owner=0 --group=0 -czf "$OUT/$NAME.tar.gz" "$NAME"
echo "Built: $OUT/$NAME.tar.gz"
