# ClaudeHop

[![CI](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml/badge.svg)](https://github.com/AINNATE/ClaudeHop/actions/workflows/ci.yml)

[English](README.md) · Tiếng Việt

<p align="center"><img src="docs/demo-switch-vi.gif" width="720" alt="Demo ClaudeHop: bấm Cá nhân trên thanh menu, Claude Desktop chuyển từ tài khoản Công ty và các session vẫn còn nguyên"></p>

Chuyển nhanh giữa nhiều tài khoản **Claude Desktop** chỉ bằng một cú bấm, vẫn giữ chung session, section sidebar và cài đặt giữa các tài khoản.

Hỗ trợ **macOS** (app trên thanh menu), **Linux** và **Windows** (CLI `claudehop` + icon trên khay hệ thống).

[**Tải về cho macOS, Windows hoặc Linux**](https://github.com/AINNATE/ClaudeHop/releases/latest)

> ClaudeHop là dự án độc lập, không liên kết và không được Anthropic bảo trợ. "Claude" là nhãn hiệu của Anthropic.

## Tính năng

- **Đổi tài khoản tức thì**: ClaudeHop thoát Claude Desktop, nạp đăng nhập của tài khoản đích, rồi mở lại Claude. Bạn không phải đăng xuất hay đăng nhập lại.
- **Đồng bộ theo tài khoản master**: các tài khoản khác dùng chung session Claude Code / Cowork, section sidebar và cài đặt Claude (chế độ quyền, auto mode, editor ưa thích…) với master. Mỗi tài khoản chọn riêng mục nào được đồng bộ.
- **An toàn dữ liệu**: dữ liệu bị thay thế khi đồng bộ được sao lưu trước, và việc xoá session được tôn trọng.
- **Giao diện tiếng Anh và tiếng Việt**: mặc định theo ngôn ngữ hệ thống.
- **Tự cập nhật** trên macOS, Linux và Windows từ bản phát hành do GitHub Actions build; bản cập nhật được kiểm chữ ký trước khi cài.

## Cài đặt

### macOS

Yêu cầu macOS 13 trở lên và Xcode Command Line Tools.

```bash
./scripts/build-app.sh --install
```

Lệnh này build app, cài vào `/Applications/ClaudeHop.app` rồi mở app.

### Linux

Anthropic chưa phát hành Claude Desktop cho Linux. ClaudeHop chạy với các bản đóng gói cộng đồng, ví dụ [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian), vốn lưu dữ liệu tại `~/.config/Claude`.

Tải `ClaudeHop-<version>-linux-x86_64.tar.gz` từ [Releases](https://github.com/AINNATE/ClaudeHop/releases), rồi:

```bash
tar -xzf ClaudeHop-*-linux-x86_64.tar.gz
./ClaudeHop-*-linux-x86_64/install.sh --autostart
```

Gói release dành cho Linux x86_64 và cần `libcurl4` (hầu hết bản phân phối đã có sẵn).

Hoặc build từ mã nguồn (cần [Swift](https://www.swift.org/install/linux/)):

```bash
./scripts/install-linux.sh --autostart
```

Cả hai cách đều cài vào `~/.local`, không cần sudo.

Icon trên khay cần GTK, AppIndicator, và một panel hiển thị được StatusNotifier. Trên Debian, Ubuntu hoặc Kali:

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1
```

Gỡ cài đặt bằng `./scripts/install-linux.sh --uninstall`. Các tài khoản đã lưu vẫn được giữ lại.

### Windows

Tải `ClaudeHop-<version>-windows-x64.zip` từ [Releases](https://github.com/AINNATE/ClaudeHop/releases), giải nén, rồi chạy lệnh sau trong PowerShell ở thư mục đó:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -LaunchAtLogin
```

Lệnh này cài vào `%LOCALAPPDATA%\Programs\ClaudeHop` và tạo shortcut trong Start Menu, không cần quyền admin. Thêm `-AddToPath` để gọi được `claudehop` từ mọi nơi.

Gỡ cài đặt bằng `.\uninstall.ps1` trong thư mục cài. Tài khoản đã lưu vẫn được giữ, trừ khi bạn thêm `-RemoveData`.

Build từ mã nguồn: chạy `powershell -ExecutionPolicy Bypass -File scripts\windows\build.ps1`.

## Bắt đầu sử dụng

1. Mở Claude Desktop và đăng nhập tài khoản thứ nhất.
2. Trên menu ClaudeHop, chọn **Save Current Account…** và đặt tên, ví dụ "Cá nhân".
3. Chọn **Add Account…**. Claude mở lại ở màn hình đăng nhập. Đăng nhập tài khoản thứ hai rồi lưu như bước 2.
4. Từ giờ, bấm tên một tài khoản để chuyển sang tài khoản đó.

Tài khoản được lưu đầu tiên sẽ là **master**.

### Dòng lệnh

```bash
claudehop list                     # danh sách tài khoản
claudehop switch "Công ty"         # đổi tài khoản (theo tên, số thứ tự hoặc đầu UUID)
claudehop save "Cá nhân"           # lưu tài khoản đang đăng nhập
claudehop master "Cá nhân"         # chọn master
claudehop sync-options "Công ty" --sidebar off
claudehop update                   # cài bản mới (hỏi trước); --check chỉ kiểm tra
claudehop help                     # toàn bộ lệnh và tuỳ chọn
```

Trên macOS, lệnh có tên `claudehop-cli`.

## Quản lý tài khoản và đồng bộ

Mở **Manage Accounts…** (⌘, trên macOS). Mỗi tài khoản có một dòng, gồm cột chọn master và ba ô đồng bộ:

| Mục | Ý nghĩa |
|---|---|
| **Session** | Dùng chung session Claude Code và Cowork với master. |
| **Section** | Nhận section sidebar từ master. Chỉnh sửa section ở tài khoản này cũng được gộp ngược về master. |
| **Cài đặt** | Nhận cài đặt Claude từ master. Thay đổi bạn tự làm trên tài khoản này vẫn được giữ, trừ khi master cũng đổi đúng mục đó. |

Ví dụ: một tài khoản đồng bộ cả ba mục, còn tài khoản khác chỉ dùng chung session và giữ section riêng. Thay đổi có hiệu lực từ lần đổi tài khoản kế tiếp. Trong cửa sổ này bạn cũng có thể đổi tên, xoá, kéo thả để sắp xếp tài khoản, hoặc **Stop Session Sync…** để tách hẳn các tài khoản.

## Ngôn ngữ

Chọn trong **Settings ▸ Language**:

- **System Default** (mặc định): dùng ngôn ngữ hệ thống nếu ClaudeHop hỗ trợ ngôn ngữ đó, nếu không thì dùng tiếng Anh. Trên Linux, ngôn ngữ hệ thống lấy theo `LANGUAGE`, `LC_ALL`, `LC_MESSAGES` hoặc `LANG`. Trên Windows, theo ngôn ngữ hiển thị của Windows.
- **English** hoặc **Tiếng Việt**: dùng cố định ngôn ngữ đó.

Trên Windows, tray và lệnh `claudehop` dùng chung lựa chọn này (lưu trong `%LOCALAPPDATA%\ClaudeHop.plist`).

Đổi ngôn ngữ có hiệu lực ngay, không cần mở lại app.

## Cập nhật

Bản phát hành do GitHub Actions build từ tag version, không build trên máy ai cả. Mỗi bản có một gói cho từng nền tảng, gói nào cũng kèm chữ ký Ed25519 (`<gói>.sig`):

| Nền tảng | Gói |
|---|---|
| macOS (Apple silicon và Intel) | `ClaudeHop-<version>-macos.zip` |
| Linux (x86_64) | `ClaudeHop-<version>-linux-x86_64.tar.gz` |
| Windows (x64) | `ClaudeHop-<version>-windows-x64.zip` |

App trên thanh menu (macOS) và trên khay hệ thống (Linux, Windows) kiểm tra [GitHub Releases](https://github.com/AINNATE/ClaudeHop/releases) mỗi ngày một lần; tắt bằng mục **Tự kiểm tra cập nhật**. Bạn cũng có thể chọn **Kiểm tra cập nhật…** hoặc chạy `claudehop update --check`. Khi có bản mới, ClaudeHop báo cho bạn và chỉ cài khi bạn đồng ý. `claudehop update` cũng hỏi trước khi cài; thêm `--yes` để bỏ qua câu hỏi.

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
4. Đồng bộ với master theo các mục đã chọn.
5. Mở lại Claude.

Trên Windows, đóng cửa sổ Claude Desktop chỉ ẩn nó xuống khay hệ thống, nên ClaudeHop đóng Claude như khi Windows đăng xuất. Nếu Claude không chịu đóng, ClaudeHop hỏi trước khi buộc thoát.

Cách đồng bộ từng mục:

- **Session**: các thư mục session được chép qua lại giữa master và từng tài khoản. Cùng một file thì bản sửa sau cùng được giữ.
- **Section** và **Cài đặt**: nằm trong Local Storage. ClaudeHop gộp ba chiều dựa trên bản đã chép lần trước. Các khoá định danh, cache, analytics và dữ liệu xác thực không bao giờ được chép.

Token vẫn ở dạng đã mã hoá bằng khoá của hệ điều hành (Keychain, libsecret hoặc DPAPI). Vì vậy snapshot đăng nhập chỉ dùng được trên đúng máy đã tạo ra nó.

| | Dữ liệu Claude | Dữ liệu ClaudeHop |
|---|---|---|
| macOS | `~/Library/Application Support/Claude` | `~/Library/Application Support/ClaudeHop` |
| Linux | `~/.config/Claude` | `~/.config/ClaudeHop` |
| Windows | `%APPDATA%\Claude` | `%APPDATA%\ClaudeHop` |

Thư mục dữ liệu của ClaudeHop chứa snapshot đăng nhập và các bản sao lưu: `session-backups/`, `settings-backups/`, `sidebar-history/`.

## Lưu ý

- **Đổi tài khoản sẽ khởi động lại Claude Desktop.** Các tác vụ đang chạy dở bị dừng như khi bạn tự thoát app. Lịch sử session vẫn còn nguyên.
- Session chỉ được đồng bộ vào lúc đổi tài khoản, nên session mới tạo ở tài khoản này sẽ xuất hiện ở tài khoản kia từ lần đổi kế tiếp.
- ClaudeHop bỏ qua các instance Claude chạy với `--user-data-dir` riêng.
- ClaudeHop dựa vào cách lưu trữ nội bộ của Claude Desktop, vốn có thể thay đổi giữa các phiên bản. Nếu đổi tài khoản không còn hoạt động đúng sau một bản cập nhật của Claude, hãy báo lỗi trên [Issues](https://github.com/AINNATE/ClaudeHop/issues).

## Đóng góp

Mọi đóng góp đều được hoan nghênh. Vui lòng đọc [CONTRIBUTING.md](CONTRIBUTING.md) trước khi mở pull request. Lỗi bảo mật xin báo riêng theo [SECURITY.md](SECURITY.md), đừng mở issue công khai.

## Phát triển

```bash
swift build
./scripts/test.sh        # chạy test trên thư mục Claude giả, không đụng dữ liệu thật
```

| Thư mục | Nội dung |
|---|---|
| `Sources/ClaudeHopCore/` | Logic dùng chung, chỉ cần Foundation: snapshot đăng nhập, đồng bộ, đổi tài khoản |
| `Sources/ClaudeHopCLI/`, `Sources/ClaudeHopCommand/` | CLI `claudehop` |
| `Sources/ClaudeHop/` | App menu bar macOS |
| `linux/` | Tray và script cài đặt cho Linux |
| `Sources/ClaudeHopWindows/`, `Sources/ClaudeHopTray/`, `scripts/windows/` | Windows: thoát / mở Claude, tray, script build, cài đặt và test |
| `Tests/` | Unit test và test tích hợp |

Việc thoát và mở Claude là phần riêng của từng nền tảng, triển khai qua protocol `ClaudeAppController`. Chuỗi hiển thị đi qua `L("<English>")`, bản dịch nằm trong `Resources/vi.lproj/Localizable.strings`.

Phát hành một bản mới:

```bash
./scripts/release.sh 1.2.0 notes.md   # đặt version, chạy test, commit và tạo tag v1.2.0
git push origin HEAD v1.2.0           # chạy workflow phát hành
```

`release.sh` không build và không push gì. Khi tag được push, `.github/workflows/release.yml` build ba gói, ký từng gói bằng secret `UPDATE_SIGNING_KEY` và tạo GitHub Release, lấy nội dung tag làm ghi chú phát hành. Chạy workflow bằng tay (**Actions ▸ Release ▸ Run workflow**) là chạy thử: build và ký, upload các gói thành artifact, không tạo release.

Khoá ký chỉ tạo một lần bằng `scripts/update-signing-key.sh generate`: script ghi khoá công khai vào `Resources/UpdatePublicKey.txt` (được nhúng vào mọi gói) và in lệnh lưu khoá bí mật thành secret. Hãy giữ bản sao khoá bí mật cẩn thận: nếu mất khoá, các bản đã cài sẽ không xác thực được và không nhận được cập nhật nữa.

## Giấy phép

Copyright 2026 Xuan Linh Nguyen.

ClaudeHop được phát hành theo [Apache License, Version 2.0](LICENSE). Xem [NOTICE](NOTICE) về ghi công. Khi đóng góp, bạn đồng ý cho phần đóng góp của mình được cấp phép theo cùng điều khoản.
