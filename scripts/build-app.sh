  pkill -x ClaudeHop 2>/dev/null || true
  # App từng tên MultiClaude: thoát và gỡ bản cũ, dữ liệu được ClaudeHop tự chuyển khi mở lần đầu.
  pkill -x MultiClaude 2>/dev/null || true
  rm -rf "/Applications/MultiClaude.app"
  rm -rf "/Applications/ClaudeHop.app"
#!/usr/bin/env bash
# Build ClaudeHop.app (release) vào thư mục build/. Thêm --install để copy vào /Applications.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/ClaudeHop.app"

cd "$ROOT"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ClaudeHop"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClaudeHop"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# Khoá công khai để app xác thực bản cập nhật (tạo bởi scripts/release.sh lần đầu). Không có thì
# app vẫn kiểm tra và báo bản mới, nhưng chỉ mở trang release thay vì tự cài.
if [[ -s "$ROOT/Resources/UpdatePublicKey.txt" ]]; then
  /usr/libexec/PlistBuddy -c "Add :CHUpdatePublicKey string $(tr -d '[:space:]' < "$ROOT/Resources/UpdatePublicKey.txt")" "$APP/Contents/Info.plist"
fi
mkdir -p "$APP/Contents/Resources/en.lproj"
cp -R "$ROOT/Resources/vi.lproj" "$APP/Contents/Resources/"
cp "$ROOT/Resources/AppIcon.icns" "$ROOT"/Resources/MenuBarIcon*.png "$APP/Contents/Resources/"

# Ký ad-hoc để macOS cho chạy và cho phép đăng ký "Mở cùng máy".
codesign --force --deep --sign - "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x ClaudeHop 2>/dev/null || true
  # App từng tên MultiClaude: thoát và gỡ bản cũ; ClaudeHop tự chuyển dữ liệu khi mở lần đầu.
  pkill -x MultiClaude 2>/dev/null || true
  rm -rf "/Applications/MultiClaude.app"
  rm -rf "/Applications/ClaudeHop.app"
  cp -R "$APP" /Applications/
  echo "Installed: /Applications/ClaudeHop.app"
  open /Applications/ClaudeHop.app
fi
