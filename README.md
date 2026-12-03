# ClaudeHop

App nhỏ trên thanh menu macOS để đổi nhanh giữa nhiều tài khoản **Claude Desktop**. Session, cài đặt và MCP vẫn dùng chung, không bị tách ra. Có bản Linux (CLI `claudehop` + icon khay), xem mục [Linux](#linux).

> ClaudeHop là dự án cá nhân, không liên kết và không được Anthropic bảo trợ. "Claude" là nhãn hiệu của Anthropic.
>
> Trước đây app tên là **MultiClaude**. Lần mở đầu tiên, ClaudeHop tự chuyển `~/Library/Application Support/MultiClaude/` sang `…/ClaudeHop/` và chép các tuỳ chọn cũ; "Mở cùng máy" cần bật lại trong menu Settings.

## Cách hoạt động

Claude Desktop lưu mọi thứ trong `~/Library/Application Support/Claude/`. Trong đó chỉ một phần nhỏ là **trạng thái đăng nhập**:

| Hoán đổi theo tài khoản | Dùng chung (không đụng tới) |
|---|---|
| `Cookies` (`sessionKey` của claude.ai) | `claude-code-sessions/<accountUuid>/…`, `local-agent-mode-sessions/…` |
| `Local Storage`, `Session Storage`, `IndexedDB`, `WebStorage` | `claude_desktop_config.json` (MCP servers), extensions, plugin |
| `config.json` → `oauth:tokenCache`, `oauth:tokenCacheV2`, `lastKnownAccountUuid` | Các key còn lại của `config.json`, worktree, side-session notes… |

Claude đã tự chia session theo `accountUuid`, nên khi đổi tài khoản mỗi tài khoản thấy lại đúng session của mình. Session của tài khoản kia vẫn nằm nguyên trên đĩa.

Mỗi lần đổi tài khoản, app làm theo thứ tự:

1. Thoát Claude như ⌘Q, rồi chờ mọi process tắt hẳn.
2. Lưu lại đăng nhập của tài khoản hiện tại. Nhờ vậy token vừa được refresh luôn được cập nhật vào snapshot. Tài khoản chưa có tên sẽ được lưu tự động dưới tên "Tài khoản xxxx".
3. Chép đăng nhập của tài khoản đích vào, rồi xoá `config.json.journal` để Claude không ghi đè bằng journal cũ.
4. Mở lại Claude.

Snapshot nằm trong `~/Library/Application Support/ClaudeHop/` (quyền 700). Token trong đó vẫn ở dạng Claude đã mã hoá bằng khoá Keychain "Claude Safe Storage". Vì vậy snapshot chỉ dùng được trên đúng máy này.

## Cài đặt

```bash
./scripts/build-app.sh --install
```

Lệnh này build, ký ad-hoc, chép vào `/Applications/ClaudeHop.app` rồi mở app. Bỏ `--install` nếu chỉ muốn build ra `build/ClaudeHop.app`.

## Sử dụng

1. Mở Claude Desktop bản thường (không phải "Claude Work"), đăng nhập tài khoản thứ nhất.
2. Trên menu ClaudeHop, chọn **Save Current Account…** và đặt tên, ví dụ "Cá nhân".
3. Chọn **Add Account…**. Claude khởi động lại ở màn hình đăng nhập. Đăng nhập tài khoản thứ hai, rồi chọn **Save Current Account…** và đặt tên, ví dụ "Công ty".
4. Từ giờ, bấm tên tài khoản trong menu để đổi.

Các chức năng khác:
- **Manage Accounts…** (⌘,): cửa sổ quản lý tài khoản, mỗi tài khoản một dòng:
  - **Master**: tài khoản làm nguồn đồng bộ (tài khoản đầu tiên được lưu mặc định là master, danh sách trên menu ghi "(master)" cạnh tên).
  - Ba ô đánh dấu cho từng tài khoản phụ, mặc định bật hết:
    - **Session**: dùng chung session Claude Code / Cowork với master.
    - **Section**: nhận section sidebar từ master và gộp chỉnh sửa section về master.
    - **Cài đặt**: nhận cài đặt Claude từ master (xem mục "Cài đặt Claude").
    Ví dụ một tài khoản đồng bộ đủ cả ba, một tài khoản chỉ dùng chung session mà giữ section riêng. Thay đổi có hiệu lực từ lần đổi tài khoản kế tiếp.
  - **Đổi tên…** (hoặc bấm đúp), **Xoá…**, kéo thả dòng để đổi thứ tự hiển thị trên menu (chỉ là thứ tự, không ảnh hưởng đồng bộ).
  - **Stop Session Sync…**: bỏ master, tách các tài khoản ra lại.
- **Settings** (Cài đặt), gom các tuỳ chọn của riêng máy này:
  - **Language**: **System Default** / **English** / **Tiếng Việt** (xem mục "Ngôn ngữ").
  - **Show Account Name in Menu Bar**: tắt để thanh menu chỉ hiện icon, đỡ chiếm chỗ. Tên tài khoản vẫn hiện khi rê chuột vào icon và ở dòng đầu menu.
  - **Launch at Login**: tự mở ClaudeHop khi đăng nhập máy.
  - **Check for Updates Automatically** / **Check for Updates…**: xem mục "Cập nhật" bên dưới.
  - **Show Data Folder**: mở `~/Library/Application Support/ClaudeHop/`.
- **About ClaudeHop**: version và tác giả.

## Ngôn ngữ

Giao diện có tiếng Anh và tiếng Việt. Chọn trong **Settings ▸ Language**:

- **System Default** (mặc định): dùng ngôn ngữ đầu tiên mà ClaudeHop hỗ trợ trong danh sách ngôn ngữ ưu tiên của hệ thống; không có ngôn ngữ nào hỗ trợ thì dùng tiếng Anh. Ví dụ danh sách "Français, Tiếng Việt, English" cho ra tiếng Việt.
  - macOS: System Settings → General → Language & Region → Preferred Languages.
  - Linux: biến môi trường như gettext: `LANGUAGE` (danh sách, ví dụ `fr:vi`), rồi `LC_ALL`, `LC_MESSAGES`, `LANG` (ví dụ `LANG=vi_VN.UTF-8`).
  - Windows: ngôn ngữ hiển thị của người dùng trong Windows (sau các biến môi trường trên nếu có đặt).
- **English** / **Tiếng Việt**: dùng cố định ngôn ngữ đó, bất kể ngôn ngữ hệ thống.

Đổi lựa chọn có hiệu lực ngay, không cần mở lại app. Lựa chọn lưu riêng từng máy (key `appLanguage` trong UserDefaults: `system`, `en` hoặc `vi`); ai đã chọn English/Tiếng Việt ở bản trước thì giữ nguyên lựa chọn đó. Trên Windows, tray có cùng menu Settings ▸ Language; lựa chọn lưu ở `%LOCALAPPDATA%\ClaudeHop.plist` và CLI `claudehop` cũng theo lựa chọn đó. Bản Linux (CLI, tray) chưa có chỗ chọn ngôn ngữ nên luôn theo hệ thống.

Chuỗi hiển thị đi qua `L("<bản tiếng Anh>")`; bản dịch nằm trong `Resources/vi.lproj/Localizable.strings` (key là bản tiếng Anh). Test `LocalizationTests` báo lỗi nếu một `L("…")` chưa có bản tiếng Việt, file dịch có key thừa, hoặc bản dịch làm sai placeholder (`%@`, `%d`).

## Đồng bộ session theo master

Session nằm ở `claude-code-sessions/<accountUuid>/<orgUuid>/` và `local-agent-mode-sessions/<accountUuid>/<orgUuid>/`. File session không ghi ID tài khoản, nên chỉ cần các thư mục org có cùng nội dung. Mỗi lần đổi tài khoản (lúc Claude đã thoát), ClaudeHop:

1. Lấy thư mục org chính của master (thư mục thật có nhiều mục nhất).
2. Chép mọi thư mục org của các tài khoản khác vào đó, rồi chép kết quả ra lại từng thư mục. Cùng một file thì bản sửa sau cùng (mtime) thắng. File của master bị thay được giữ trong `~/Library/Application Support/ClaudeHop/session-backups/<thời điểm>/`.
3. Tôn trọng việc xoá: Claude xoá session bằng cách ghi `deleted_<id>` rồi xoá `local_<id>.json`, nên `local_<id>.json` nào đã có tombstone sẽ bị bỏ (bản ở master được giữ trong backup).
4. Org mới mà Claude tạo cho tài khoản phụ (vd lần đăng nhập đầu) được đồng bộ ở lần đổi kế tiếp.

**Không dùng symlink.** Bản trước thay thư mục org của tài khoản phụ bằng symlink trỏ vào master. Claude Desktop 18.x mở thư mục session bằng safe-fs và từ chối đi qua symlink (`ENOTDIR`, `ERR_SAFE_FS_SYMLINK` trong `~/Library/Logs/Claude/main.log`): mọi lần lưu session của tài khoản phụ thất bại âm thầm, session mới chỉ nằm trong bộ nhớ và mất metadata khi Claude thoát (transcript trong `~/.claude/projects/` vẫn còn). Lần đồng bộ đầu tiên của bản mới tự đổi các symlink cũ thành thư mục thật. Vì đồng bộ chỉ chạy lúc đổi tài khoản, session tạo trên tài khoản này chỉ hiện ở tài khoản kia sau lần đổi kế tiếp.

**Section trên sidebar** (tên, thứ tự, session nào thuộc section nào) không nằm cùng session mà nằm trong Local Storage (LevelDB) của web view, gắn theo scope `<accountUuid>/<orgUuid>` trong các key `dframe-store`, `LSS-persisted.dframe-group-scopes`, `LSS-persisted.dframe-code-sections`. Mỗi lần đổi tài khoản, lúc Claude đã thoát:

- vào tài khoản phụ (kể cả lúc **Save Current Account…** cho tài khoản vừa thêm, nên tài khoản mới có section ngay từ lần mở đầu tiên): phần sidebar của master được chép sang các scope của tài khoản đó (scope cuối cùng nó dùng và mọi org của nó), và bản đã chép được nhớ làm "base" trong `ClaudeHop/sidebar-base/<accountUuid>.json`;
- rời tài khoản phụ: so sidebar hiện tại với base. Nếu có thay đổi (tạo, sửa, xoá section, xếp session vào section), ClaudeHop gộp ba chiều vào master: phần chỉ bên phụ đổi thì lấy bên phụ, phần chỉ master đổi thì giữ master, cùng đổi thì lấy bản mới sửa ở tài khoản phụ. Bản sidebar của master trước khi gộp được giữ trong `ClaudeHop/sidebar-history/` (30 bản gần nhất);
- an toàn: không gộp nếu tài khoản phụ chưa từng nhận sidebar từ master; không bao giờ để master từ có section thành rỗng (nên xoá hết section trên tài khoản phụ sẽ không được chép về); không bao giờ chép một sidebar rỗng sang tài khoản khác.

`dframe-store` còn được Claude đồng bộ lên server theo từng tài khoản (`/api/claude_code/organizations/<org>/user_settings`), và lúc mở app bản server sẽ đè bản ở máy. Vì vậy mỗi lần chép, ClaudeHop đặt thêm `ccd-sync-pending:ccd/dframe-store = "1"`. Claude hiểu đây là chỉnh sửa ở máy chưa đẩy lên, nên giữ bản ở máy và tải nó lên server của tài khoản đó.

Ghi LevelDB được làm bằng cách nối một WriteBatch vào file `.log` hiện tại (xem `LevelDB.swift`); Claude sẽ replay nó ở lần mở sau.

Bỏ ô **Section** của một tài khoản thì ClaudeHop không chép section của tài khoản đó theo cả hai chiều, và xoá "base" đã nhớ của nó. Khi bật lại, chỉnh sửa section làm trong lúc tắt không bị gộp về master: tài khoản phụ nhận lại sidebar của master ở lần vào kế tiếp, rồi mới gộp như bình thường.

**Cài đặt Claude** (chế độ quyền / auto mode đã đồng ý, editor ưa thích, chế độ đã chọn theo thư mục, banner và hướng dẫn đã tắt…) nằm trong Local Storage, vốn được hoán đổi theo tài khoản; nhiều key còn gắn UUID tài khoản. Vì vậy mỗi lần vào tài khoản phụ (kể cả lần **Save Current Account…** đầu tiên), ClaudeHop chép mọi key của `claude.ai` trong snapshot của master sang Local Storage đang dùng, đổi UUID tài khoản/org của master thành của tài khoản đó. Chiều chép chỉ là master → phụ, nhưng có gộp ba chiều: ClaudeHop nhớ hash của bản đã chép lần trước trong `ClaudeHop/settings-base/<accountUuid>.json`, nên key nào bạn tự đổi trên tài khoản phụ mà master không đổi thì giữ bản của tài khoản phụ; key master vừa đổi thì lấy của master; key chỉ tài khoản phụ có thì giữ nguyên. Ngưỡng auto compact nằm trong `epitaxy-context-windows` (theo từng session) nên đi theo luôn. Không chép: thông tin đăng nhập, danh tính shell và chủ sở hữu đồng bộ (`shell:*`, `ccd-sync-*`, mang UUID tài khoản đang mở), quyền tạm của artifact, cache (nhánh/PR, code), mốc thời gian nội bộ, analytics, đồng ý điều khoản, bản nháp, sidebar (đã có cơ chế riêng) và key mang UUID của tài khoản khác. Bỏ ô **Cài đặt** của tài khoản thì không chép gì sang tài khoản đó. Local Storage trước khi chép được giữ trong `ClaudeHop/settings-backups/` (5 bản gần nhất mỗi tài khoản). Các cài đặt nằm trong `config.json` hay `claude_desktop_config.json` vốn đã dùng chung, không cần chép.

Bỏ ô **Session** của một tài khoản thì nó ra khỏi việc chép qua lại và giữ nguyên bản session đang có; bật lại thì lần đồng bộ kế tiếp gộp hai bên như bình thường (bản sửa sau cùng thắng).

**Stop Session Sync** ngừng chép qua lại; mỗi tài khoản giữ nguyên bản session hiện có (symlink cũ nếu còn được đổi thành bản sao thật). Đổi master thì lần đồng bộ sau lấy thư mục của master mới làm gốc, không mất session nào.

Lưu ý: các file cache cowork theo tài khoản (`cowork-*-cache.json`) cũng dùng chung theo master; Claude sẽ tự làm mới khi cần. Session chạy trên cloud vẫn thuộc về tài khoản tạo ra nó.

## Cập nhật

Làm theo cách của [VietTelex](https://github.com/ptrinh/VietTelex): ClaudeHop hỏi GitHub Releases (`releases/latest` của repo ghi trong `CHUpdateRepository`, `Resources/Info.plist`) mỗi ngày một lần khi bật **Check for Updates Automatically** (mặc định bật; lỗi mạng thì thử lại sau 6 giờ). Có bản mới thì báo bằng thông báo hệ thống, kèm mục **Update to x.y.z…** trên menu chính. App chỉ tải và cài khi bạn bấm **Update Now**, và không cài giữa lúc đang đổi tài khoản.

Trước khi cài, bản tải về phải qua đủ các bước sau, thiếu một bước là không cài:

1. File zip khớp chữ ký Ed25519 (`ClaudeHop-<version>.zip.sig`) với khoá công khai nhúng trong app (`CHUpdatePublicKey`). ClaudeHop ký ad-hoc, không có Developer ID, nên chữ ký này thay cho bước kiểm tra Developer ID của VietTelex.
2. Bundle id đúng `io.github.xuanlinh91.claudehop`, version đúng bản đã hỏi và mới hơn bản đang chạy.
3. `codesign --verify --deep --strict` cho thấy bundle còn nguyên vẹn.

Qua đủ thì app thay nguyên bundle đang chạy rồi tự mở lại. Bản build không có khoá công khai vẫn kiểm tra và báo bản mới, nhưng chỉ mở trang release để bạn tải bằng tay.

Phát hành một bản mới (cần `gh` đã đăng nhập, repo phải public):

```bash
./scripts/release.sh 1.2.0 notes.md
```

Lần chạy đầu, script tạo khoá ký: khoá bí mật lưu trong login Keychain ("ClaudeHop update signing key"), khoá công khai ghi vào `Resources/UpdatePublicKey.txt`. Mất khoá bí mật thì các bản đã cài không nhận bản mới nữa, phải cài lại bằng tay. Sau đó script đặt version, chạy test, build, nén `dist/ClaudeHop-<version>.zip`, ký, rồi `gh release create`.

## Linux

Anthropic chưa phát hành Claude Desktop cho Linux; ClaudeHop chạy với các bản cộng đồng đóng gói lại Claude Desktop bằng Electron (ví dụ [claude-desktop-debian](https://github.com/aaddrick/claude-desktop-debian), cài lệnh `claude-desktop` hoặc AppImage). Các bản này lưu dữ liệu ở `~/.config/Claude` (theo `XDG_CONFIG_HOME`), cùng bố cục như bản macOS, nên cơ chế hoán đổi đăng nhập và đồng bộ giống hệt. Token trong `config.json` được Claude mã hoá bằng khoá trong keyring (libsecret/KWallet), vì vậy snapshot cũng chỉ dùng được trên đúng máy đó.

Bản Linux gồm hai phần:

- **`claudehop`** (CLI, đủ chức năng): `list`, `status`, `switch <tài khoản>`, `save [tên]`, `add`, `rename`, `delete`, `master [<tài khoản>|--none]`, `sync-options <tài khoản> --sessions|--sidebar|--settings on|off`, `sync`. `<tài khoản>` là tên, số thứ tự trong `list` hoặc phần đầu UUID. Thêm `--json` để script đọc, `--no-launch` để không mở lại Claude, `--force` để buộc thoát Claude khi nó không chịu thoát. `claudehop help` liệt kê đủ.
- **`claudehop-tray`**: icon trên khay hệ thống (AppIndicator/StatusNotifier) với menu như bản macOS: đổi tài khoản, lưu/thêm tài khoản, chọn master, chọn mỗi tài khoản đồng bộ gì, đồng bộ ngay. Tray chỉ gọi lại `claudehop`.

Cài đặt (vào `~/.local`, không cần sudo; cần [Swift](https://www.swift.org/install/linux/) để build):

```bash
./scripts/install-linux.sh --autostart
```

Script build bản release (thư viện Swift nhúng tĩnh), chép vào `~/.local/lib/claudehop/`, tạo `~/.local/bin/claudehop` và `claudehop-tray`, thêm mục "ClaudeHop" vào menu ứng dụng; `--autostart` cho tray tự mở khi đăng nhập. Gỡ: `./scripts/install-linux.sh --uninstall` (tài khoản đã lưu vẫn còn trong `~/.config/ClaudeHop`).

Tray cần GTK và AppIndicator cho Python, cùng một panel hiện được icon StatusNotifier (XFCE: plugin "Status Notifier"; GNOME: extension AppIndicator). Trên Debian/Kali/Ubuntu:

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1
```

Chi tiết riêng của Linux:

- Thư mục dữ liệu của ClaudeHop: `${XDG_CONFIG_HOME:-~/.config}/ClaudeHop`.
- ClaudeHop tìm Claude Desktop trong `/proc` (process của chính bạn có `claude-desktop`, `Claude.AppImage` hay `.mount_Claude` trong lệnh chạy; không đụng tới `claude` của Claude Code), thoát nó bằng SIGTERM như khi chọn Quit, rồi mở lại bằng lệnh `claude-desktop` (hoặc dòng `Exec=` của file `.desktop` có chữ "claude"). Lệnh khác thì đặt `CLAUDEHOP_CLAUDE_COMMAND`, ví dụ `CLAUDEHOP_CLAUDE_COMMAND=~/Apps/Claude.AppImage`.
- Ngôn ngữ theo `LANGUAGE`/`LC_ALL`/`LC_MESSAGES`/`LANG` (ví dụ `LANG=vi_VN.UTF-8`), xem mục "Ngôn ngữ".
- Chạy thử không đụng dữ liệu thật: đặt `CLAUDEHOP_CLAUDE_DATA_DIR` và `CLAUDEHOP_DATA_DIR` sang thư mục khác; khi đó ClaudeHop chỉ thấy (và chỉ tắt) instance Claude mở bằng `--user-data-dir=<thư mục đó>`. `./scripts/linux-smoke-test.sh` chạy toàn bộ luồng như vậy với một "Claude" giả.

## Lưu ý

- **Đổi tài khoản sẽ khởi động lại Claude.** Các session Code/Cowork đang chạy dở sẽ bị dừng như khi bạn tự ⌘Q. Lịch sử session thì vẫn còn.
- Instance mở bằng `--user-data-dir` (như app "Claude Work") có dữ liệu riêng, nên ClaudeHop bỏ qua và không tắt nó. Khi đã dùng ClaudeHop thì không cần instance đó nữa. Nếu muốn mang session cũ của tài khoản Work sang, hãy thoát cả hai instance rồi chép `Claude-Work/claude-code-sessions/<uuid>` và `Claude-Work/local-agent-mode-sessions/<uuid>` vào thư mục `Claude/` tương ứng. Đây là việc tuỳ chọn, nên sao lưu trước.
- Cách lưu trữ ở trên là chi tiết nội bộ của Claude Desktop và có thể đổi theo phiên bản. Nếu sau một bản cập nhật mà đổi tài khoản không còn đúng, cần xem lại `ClaudeDesktop.authItems` và `authConfigKeys` trong `Sources/ClaudeHopCore/ClaudeDesktop.swift`.

## Windows

Bản Windows gồm `ClaudeHopTray.exe`: icon trên khay hệ thống (góc phải thanh taskbar), dùng chung toàn bộ logic với bản macOS (`ClaudeHopCore`). Bấm vào icon để mở menu: danh sách tài khoản (bấm để đổi), **Save Current Account…** / **Rename Current Account…**, **Add Account…**, **Manage Accounts…** (master + ô Sessions / Sections / Settings cho từng tài khoản, đổi tên, xoá, ↑ ↓ để đổi thứ tự), **Settings** (**Language** ▸ System Default / English / Tiếng Việt, **Launch at Login**, **Show Data Folder**), **About**, **Quit**.

Đường dẫn trên Windows:

| | |
|---|---|
| Dữ liệu Claude Desktop | `%APPDATA%\Claude`; bản cài MSIX (Microsoft Store / bộ cài mới) ghi vào `%LOCALAPPDATA%\Packages\Claude_<publisher>\LocalCache\Roaming\Claude`, ClaudeHop tự chọn thư mục có `config.json` |
| Claude Desktop đã cài | bản Squirrel: `%LOCALAPPDATA%\AnthropicClaude\app-<version>\claude.exe`; bản MSIX: mở qua `shell:AppsFolder\<family>!<app id>` |
| Dữ liệu ClaudeHop | `%APPDATA%\ClaudeHop` (snapshot đăng nhập, `profiles.json`, backup, nhật ký `claudehop.log`) |
| Chương trình | `%LOCALAPPDATA%\Programs\ClaudeHop` |

Thoát Claude: bấm nút đóng (`WM_CLOSE`) chỉ ẩn Claude Desktop xuống khay hệ thống, nên ClaudeHop đóng Claude như khi Windows đăng xuất hay trình cài đặt cập nhật app: gửi `WM_QUERYENDSESSION` rồi `WM_ENDSESSION` (`ENDSESSION_CLOSEAPP`) tới các cửa sổ của Claude. Claude lưu dữ liệu và thoát hẳn trong khoảng một giây. Nếu Claude từ chối hay vẫn chạy, ClaudeHop thử thêm `WM_CLOSE`, rồi hỏi có buộc thoát không (`TerminateProcess`) trước khi đổi tài khoản. Chỉ process `claude.exe` nằm trong thư mục cài của Claude Desktop được tính (không đụng `claude.exe` của Claude Code), và chỉ instance dùng đúng thư mục dữ liệu ClaudeHop đang quản lý (instance mở bằng `--user-data-dir` khác bị bỏ qua).

Token trong `config.json` được Claude mã hoá bằng DPAPI của tài khoản Windows, nên snapshot chỉ dùng được trên đúng máy và đúng user Windows đó.

### Cài đặt trên Windows

Tải `ClaudeHop-windows-x64.zip`, giải nén, rồi trong PowerShell ở thư mục đó:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -LaunchAtLogin
```

Lệnh chép vào `%LOCALAPPDATA%\Programs\ClaudeHop`, tạo shortcut trong Start Menu và mở tray (không cần quyền admin). `-LaunchAtLogin` bật tự mở khi đăng nhập (đổi lại được trong menu Settings), `-AddToPath` thêm thư mục cài vào PATH. Gỡ: `.\uninstall.ps1` trong thư mục cài (giữ lại tài khoản đã lưu trong `%APPDATA%\ClaudeHop`, thêm `-RemoveData` để xoá).

### Build trên Windows

Cần Swift for Windows và Visual Studio Build Tools (VC tools + Windows SDK):

```powershell
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override "--wait --quiet --norestart --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621"
winget install --id Swift.Toolchain -e
powershell -ExecutionPolicy Bypass -File .\scripts\windows\test.ps1                # test core + Windows trên thư mục dữ liệu giả trong %TEMP%
powershell -ExecutionPolicy Bypass -File .\scripts\windows\test.ps1 -Integration   # thêm: mở / thoát Claude Desktop thật trên thư mục giả
powershell -ExecutionPolicy Bypass -File .\scripts\windows\build.ps1               # build release + build\windows\ClaudeHop-windows-x64.zip
```

Zip kèm runtime Swift nên chạy được trên máy chưa cài Swift. CLI và tray đọc bản dịch ở `vi.lproj` cạnh exe. Mặc định (System Default) theo ngôn ngữ hiển thị của Windows, không hỗ trợ thì tiếng Anh; chọn riêng trong tray ở Settings ▸ Language (CLI dùng cùng lựa chọn); icon `ClaudeHop.ico` và `ClaudeHopTray.manifest` (giao diện Common Controls v6) cũng nằm cạnh exe. Chưa có tự cập nhật trên Windows.

## Phát triển

```bash
swift build
./scripts/test.sh   # test trên một thư mục Claude giả, không đụng dữ liệu thật
```

Mã nguồn chia các phần: `Sources/ClaudeHopCore/` (chỉ Foundation, build được trên macOS/Linux/Windows: snapshot đăng nhập, đồng bộ session/section/cài đặt, logic đổi tài khoản, cách bố trí bản cài Windows trong `WindowsClaudeLayout`), `Sources/ClaudeHopCLI/` + `Sources/ClaudeHopCommand/` (CLI `claudehop`; trên macOS build ra `claudehop-cli` để không trùng tên app trên ổ không phân biệt hoa thường), `Sources/ClaudeHop/` (app menu bar macOS), `linux/claudehop-tray` (tray Linux), `Sources/ClaudeHopWindows/` (thoát / mở Claude bằng Win32) và `Sources/ClaudeHopTray/` (tray Windows), test trong `Tests/`. Thoát / mở Claude là phần riêng của từng nền tảng, cài theo protocol `ClaudeAppController` của core (`MacClaudeApp`, `LinuxClaudeApp`, `WindowsClaudeApp`). Trên Linux và Windows, `swift build` và `swift test` không build target macOS (chỉ khai báo khi build trên macOS).

Icon được vẽ từ logo Claude: hai dấu chồng lệch nhau cho ý "nhiều tài khoản". SVG nguồn nằm trong `Resources/Icon/` (`AppIcon.svg` cho icon app, `MenuBarIcon.svg` là bản template đơn sắc cho thanh menu). Sửa SVG xong thì chạy `./scripts/make-icon.sh` (cần `brew install librsvg`) để dựng lại `Resources/AppIcon.icns` và `Resources/MenuBarIcon*.png`.
