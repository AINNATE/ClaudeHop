#!/usr/bin/env bash
# Cài ClaudeHop cho Linux vào thư mục của user (không cần sudo):
#   <prefix>/lib/claudehop/   claudehop (CLI), claudehop-tray, vi.lproj/, icons/
#   <prefix>/bin/claudehop, <prefix>/bin/claudehop-tray   (symlink)
#   ~/.local/share/applications/claudehop.desktop         (mục "ClaudeHop" trong menu ứng dụng)
#   ~/.config/autostart/claudehop.desktop                 (chỉ khi --autostart)
#
#   scripts/install-linux.sh [--prefix DIR] [--autostart] [--no-build] [--uninstall]
#
# Chạy từ gói release đã giải nén (ClaudeHop-<v>-linux-x86_64/install.sh) thì cài thẳng các file trong
# gói, không cần Swift. Chạy từ mã nguồn thì cần Swift toolchain để build
# (https://www.swift.org/install/linux/). Tray cần python3-gi,
# gir1.2-gtk-3.0 và gir1.2-ayatanaappindicator3-0.1: script chỉ kiểm tra và in lệnh cài, không tự cài.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# Gói release: binary đã build nằm ngay cạnh script.
PACKAGE=0
[[ -x "$HERE/claudehop" && -f "$HERE/version.txt" ]] && PACKAGE=1
PREFIX="$HOME/.local"
AUTOSTART=0
BUILD=1
UNINSTALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix) PREFIX="$2"; shift 2 ;;
    --prefix=*) PREFIX="${1#--prefix=}"; shift ;;
    --autostart) AUTOSTART=1; shift ;;
    --no-build) BUILD=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

LIB="$PREFIX/lib/claudehop"
BIN="$PREFIX/bin"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DESKTOP_FILE="$DATA_HOME/applications/claudehop.desktop"
AUTOSTART_FILE="$CONFIG_HOME/autostart/claudehop.desktop"

if [[ $UNINSTALL == 1 ]]; then
  pkill -f "$LIB/claudehop-tray" 2>/dev/null || true
  rm -rf "$LIB" "$LIB.new" "$LIB.previous" "$LIB.unpack"
  rm -f "$BIN/claudehop" "$BIN/claudehop-tray" "$DESKTOP_FILE" "$AUTOSTART_FILE"
  echo "Removed ClaudeHop from $PREFIX. Saved accounts stay in ${CONFIG_HOME}/ClaudeHop."
  exit 0
fi

[[ "$(uname -s)" == Linux ]] || { echo "This installer is for Linux; on macOS use scripts/build-app.sh." >&2; exit 1; }

mkdir -p "$LIB/icons" "$BIN" "$(dirname "$DESKTOP_FILE")"
if [[ $PACKAGE == 1 ]]; then
  # Cài từ gói: thay cả thư mục bằng nội dung gói (giống lúc ClaudeHop tự cập nhật).
  pkill -f "$LIB/claudehop-tray" 2>/dev/null || true
  if [[ "$HERE" != "$LIB" ]]; then
    find "$LIB" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    cp -R "$HERE"/. "$LIB/"
  fi
else
cd "$ROOT"
if [[ $BUILD == 1 ]]; then
  command -v swift >/dev/null || {
    echo "Swift is not installed. Get it from https://www.swift.org/install/linux/ (for example with swiftly), then run this again." >&2
    exit 1
  }
  # Thư viện Swift (kể cả Foundation) nhúng tĩnh: binary chạy được mà không cần runtime Swift.
  swift build -c release --product claudehop --static-swift-stdlib
fi
BUILT="$(swift build -c release --show-bin-path 2>/dev/null || echo "$ROOT/.build/release")/claudehop"
[[ -x "$BUILT" ]] || { echo "No build found at $BUILT" >&2; exit 1; }

install -m 755 "$BUILT" "$LIB/claudehop"
install -m 755 "$ROOT/linux/claudehop-tray" "$LIB/claudehop-tray"
# Bảng dịch đặt cạnh binary: Bundle.main của CLI và tray đều đọc <lang>.lproj ở đây.
for lproj in "$ROOT"/Resources/*.lproj; do
  rm -rf "$LIB/$(basename "$lproj")"
  cp -R "$lproj" "$LIB/"
done
install -m 644 "$ROOT/Resources/Icon/AppIcon.svg" "$LIB/icons/claudehop.svg"
"$LIB/claudehop" version | awk '{print $2}' > "$LIB/version.txt"
fi
ln -sf "$LIB/claudehop" "$BIN/claudehop"
ln -sf "$LIB/claudehop-tray" "$BIN/claudehop-tray"

write_desktop() {
  cat > "$1" <<EOF
[Desktop Entry]
Type=Application
Name=ClaudeHop
Comment=Switch between Claude Desktop accounts
Exec=$LIB/claudehop-tray
Icon=$LIB/icons/claudehop.svg
Terminal=false
Categories=Utility;
StartupNotify=false
EOF
}
write_desktop "$DESKTOP_FILE"
if [[ $AUTOSTART == 1 ]]; then
  mkdir -p "$(dirname "$AUTOSTART_FILE")"
  write_desktop "$AUTOSTART_FILE"
  echo "X-GNOME-Autostart-enabled=true" >> "$AUTOSTART_FILE"
fi

echo "Installed: $BIN/claudehop and $BIN/claudehop-tray ($("$LIB/claudehop" version))"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "Note: $BIN is not on PATH; add it to your shell profile." ;; esac

# Kiểm tra phần tray, chỉ in hướng dẫn (không tự cài gói hệ thống).
if ! python3 "$LIB/claudehop-tray" --check >/dev/null 2>&1; then
  echo
  echo "The tray icon needs GTK and AppIndicator bindings for Python. On Debian, Kali or Ubuntu:"
  echo "  sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1"
  echo "The claudehop command works without them."
fi

"$LIB/claudehop" status | head -4 || true
