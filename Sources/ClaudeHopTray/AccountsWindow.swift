#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// Cửa sổ Manage Accounts (giống bản macOS): mỗi tài khoản một dòng với nút chọn Master, ba ô đánh dấu
// Sessions / Sections / Settings, Rename…, Delete…, ↑ ↓ để đổi thứ tự trên menu; nút Stop Session
// Sync… ở dưới. Dựng lại toàn bộ control mỗi lần reload (danh sách ngắn nên không cần tối ưu).
@MainActor
final class AccountsWindow: WindowHandler {
    struct Actions {
        let chooseMaster: (Profile) -> Void
        let stopSync: () -> Void
        let rename: (Profile) -> Void
        let delete: (Profile) -> Void
        let move: (Profile, Int) -> Void
        let setOptions: (Profile, SyncOptions) -> Void
    }

    private enum Column: Int {
        case master = 0, sessions, sections, settings, rename, delete, up, down
    }

    private static let className = "ClaudeHopAccountsWindow"
    private static let style = Win32.WS_OVERLAPPED | Win32.WS_CAPTION | Win32.WS_SYSMENU | Win32.WS_MINIMIZEBOX
    private static let rowBase = 2000
    private static let stopSyncID = 1900

    // Bố cục theo đơn vị 96 DPI (UI.px đổi sang pixel).
    private static let margin = 12
    private static let width = 760
    private static let hintHeight = 64
    private static let rowHeight = 28
    private static let nameX = 12, nameWidth = 220
    private static let columnX = [240, 305, 380, 455] // Master, Sessions, Sections, Settings
    private static let columnWidth = 70
    private static let buttonX = [530, 614, 688, 720] // Rename, Delete, ↑, ↓
    private static let buttonWidth = [80, 70, 28, 28]

    private let store: ProfileStore
    private let isBusy: () -> Bool
    private let actions: Actions
    private(set) var hwnd: HWND?
    private var controls: [HWND] = []

    init(store: ProfileStore, isBusy: @escaping () -> Bool, actions: Actions) {
        self.store = store
        self.isBusy = isBusy
        self.actions = actions
    }

    var isVisible: Bool { hwnd.map { IsWindowVisible($0) } ?? false }

    func show() {
        if hwnd == nil { create() }
        guard let hwnd else { return }
        reload()
        if !IsWindowVisible(hwnd) {
            let (w, h) = size()
            UI.center(hwnd, width: w, height: h)
        }
        _ = ShowWindow(hwnd, Win32.SW_SHOW)
        _ = SetForegroundWindow(hwnd)
    }

    func close() {
        if let hwnd { _ = ShowWindow(hwnd, Win32.SW_HIDE) }
    }

    private func create() {
        WindowRegistry.registerClass(Self.className)
        hwnd = CreateWindowExW(
            0, wide(Self.className), wide(L("Manage Accounts")), Self.style,
            Win32.CW_USEDEFAULT, Win32.CW_USEDEFAULT, UI.px(Self.width), UI.px(300),
            nil, nil, WindowRegistry.instance, nil
        )
        if let hwnd {
            WindowRegistry.handlers[hwnd] = self
            DialogNavigation.windows.insert(hwnd)
        }
    }

    private func size() -> (Int32, Int32) {
        let rows = max(store.profiles.count, 1)
        let clientHeight = Self.margin + Self.hintHeight + 24 + rows * Self.rowHeight + 12 + 28 + Self.margin
        return UI.windowSize(clientWidth: UI.px(Self.width), clientHeight: UI.px(clientHeight), style: Self.style, exStyle: 0)
    }

    // Gọi sau mỗi thay đổi (kể cả từ menu) để cửa sổ khớp với ProfileStore.
    func reload() {
        guard let hwnd else { return }
        store.reloadIfChanged()
        for control in controls { DestroyWindow(control) }
        controls.removeAll()

        _ = SetWindowTextW(hwnd, wide(L("Manage Accounts")))
        let busy = isBusy()
        let syncing = store.masterProfileID != nil
        let currentAccount = ClaudeDesktop.currentAccountUUID()
        let contentWidth = Self.width - 2 * Self.margin

        let hint = syncing
            ? L("Sessions: share Claude Code and Cowork sessions with the master. Sections: sidebar sections. Settings: permission modes, auto mode, preferred editor, dismissed tips and other Claude preferences. Changes apply from the next account switch. Use ↑ and ↓ to reorder the menu.")
            : L("Pick a master account to start syncing. The other accounts then get what you tick from the master.")
        add(UI.control("STATIC", hint, style: Win32.SS_LEFT | Win32.SS_NOPREFIX,
                       x: Self.margin, y: Self.margin, width: contentWidth, height: Self.hintHeight, parent: hwnd))

        var y = Self.margin + Self.hintHeight
        add(UI.control("STATIC", L("Account"), style: Win32.SS_LEFT | Win32.SS_NOPREFIX,
                       x: Self.nameX, y: y, width: Self.nameWidth, height: 20, parent: hwnd))
        for (title, x) in zip([L("Master"), L("Sessions"), L("Sections"), L("Settings")], Self.columnX) {
            add(UI.control("STATIC", title, style: 0x1 /* SS_CENTER */ | Win32.SS_NOPREFIX,
                           x: x, y: y, width: Self.columnWidth, height: 20, parent: hwnd))
        }
        y += 24

        if store.profiles.isEmpty {
            add(UI.control("STATIC", L("No saved accounts yet"), style: Win32.SS_LEFT | Win32.SS_NOPREFIX,
                           x: Self.nameX, y: y + 4, width: contentWidth, height: 20, parent: hwnd))
        }
        for (row, profile) in store.profiles.enumerated() {
            let isMaster = profile.id == store.masterProfileID
            var title = profile.name
            if isMaster { title = String(format: L("%@ (master)"), profile.name) }
            if let account = profile.accountUUID, account == currentAccount {
                title += "  " + L("(signed in)")
            }
            add(UI.control("STATIC", title, style: Win32.SS_LEFT | Win32.SS_NOPREFIX | Win32.SS_ENDELLIPSIS,
                           x: Self.nameX, y: y + 5, width: Self.nameWidth, height: 20, parent: hwnd))

            let radio = UI.control("BUTTON", "", style: Win32.BS_RADIOBUTTON | Win32.WS_TABSTOP,
                                   x: Self.columnX[0] + Self.columnWidth / 2 - 8, y: y + 4, width: 18, height: 20,
                                   parent: hwnd, id: id(row, .master))
            UI.setChecked(radio, isMaster)
            if let radio { EnableWindow(radio, !busy && profile.accountUUID != nil) }
            add(radio)

            let options = profile.syncOptions
            let toggles: [(Column, Bool)] = [(.sessions, options.sessions), (.sections, options.sidebar), (.settings, options.settings)]
            for (column, on) in toggles {
                let box = UI.control("BUTTON", "", style: Win32.BS_CHECKBOX | Win32.WS_TABSTOP,
                                     x: Self.columnX[column.rawValue] + Self.columnWidth / 2 - 8, y: y + 4, width: 18, height: 20,
                                     parent: hwnd, id: id(row, column))
                // Master là nguồn nên không có tuỳ chọn; chưa có master thì chưa đồng bộ gì.
                UI.setChecked(box, isMaster || on)
                if let box { EnableWindow(box, syncing && !isMaster && !busy) }
                add(box)
            }

            let buttons: [(Column, String)] = [(.rename, L("Rename…")), (.delete, L("Delete…")), (.up, "↑"), (.down, "↓")]
            for (index, (column, text)) in buttons.enumerated() {
                let button = UI.control("BUTTON", text, style: Win32.BS_PUSHBUTTON | Win32.WS_TABSTOP,
                                        x: Self.buttonX[index], y: y + 1, width: Self.buttonWidth[index], height: 25,
                                        parent: hwnd, id: id(row, column))
                let enabled: Bool
                switch column {
                case .up: enabled = row > 0
                case .down: enabled = row < store.profiles.count - 1
                case .delete: enabled = !busy
                default: enabled = true
                }
                if let button { EnableWindow(button, enabled) }
                add(button)
            }
            y += Self.rowHeight
        }

        y = Self.margin + Self.hintHeight + 24 + max(store.profiles.count, 1) * Self.rowHeight + 12
        let stop = UI.control("BUTTON", L("Stop Session Sync…"), style: Win32.BS_PUSHBUTTON | Win32.WS_TABSTOP,
                              x: Self.margin, y: y, width: 160, height: 28, parent: hwnd, id: Self.stopSyncID)
        if let stop { EnableWindow(stop, syncing && !busy) }
        add(stop)

        let (w, h) = size()
        _ = SetWindowPos(hwnd, nil, 0, 0, w, h, 0x0002 /* SWP_NOMOVE */ | 0x0004 /* SWP_NOZORDER */)
    }

    private func add(_ control: HWND?) {
        if let control { controls.append(control) }
    }

    private func id(_ row: Int, _ column: Column) -> Int {
        Self.rowBase + row * 10 + column.rawValue
    }

    // MARK: - Messages

    func handle(_ hwnd: HWND, _ message: UINT, _ wParam: WPARAM, _ lParam: LPARAM) -> LRESULT? {
        switch message {
        case Win32.WM_CLOSE:
            close()
            return 0
        case Win32.WM_COMMAND where hiWord(wParam) == Win32.BN_CLICKED:
            clicked(Int(loWord(wParam)))
            return 0
        default:
            return nil
        }
    }

    private func clicked(_ id: Int) {
        if id == Self.stopSyncID || id == Int(Win32.IDCANCEL) {
            if id == Self.stopSyncID { actions.stopSync() } else { close() }
            return
        }
        guard id >= Self.rowBase else { return }
        let row = (id - Self.rowBase) / 10
        guard store.profiles.indices.contains(row), let column = Column(rawValue: (id - Self.rowBase) % 10) else { return }
        let profile = store.profiles[row]
        var options = profile.syncOptions
        switch column {
        case .master:
            // Nút radio không tự đổi trạng thái: vẽ lại theo store; đổi master (nếu người dùng đồng ý)
            // sẽ reload lần nữa.
            reload()
            guard profile.id != store.masterProfileID else { return }
            actions.chooseMaster(profile)
        case .sessions:
            options.sessions.toggle()
            actions.setOptions(profile, options)
        case .sections:
            options.sidebar.toggle()
            actions.setOptions(profile, options)
        case .settings:
            options.settings.toggle()
            actions.setOptions(profile, options)
        case .rename:
            actions.rename(profile)
        case .delete:
            actions.delete(profile)
        case .up:
            actions.move(profile, -1)
        case .down:
            actions.move(profile, 1)
        }
    }
}

// Cửa sổ cần Tab / Enter / Esc kiểu hộp thoại: vòng lặp message gọi IsDialogMessageW cho chúng.
@MainActor
enum DialogNavigation {
    static var windows: Set<HWND> = []

    static func handle(_ message: inout MSG) -> Bool {
        for window in windows where IsWindowVisible(window) {
            if message.hwnd == window || IsChild(window, message.hwnd) {
                return IsDialogMessageW(window, &message)
            }
        }
        return false
    }
}
#endif
