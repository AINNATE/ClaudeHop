#!/usr/bin/env bash
# Chuẩn bị một bản ClaudeHop trên máy này: ghi version vào mọi bản build, chạy test, commit và tạo tag
# v<version> (tag có chú thích = ghi chú phát hành). KHÔNG push và không build gói: khi tag được push
# lên GitHub, workflow release (.github/workflows/release.yml) build bản macOS, Linux và Windows, ký
# từng gói bằng secret UPDATE_SIGNING_KEY và tạo GitHub Release; các bản đã cài tự cập nhật từ đó.
#
#   ./scripts/release.sh 1.2.0 [notes.md]       ghi chú mặc định: tiêu đề các commit từ tag trước
#   git push origin HEAD v1.2.0                 bước phát hành thật (người phát hành tự chạy)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTES="${2:-}"
[[ "$VERSION" =~ ^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$ ]] || { echo "usage: $0 <version, e.g. 1.2.0> [notes.md]" >&2; exit 2; }
[[ -z "$NOTES" || -f "$NOTES" ]] || { echo "notes file not found: $NOTES" >&2; exit 2; }
[[ -z "$(git status --porcelain)" ]] || { echo "commit or stash your changes first" >&2; exit 1; }
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && { echo "tag v$VERSION already exists" >&2; exit 1; }
[[ -s Resources/UpdatePublicKey.txt ]] || {
  echo "Resources/UpdatePublicKey.txt is missing: create the signing key first (scripts/update-signing-key.sh generate)." >&2
  exit 1
}
PLIST=Resources/Info.plist
CURRENT="$(perl -0ne 'print $1 if /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/' "$PLIST")"
NEWEST="$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -1)"
[[ "$VERSION" != "$CURRENT" && "$NEWEST" == "$VERSION" ]] || { echo "$VERSION is not newer than $CURRENT" >&2; exit 1; }
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[[ "$BRANCH" == main ]] || echo "Note: releasing from branch $BRANCH, not main."

./scripts/stamp-version.sh "$VERSION"
# CFBundleVersion (số build của macOS) tăng 1 mỗi bản.
perl -0pi -e 's|(<key>CFBundleVersion</key>\s*<string>)(\d+)(</string>)|$1.($2+1).$3|e' "$PLIST"
./scripts/test.sh

PREVIOUS="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
MESSAGE="$(mktemp)"
trap 'rm -f "$MESSAGE"' EXIT
if [[ -n "$NOTES" ]]; then
  cat "$NOTES" > "$MESSAGE"
else
  git log --no-merges --pretty='- %s' ${PREVIOUS:+"$PREVIOUS..HEAD"} > "$MESSAGE"
fi

git add "$PLIST" Sources/ClaudeHopCore/BuildInfo.swift
git commit -q -m "Release $VERSION"
# verbatim: giữ nguyên các dòng "## …" của ghi chú Markdown (mặc định git bỏ dòng bắt đầu bằng #).
git tag -a "v$VERSION" --cleanup=verbatim -F "$MESSAGE"
echo "Committed and tagged v$VERSION on $BRANCH. Release notes (from the tag):"
git for-each-ref "refs/tags/v$VERSION" --format='%(contents)' | sed 's/^/  /'
echo
echo "To publish, push the commit and the tag; GitHub Actions builds, signs and creates the release:"
echo "  git push origin HEAD v$VERSION"
