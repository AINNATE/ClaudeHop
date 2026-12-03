#!/usr/bin/env bash
# Chạy test trên một thư mục Claude giả trong $TMPDIR, không đụng vào dữ liệu Claude thật.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLAUDEHOP_CLAUDE_DATA_DIR="${TMPDIR:-/tmp}/claudehop-fake-claude-$$"
trap 'rm -rf "$CLAUDEHOP_CLAUDE_DATA_DIR"' EXIT
swift test "$@"
