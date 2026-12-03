#!/usr/bin/env bash
# Chạy thử toàn bộ luồng của CLI `claudehop` trên Linux với thư mục Claude GIẢ và một "Claude Desktop"
# giả (script bash chờ SIGTERM). Không đụng dữ liệu Claude thật hay Claude thật đang chạy: thư mục dữ
# liệu bị ghi đè nên LinuxClaudeApp chỉ thấy process mở bằng --user-data-dir=<thư mục giả>.
#
#   scripts/linux-smoke-test.sh [đường-dẫn-claudehop]    (mặc định: .build/debug/claudehop)
set -euo pipefail
cd "$(dirname "$0")/.."
CLAUDEHOP="$(realpath "${1:-.build/debug/claudehop}")"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/claudehop-smoke-XXXXXX")"
export CLAUDEHOP_CLAUDE_DATA_DIR="$WORK/claude"
export CLAUDEHOP_DATA_DIR="$WORK/claudehop"
export CLAUDEHOP_CLAUDE_COMMAND="$WORK/bin/claude-desktop"
export FAKE_CLAUDE_LOG="$WORK/fake-claude.log"
cleanup() {
  pkill -TERM -f "$WORK/bin/claude-desktop" 2>/dev/null || true
  sleep 0.5
  pkill -KILL -f "$WORK/bin/claude-desktop" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK/bin" "$CLAUDEHOP_CLAUDE_DATA_DIR"
cat > "$WORK/bin/claude-desktop" <<'EOF'
#!/usr/bin/env bash
# Claude Desktop giả: ghi lại lần mở / thoát, thoát khi nhận SIGTERM.
trap 'echo quit >> "$FAKE_CLAUDE_LOG"; exit 0' TERM
echo "launch $*" >> "$FAKE_CLAUDE_LOG"
while true; do sleep 0.2; done
EOF
chmod +x "$WORK/bin/claude-desktop"

pass=0
check() { # check <mô tả> <lệnh...>
  local what="$1"; shift
  if "$@"; then pass=$((pass + 1)); echo "ok   $what"; else echo "FAIL $what"; exit 1; fi
}
hop() { echo "\$ claudehop $*" >&2; "$CLAUDEHOP" "$@"; }

# Đăng nhập giả: config.json + Cookies + Local Storage của tài khoản $1, session trong org $2.
sign_in() {
  local account="$1" org="$2"
  printf '{\n\t"darkMode": "dark",\n\t"lastKnownAccountUuid": "%s",\n\t"oauth:tokenCacheV2": "token-%s"\n}\n' "$account" "$account" \
    > "$CLAUDEHOP_CLAUDE_DATA_DIR/config.json"
  echo "cookies-$account" > "$CLAUDEHOP_CLAUDE_DATA_DIR/Cookies"
  rm -rf "$CLAUDEHOP_CLAUDE_DATA_DIR/Local Storage"
  mkdir -p "$CLAUDEHOP_CLAUDE_DATA_DIR/Local Storage/leveldb"
  echo "ls-$account" > "$CLAUDEHOP_CLAUDE_DATA_DIR/Local Storage/leveldb/LOG"
  mkdir -p "$CLAUDEHOP_CLAUDE_DATA_DIR/claude-code-sessions/$account/$org"
  echo "{\"session\": \"$account\"}" > "$CLAUDEHOP_CLAUDE_DATA_DIR/claude-code-sessions/$account/$org/local_$account.json"
}
running() { pgrep -f "$WORK/bin/claude-desktop" >/dev/null; }
not_running() { ! running; }
launches() { grep -c '^launch' "$FAKE_CLAUDE_LOG" 2>/dev/null || echo 0; }
quits() { grep -c '^quit' "$FAKE_CLAUDE_LOG" 2>/dev/null || echo 0; }

A=aaaaaaaa-1111-4111-8111-111111111111
B=bbbbbbbb-2222-4222-8222-222222222222

sign_in "$A" org-a
setsid -f "$WORK/bin/claude-desktop" --user-data-dir="$CLAUDEHOP_CLAUDE_DATA_DIR" </dev/null >/dev/null 2>&1
sleep 0.5

check "status sees the fake Claude running" bash -c "'$CLAUDEHOP' status | grep -q 'Claude Desktop: running'"
check "status reports the unsaved account" bash -c "'$CLAUDEHOP' status --json | grep -Eq '\"currentAccount\" ?: \"$A\"'"

hop save Personal
sleep 0.5
check "save quit and reopened Claude" test "$(quits)" = 1 -a "$(launches)" -ge 2
check "reopened Claude uses the fake data folder" grep -q "launch --user-data-dir=$CLAUDEHOP_CLAUDE_DATA_DIR" "$FAKE_CLAUDE_LOG"
check "first saved account is the master" bash -c "'$CLAUDEHOP' list | grep -q 'Personal (master)'"

hop add --no-launch
check "add signed out" bash -c "! grep -q lastKnownAccountUuid '$CLAUDEHOP_CLAUDE_DATA_DIR/config.json'"
check "add removed the cookies" test ! -e "$CLAUDEHOP_CLAUDE_DATA_DIR/Cookies"
check "add --no-launch left Claude closed" not_running

sign_in "$B" org-b
hop save Work --no-launch
check "two accounts, Work signed in" bash -c "'$CLAUDEHOP' list | grep -q '^\* 2. Work'"

hop sync-options Work --settings off
check "sync-options saved" bash -c "'$CLAUDEHOP' sync-options Work --json | grep -Eq '\"settings\" ?: false'"

hop switch Personal
sleep 0.5
check "switch restored Personal's sign-in" grep -Eq "\"lastKnownAccountUuid\" ?: \"$A\"" "$CLAUDEHOP_CLAUDE_DATA_DIR/config.json"
check "switch restored Personal's cookies" grep -q "cookies-$A" "$CLAUDEHOP_CLAUDE_DATA_DIR/Cookies"
check "shared config keys untouched" grep -Eq '"darkMode" ?: "dark"' "$CLAUDEHOP_CLAUDE_DATA_DIR/config.json"
check "sessions from Work synced into the master" test -f "$CLAUDEHOP_CLAUDE_DATA_DIR/claude-code-sessions/$A/org-a/local_$B.json"
check "sessions from the master synced into Work" test -f "$CLAUDEHOP_CLAUDE_DATA_DIR/claude-code-sessions/$B/org-b/local_$A.json"
check "switch reopened Claude" running

hop switch 2
sleep 0.5
check "switch by number restored Work" grep -q "cookies-$B" "$CLAUDEHOP_CLAUDE_DATA_DIR/Cookies"
quit_before=$(quits)
hop sync
sleep 0.5
check "sync quit Claude" test "$(quits)" -gt "$quit_before"
check "sync reopened Claude (it was running)" running

hop master --none --no-launch
check "master --none stopped syncing" bash -c "'$CLAUDEHOP' master | grep -q 'No master account'"
hop master Personal --no-launch
check "master set again" bash -c "'$CLAUDEHOP' master | grep -q 'Master: Personal'"

hop rename Work Office
hop delete Office --yes
check "rename + delete" bash -c "'$CLAUDEHOP' list | grep -q Personal && ! '$CLAUDEHOP' list | grep -q Office"
check "unknown account fails with exit code 1" bash -c "'$CLAUDEHOP' switch nobody; test \$? -eq 1"
check "unknown command fails with exit code 2" bash -c "'$CLAUDEHOP' frobnicate; test \$? -eq 2"

echo "linux-smoke-test: $pass checks passed"
