<div align="center">

<img src="Resources/Icon/AppIcon.svg" width="112" height="112" alt="Icon của ClaudeHop: hai biểu tượng Claude chồng lên nhau, mỗi cái là một tài khoản">

# ClaudeHop

**Công cụ đổi tài khoản Claude Desktop: chuyển giữa nhiều tài khoản Claude chỉ bằng một cú bấm trên macOS, Windows và Linux, vẫn dùng chung session Claude Code, section sidebar và cài đặt giữa các tài khoản.**

[**Tải về cho macOS, Windows hoặc Linux**](https://github.com/AINNATE/ClaudeHop/releases/latest) · [Cài đặt](#cài-đặt) · [Sử dụng](#sử-dụng) · [Dòng lệnh](#dòng-lệnh) · [Nhật ký thay đổi](CHANGELOG.md)

[![CI](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml/badge.svg)](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml)
![Platforms](https://img.shields.io/badge/platform-macOS%20%7C%20Linux%20%7C%20Windows-blue)
![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange)
[![License](https://img.shields.io/badge/license-Apache%202.0-green)](LICENSE)

[English](README.md) · Tiếng Việt

**Nhà tài trợ**

<a href="https://snapgen.ai/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/snapgen.png" width="240" alt="Snapgen.ai: free unlimited AI video generator"></a>
<a href="https://vidogrid.ai/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/vidogrid.png" width="240" alt="VidoGrid.ai: AI video, image and voice studio"></a>
<a href="https://ainnate.com/?utm_source=github&utm_medium=readme&utm_campaign=claudehop"><img src="docs/sponsors/ainnate.png" width="240" alt="AINNATE: from idea to product"></a>

<img src="docs/demo-switch-vi.gif" width="720" alt="Demo ClaudeHop: bấm Cá nhân trên thanh menu, Claude Desktop chuyển từ tài khoản Công ty và các session vẫn còn nguyên">

</div>

> [!NOTE]
> ClaudeHop là dự án độc lập, không liên kết, không được Anthropic xác nhận hay tài trợ. "Claude" là nhãn hiệu của Anthropic.

## Vì sao cần ClaudeHop?

Claude Desktop mỗi lúc chỉ đăng nhập được một tài khoản. Nếu bạn dùng một tài khoản cá nhân và một tài khoản công ty, hay nhiều tài khoản team, mỗi lần đổi là một lần đăng xuất rồi đăng nhập lại, và mỗi tài khoản giữ session, sidebar và cài đặt riêng.

ClaudeHop là app miễn phí, mã nguồn mở, chạy trên thanh menu hoặc khay hệ thống. App lưu đăng nhập của từng tài khoản và hoán đổi giúp bạn, nên bạn dùng được nhiều tài khoản Claude trên một máy mà không phải đăng xuất. ClaudeHop cũng giữ các tài khoản đồng bộ với nhau: cùng session Claude Code và Cowork, cùng section sidebar và cùng cài đặt Claude ở mọi tài khoản.

## Tính năng

- **Đổi tài khoản bằng một cú bấm.** ClaudeHop thoát Claude Desktop, nạp đăng nhập của tài khoản đích rồi mở lại Claude. Không phải đăng xuất, không phải mở trình duyệt.
- **Đồng bộ theo tài khoản master.** Các tài khoản phụ có thể dùng chung session Claude Code / Cowork, section sidebar và cài đặt Claude (chế độ quyền, auto mode, editor ưa thích…) với master. Bạn chọn mỗi tài khoản đồng bộ những gì.
- **An toàn dữ liệu.** Mọi thứ bị thay thế khi đồng bộ đều được sao lưu trước. Session đã xoá thì vẫn bị xoá, và token đăng nhập không bao giờ rời khỏi máy.
- **Chạy tự nhiên trên mọi nền tảng.**
  - macOS: app trên thanh menu.
  - Linux và Windows: app trên khay hệ thống.
  - Mọi nền tảng: công cụ dòng lệnh `claudehop` đầy đủ (có sẵn trong gói Linux và Windows; trên macOS cần build từ mã nguồn).
- **Giao diện tiếng Anh và tiếng Việt.** Mặc định theo ngôn ngữ hệ thống.
- **Tự cập nhật có ký số** trên macOS, Linux và Windows, từ bản phát hành do GitHub Actions build.

## Yêu cầu

| Nền tảng | Yêu cầu |
|---|---|
| macOS | macOS 13 trở lên (Apple silicon hoặc Intel). Build từ mã nguồn: Xcode Command Line Tools có Swift 5.10 trở lên. |
| Linux | Claude Desktop cho Linux: bản chính thức của Anthropic (beta, Ubuntu 22.04+ hoặc Debian 12+) hoặc một bản do cộng đồng đóng gói như [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian). Gói release cần máy x86_64, glibc 2.38 trở lên (Ubuntu 24.04, Debian 13, Fedora 39 hoặc mới hơn) và libcurl 4; trên bản phân phối cũ hơn, hãy build từ mã nguồn với [Swift 5.10+](https://www.swift.org/install/linux/). Icon trên khay cần Python 3 với GTK 3 và AppIndicator, và một panel hiển thị được icon StatusNotifier (trên GNOME là extension AppIndicator). |
| Windows | Windows 10 hoặc 11 (x64) và Claude Desktop cho Windows. Build từ mã nguồn: [Swift cho Windows](https://www.swift.org/install/windows/) và Visual Studio 2022 Build Tools (CI dùng Swift 6.4.3). |

Anthropic phát hành Claude Desktop cho Linux dạng gói `.deb` (beta) cho Ubuntu và Debian; cài bằng `sudo apt install claude-desktop` từ repo APT của Anthropic, theo hướng dẫn [Claude Desktop on Linux](https://code.claude.com/docs/en/desktop-linux). ClaudeHop cũng chạy với các bản do cộng đồng đóng gói cho bản phân phối khác. Bản nào cũng được, miễn là lưu dữ liệu tại `~/.config/Claude` (hoặc `$XDG_CONFIG_HOME/Claude`).

## Cài đặt

### Tải về

Tải gói cho nền tảng của bạn từ [bản phát hành mới nhất](https://github.com/AINNATE/ClaudeHop/releases/latest):

| Nền tảng | Gói |
|---|---|
| macOS (Apple silicon và Intel) | `ClaudeHop-<version>-macos.dmg` (đã ký và notarize), hoặc `ClaudeHop-<version>-macos.zip` |
| Windows (x64) | `ClaudeHop-<version>-windows-x64-setup.exe` (bộ cài), hoặc `ClaudeHop-<version>-windows-x64.zip` |
| Linux (x86_64) | `ClaudeHop-<version>-linux-x86_64.tar.gz` |

Sau đó làm theo các bước cho nền tảng của bạn bên dưới. Bản đã cài tự cập nhật (xem [Cập nhật](#cập-nhật)).

### macOS

Mở `ClaudeHop-<version>-macos.dmg` rồi kéo `ClaudeHop.app` vào thư mục **Applications**. App trong DMG được ký bằng Developer ID và đã được Apple notarize, nên mở như mọi app khác.

Gói `.zip` chứa cùng app nhưng chỉ ký ad-hoc (đây là gói các bản đã cài dùng để tự cập nhật). Nếu cài từ zip, giải nén rồi chuyển `ClaudeHop.app` vào `/Applications`. Lần đầu mở, macOS sẽ chặn bản này. Trên macOS 15 (Sequoia) trở lên:

1. Mở `ClaudeHop.app`. macOS báo không xác minh được app; bấm **Done** (Xong).
2. Mở **System Settings ▸ Privacy & Security** (Cài đặt hệ thống ▸ Quyền riêng tư & Bảo mật), cuộn xuống phần **Security** (Bảo mật), bấm **Open Anyway** (Vẫn mở) cạnh dòng thông báo về ClaudeHop. Xác nhận bằng mật khẩu hoặc Touch ID.
3. Mở lại `ClaudeHop.app` và bấm **Open Anyway** (Vẫn mở).

macOS ghi nhớ lựa chọn này, và các bản cập nhật do ClaudeHop cài sẽ mở mà không hỏi lại. Trên macOS 13 và 14, bạn có thể Control-click vào app, chọn **Open** (Mở), rồi bấm **Open** lần nữa. Nút **Open Anyway** chỉ hiện trong khoảng một giờ sau khi macOS chặn app: nếu không thấy, hãy mở app lại trước.

Hoặc build từ mã nguồn:

```bash
git clone https://github.com/AINNATE/ClaudeHop.git
cd ClaudeHop
./scripts/build-app.sh --install
```

Lệnh này build app, cài vào `/Applications/ClaudeHop.app` rồi mở app. Bản bạn tự build không bị gắn cờ quarantine, nên macOS mở luôn, không cần các bước cho gói zip ở trên.

### Linux

Tải `ClaudeHop-<version>-linux-x86_64.tar.gz` từ [Releases](https://github.com/AINNATE/ClaudeHop/releases), rồi:

```bash
tar -xzf ClaudeHop-*-linux-x86_64.tar.gz
./ClaudeHop-*-linux-x86_64/install.sh --autostart
```

Hoặc build từ mã nguồn (cần [Swift](https://www.swift.org/install/linux/)):

```bash
git clone https://github.com/AINNATE/ClaudeHop.git
cd ClaudeHop
./scripts/install-linux.sh --autostart
```

Cả hai cách đều cài vào `~/.local` (`claudehop` và `claudehop-tray` nằm trong `~/.local/bin`), không cần `sudo`. `--autostart` mở tray mỗi khi bạn đăng nhập. Icon trên khay cần thêm các gói sau (Debian, Ubuntu, Kali):

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1
```

ClaudeHop mở Claude Desktop bằng lệnh đầu tiên tìm thấy: `claude-desktop`, `Claude`, `claude-desktop.AppImage` hoặc `Claude.AppImage` trong `PATH`, trong `~/.local/bin` hoặc `~/Applications`, hoặc dòng `Exec=` trong file `.desktop` của Claude. Nếu Claude của bạn nằm chỗ khác, đặt biến `CLAUDEHOP_CLAUDE_COMMAND` (vd `~/Apps/Claude.AppImage`) trong môi trường phiên đăng nhập.

Gỡ cài đặt: chạy `install.sh --uninstall` trong thư mục gói đã giải nén, hoặc `./scripts/install-linux.sh --uninstall` trong thư mục mã nguồn. Các tài khoản đã lưu vẫn được giữ trong `~/.config/ClaudeHop`.

### Windows

Cách dễ nhất là dùng bộ cài: tải `ClaudeHop-<version>-windows-x64-setup.exe` từ [Releases](https://github.com/AINNATE/ClaudeHop/releases), chạy và làm theo các bước. Bộ cài chỉ cài ClaudeHop cho tài khoản Windows của bạn (không cần quyền quản trị), có thể tự mở ClaudeHop khi đăng nhập, và mở sẵn nó ở khay hệ thống. ClaudeHop chưa được ký mã, nên Microsoft Defender SmartScreen có thể hiện "Windows protected your PC": bấm **More info**, rồi **Run anyway**.

Nếu muốn cài từ file zip, tải `ClaudeHop-<version>-windows-x64.zip` từ [Releases](https://github.com/AINNATE/ClaudeHop/releases). ClaudeHop chưa được ký mã (code signing), nên hãy bỏ chặn file zip trước khi giải nén, nếu không Microsoft Defender SmartScreen sẽ chặn app với thông báo "Windows protected your PC": bấm chuột phải vào file zip, chọn **Properties**, đánh dấu **Unblock** rồi bấm **OK**. Trong PowerShell có thể chạy `Unblock-File .\ClaudeHop-<version>-windows-x64.zip` thay cho các bước đó.

Giải nén rồi chạy lệnh sau trong PowerShell, ở thư mục vừa giải nén:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -LaunchAtLogin
```

Lệnh này cài vào `%LOCALAPPDATA%\Programs\ClaudeHop`, tạo shortcut trong Start Menu rồi mở tray, không cần quyền admin. `-LaunchAtLogin` mở tray mỗi khi bạn đăng nhập Windows, `-AddToPath` thêm `claudehop` vào `PATH`.

Nếu SmartScreen vẫn hiện "Windows protected your PC", bấm **More info** rồi **Run anyway**. Nếu Smart App Control đang bật, Windows có thể chặn các app chưa ký như ClaudeHop mà không cho lựa chọn này.

Gỡ cài đặt:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\ClaudeHop\uninstall.ps1"
```

Tài khoản đã lưu vẫn được giữ, trừ khi bạn thêm `-RemoveData`.

Build từ mã nguồn: chạy `powershell -ExecutionPolicy Bypass -File scripts\windows\build.ps1`. File zip nằm trong `build\windows\`.

## Sử dụng

### Bắt đầu nhanh

1. Mở Claude Desktop và đăng nhập tài khoản thứ nhất.
2. Trên menu ClaudeHop, chọn **Lưu tài khoản hiện tại…** (*Save Current Account…*) và đặt tên, ví dụ "Cá nhân".
3. Chọn **Thêm tài khoản…** (*Add Account…*). Claude mở lại ở màn hình đăng nhập. Đăng nhập tài khoản thứ hai rồi lưu như bước 2.
4. Từ giờ, bấm tên một tài khoản để chuyển sang tài khoản đó.

Tài khoản được lưu đầu tiên sẽ là **master**.

### Quản lý tài khoản và đồng bộ

Trên macOS và Windows, mở **Quản lý tài khoản…** (*Manage Accounts…*, ⌘, trên macOS). Mỗi tài khoản có một dòng, gồm cột chọn master và ba ô đồng bộ. Trên Linux, menu ở khay có các lựa chọn tương tự trong **Tài khoản master** (*Master Account*) và **Mỗi tài khoản đồng bộ gì** (*What Each Account Syncs*).

| Mục | Ý nghĩa |
|---|---|
| **Session** (*Sessions*) | Dùng chung session Claude Code và Cowork với master. |
| **Section** (*Sections*) | Nhận section sidebar từ master. Chỉnh sửa section ở tài khoản này cũng được gộp ngược về master. |
| **Cài đặt** (*Settings*) | Nhận cài đặt Claude từ master. Thay đổi bạn tự làm trên tài khoản này vẫn được giữ, trừ khi master cũng đổi đúng mục đó. |

Ví dụ: một tài khoản đồng bộ cả ba mục, còn tài khoản khác chỉ dùng chung session và giữ sidebar riêng. Thay đổi có hiệu lực từ lần đổi tài khoản kế tiếp. Trong cửa sổ này bạn cũng có thể đổi tên, xoá và sắp xếp lại tài khoản (kéo thả dòng trên macOS, dùng nút ↑ và ↓ trên Windows), và **Dừng đồng bộ session…** (*Stop Session Sync…*) để tách hẳn các tài khoản. Trên Linux, dùng `claudehop rename` và `claudehop delete` cho các việc này.

### Dòng lệnh

```bash
claudehop list                     # danh sách tài khoản đã lưu
claudehop switch "Công ty"         # đổi tài khoản (theo tên, số thứ tự hoặc đầu UUID)
claudehop save "Cá nhân"           # lưu tài khoản đang đăng nhập
claudehop master "Cá nhân"         # chọn master
claudehop sync-options "Công ty" --sidebar off
claudehop status                   # tài khoản đang đăng nhập, master và thư mục dữ liệu
claudehop update                   # cài bản mới (hỏi trước); --check chỉ kiểm tra
claudehop help                     # toàn bộ lệnh và tuỳ chọn
```

Thêm `--json` để có kết quả dạng máy đọc được (`list`, `status`, `sync-options`, `update`).

Gói Linux và Windows có sẵn `claudehop`. Gói macOS chỉ có app trên thanh menu; muốn dùng dòng lệnh trên macOS, hãy build từ thư mục mã nguồn rồi đặt vào `PATH`:

```bash
swift build -c release --product claudehop-cli
cp .build/release/claudehop-cli /usr/local/bin/   # hoặc thư mục bất kỳ trong PATH
```

Trên macOS, lệnh có tên `claudehop-cli` để không trùng với app trên ổ đĩa không phân biệt hoa thường.

### Ngôn ngữ

Trên macOS và Windows, chọn trong **Cài đặt ▸ Ngôn ngữ** (*Settings ▸ Language*):

- **Theo hệ thống** (*System Default*, mặc định): dùng ngôn ngữ hệ thống nếu ClaudeHop hỗ trợ, nếu không thì dùng tiếng Anh. Trên Windows, theo ngôn ngữ hiển thị của Windows.
- **English** hoặc **Tiếng Việt**: dùng cố định ngôn ngữ đó.

Trên Windows, tray và lệnh `claudehop` dùng chung lựa chọn này (lưu trong `%LOCALAPPDATA%\ClaudeHop.plist`). Trên Linux, tray và lệnh luôn theo `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` và `LANG`.

### Cập nhật

Bản phát hành do GitHub Actions build từ tag version, không build trên máy ai cả. Mỗi bản có một gói cho từng nền tảng, gói nào cũng kèm chữ ký Ed25519 (`<gói>.sig`):

| Nền tảng | Gói |
|---|---|
| macOS (Apple silicon và Intel) | `ClaudeHop-<version>-macos.zip` |
| Linux (x86_64) | `ClaudeHop-<version>-linux-x86_64.tar.gz` |
| Windows (x64) | `ClaudeHop-<version>-windows-x64.zip` |

App trên thanh menu (macOS) và trên khay hệ thống (Linux, Windows) kiểm tra [GitHub Releases](https://github.com/AINNATE/ClaudeHop/releases) mỗi ngày một lần. Trên macOS và Windows, tắt việc này bằng **Cài đặt ▸ Tự kiểm tra cập nhật** (*Settings ▸ Check for Updates Automatically*); tray trên Linux hiện chưa có công tắc này. Bạn cũng có thể chọn **Kiểm tra cập nhật…** (*Check for Updates…*) hoặc chạy `claudehop update --check`. Khi có bản mới, ClaudeHop báo cho bạn và chỉ cài khi bạn đồng ý. `claudehop update` cũng hỏi trước khi cài; thêm `--yes` để bỏ qua câu hỏi.

Một bản cập nhật chỉ được cài khi qua đủ các điều kiện:

- chữ ký khớp với khoá công khai nhúng trong bản ClaudeHop bạn đang dùng;
- đúng version đã báo và mới hơn bản đang chạy;
- trên macOS: bundle id đúng của ClaudeHop và `codesign --verify` cho thấy bundle còn nguyên vẹn.

Bản cập nhật thay cả thư mục cài: `ClaudeHop.app` trên macOS, `~/.local/lib/claudehop` trên Linux, `%LOCALAPPDATA%\Programs\ClaudeHop` trên Windows. Trên Windows, tray thoát, một script PowerShell nhỏ đổi thư mục khi file không còn bị giữ, rồi mở lại tray. Bản chạy từ mã nguồn (`.build/`) không tự cập nhật.

ClaudeHop tải bản phát hành mà không đăng nhập GitHub, nên repository phải ở chế độ public thì mới cập nhật được.

## Cách hoạt động

Claude Desktop lưu toàn bộ dữ liệu trong một thư mục. Trong đó chỉ một phần nhỏ là trạng thái đăng nhập:

| Hoán đổi theo tài khoản | Dùng chung |
|---|---|
| `Cookies`, `Local Storage`, `Session Storage`, `IndexedDB`, `WebStorage` | Session (`claude-code-sessions/`, `local-agent-mode-sessions/`) |
| Token OAuth và `lastKnownAccountUuid` trong `config.json` | MCP servers (`claude_desktop_config.json`), extension, các thiết lập còn lại |

Khi đổi tài khoản, ClaudeHop làm theo thứ tự:

1. Thoát Claude.
2. Lưu đăng nhập hiện tại, kể cả token vừa được làm mới.
3. Nạp đăng nhập của tài khoản đích.
4. Đồng bộ với master theo các mục đã chọn của tài khoản đó.
5. Mở lại Claude.

Trên Windows, đóng cửa sổ Claude Desktop chỉ ẩn nó xuống khay hệ thống, nên ClaudeHop yêu cầu Claude đóng như khi Windows đăng xuất. Nếu Claude không chịu đóng, ClaudeHop hỏi trước khi buộc thoát.

Cách đồng bộ từng mục:

- **Session**: được chép qua lại giữa master và từng tài khoản. Cùng một file mà khác nhau thì bản sửa sau cùng được giữ.
- **Section** và **cài đặt**: nằm trong Local Storage. ClaudeHop gộp ba chiều dựa trên bản đã áp dụng lần trước. Các khoá định danh, cache, analytics và dữ liệu xác thực không bao giờ được chép.

Token đã lưu vẫn được mã hoá bằng kho khoá của hệ điều hành (Keychain, libsecret hoặc DPAPI), nên đăng nhập đã lưu chỉ dùng được trên đúng máy đã tạo ra nó.

| | Dữ liệu Claude | Dữ liệu ClaudeHop |
|---|---|---|
| macOS | `~/Library/Application Support/Claude` | `~/Library/Application Support/ClaudeHop` |
| Linux | `~/.config/Claude` | `~/.config/ClaudeHop` |
| Windows | `%APPDATA%\Claude` | `%APPDATA%\ClaudeHop` |

Trên Linux, cả hai thư mục theo `$XDG_CONFIG_HOME` nếu biến này được đặt. Trên Windows, nếu Claude Desktop được cài dạng gói MSIX và `%APPDATA%\Claude` không có dữ liệu, ClaudeHop dùng `%LOCALAPPDATA%\Packages\Claude_…\LocalCache\Roaming\Claude`.

Thư mục ClaudeHop chứa đăng nhập đã lưu và các bản sao lưu (`session-backups/`, `settings-backups/`, `sidebar-history/`). Mục **Mở thư mục dữ liệu** (*Show Data Folder*) trong menu mở thư mục này, và `claudehop status` in ra cả hai thư mục.

| Biến môi trường | Tác dụng |
|---|---|
| `CLAUDEHOP_CLAUDE_DATA_DIR` | Dùng thư mục này làm thư mục dữ liệu của Claude Desktop (cho test hoặc bản cài lạ). |
| `CLAUDEHOP_DATA_DIR` | Lưu dữ liệu của ClaudeHop vào thư mục này. |
| `CLAUDEHOP_CLAUDE_COMMAND` | Linux: lệnh mở Claude Desktop. Windows: đường dẫn đầy đủ tới file `.exe` của Claude. |

## Lưu ý

- **Đổi tài khoản sẽ khởi động lại Claude Desktop.** Các tác vụ đang chạy dở bị dừng như khi bạn tự thoát app. Lịch sử session vẫn còn nguyên.
- Session chỉ được đồng bộ lúc đổi tài khoản, nên session mới tạo ở tài khoản này sẽ xuất hiện ở tài khoản kia từ lần đổi kế tiếp.
- ClaudeHop bỏ qua các instance Claude chạy với `--user-data-dir` riêng.
- ClaudeHop dựa vào cách lưu trữ nội bộ của Claude Desktop, vốn có thể thay đổi giữa các phiên bản. Nếu đổi tài khoản không còn hoạt động đúng sau một bản cập nhật của Claude, hãy [báo lỗi](https://github.com/AINNATE/ClaudeHop/issues).

## Câu hỏi thường gặp

**Có dùng được hai tài khoản Claude trong Claude Desktop không?**
Bản thân Claude Desktop mỗi lúc chỉ đăng nhập một tài khoản. ClaudeHop lưu đăng nhập của từng tài khoản và chuyển giữa chúng bằng một cú bấm, nên bạn không phải đăng xuất rồi đăng nhập lại.

**Session Claude Code có theo mình khi đổi tài khoản không?**
Có, nếu bạn bật đồng bộ **Session** cho tài khoản đó. Session Claude Code và Cowork được dùng chung với tài khoản master, nên lịch sử vẫn còn sau khi đổi.

**Đăng nhập của mình được lưu ở đâu?**
Chỉ trên máy của bạn, được mã hoá bằng kho khoá của hệ điều hành (Keychain, libsecret hoặc DPAPI). ClaudeHop không gửi gì lên máy chủ nào; app chỉ tải bản cập nhật của chính nó từ GitHub Releases.

**Có chạy với Claude Desktop trên Linux không?**
Có. ClaudeHop chạy với bản Claude Desktop chính thức cho Linux của Anthropic (beta) và với các bản do cộng đồng đóng gói lưu dữ liệu tại `~/.config/Claude`, ví dụ [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian).

## Phát triển

```bash
swift build
./scripts/test.sh          # chạy test trên thư mục Claude giả
```

Test không bao giờ đụng vào dữ liệu Claude thật của bạn.

Trên Windows, chạy `scripts\windows\test.ps1`, rồi `smoke-test.ps1` (CLI) và `tray-test.ps1` (tray) bằng `powershell -ExecutionPolicy Bypass -File`. Các script này dùng thư mục Claude giả và một Claude Desktop giả. Chạy tray test trong phiên đăng nhập desktop thật, không qua SSH: cửa sổ mở từ SSH không bao giờ hiện ra.

| Thư mục | Nội dung |
|---|---|
| `Sources/ClaudeHopCore/` | Phần lõi không phụ thuộc nền tảng (chỉ Foundation): đăng nhập đã lưu, đồng bộ, đổi tài khoản |
| `Sources/ClaudeHopCLI/`, `Sources/ClaudeHopCommand/` | Công cụ dòng lệnh `claudehop` |
| `Sources/ClaudeHop/` | App menu bar macOS |
| `linux/` | App khay hệ thống cho Linux (script cài đặt nằm trong `scripts/`) |
| `Sources/ClaudeHopWindows/`, `Sources/ClaudeHopTray/`, `scripts/windows/` | Windows: thoát / mở Claude, app khay hệ thống, script build, cài đặt và test |
| `Tests/` | Unit test và test tích hợp |

Việc thoát và mở Claude là phần riêng của từng nền tảng, nằm sau protocol `ClaudeAppController`. Chuỗi hiển thị cho người dùng đi qua `L("<English text>")`. Bản dịch nằm trong `Resources/<lang>.lproj/Localizable.strings`, và test sẽ fail khi thiếu bản dịch tiếng Việt.

### Phát hành

```bash
./scripts/release.sh 1.2.0 notes.md   # đặt version, chạy test, commit và tạo tag v1.2.0
git push origin HEAD v1.2.0           # chạy workflow phát hành
```

Trước đó, chuyển các mục dưới "Unreleased" trong [CHANGELOG.md](CHANGELOG.md) sang version mới; phần đó dùng làm `notes.md` rất hợp. `release.sh` không build và không push gì. Khi tag được push, `.github/workflows/release.yml` build ba gói, ký từng gói bằng secret `UPDATE_SIGNING_KEY` và tạo GitHub Release, lấy nội dung tag làm ghi chú phát hành. Chạy workflow bằng tay (**Actions ▸ Release ▸ Run workflow**) là chạy thử: build các gói, ký bằng một khoá dùng một lần (không bao giờ là khoá thật, chỉ run của tag mới nhận khoá thật), upload thành artifact và không tạo release.

Khoá ký chỉ tạo một lần bằng `scripts/update-signing-key.sh generate` (cần OpenSSL 3; trên macOS: `brew install openssl@3`). Script ghi khoá công khai vào `Resources/UpdatePublicKey.txt` (được nhúng vào mọi gói) và in lệnh lưu khoá bí mật thành secret. Hãy giữ bản sao khoá bí mật cẩn thận: nếu mất khoá, các bản đã cài sẽ không xác thực được và không nhận được cập nhật nữa.

## Đóng góp

Mọi đóng góp đều được hoan nghênh. Vui lòng đọc [CONTRIBUTING.md](CONTRIBUTING.md) trước khi mở pull request. Mọi người tham gia đều cần tuân theo [Quy tắc ứng xử](CODE_OF_CONDUCT.md). Lỗi bảo mật xin báo riêng theo [SECURITY.md](SECURITY.md), đừng mở issue công khai. Thay đổi của từng bản phát hành được ghi trong [CHANGELOG.md](CHANGELOG.md).

## Giấy phép

Copyright 2026 Xuan Linh Nguyen.

ClaudeHop được phát hành theo [Apache License, Version 2.0](LICENSE). Xem [NOTICE](NOTICE) về ghi công. Khi đóng góp, bạn đồng ý cho phần đóng góp của mình được cấp phép theo cùng điều khoản.
