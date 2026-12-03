#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// Hộp thoại nhập tên tài khoản (Win32 không có sẵn InputBox): cửa sổ nhỏ có ô nhập, Save, Cancel,
// chạy vòng lặp message riêng đến khi đóng. Enter = Save, Esc = Cancel.
@MainActor
final class Prompt: WindowHandler {
    private static let className = "ClaudeHopPromptWindow"
    private static let style = Win32.WS_OVERLAPPED | Win32.WS_CAPTION | Win32.WS_SYSMENU
    private static let exStyle = Win32.WS_EX_DLGMODALFRAME | Win32.WS_EX_TOPMOST

    private var hwnd: HWND?
    private var field: HWND?
    private var result: String?
    private var done = false

    // Tên đã nhập (đã bỏ khoảng trắng hai đầu), nil nếu huỷ hoặc để trống.
    static func run(title: String, message: String, defaultValue: String) -> String? {
        let prompt = Prompt()
        return prompt.show(title: title, message: message, defaultValue: defaultValue)
    }

    private func show(title: String, message: String, defaultValue: String) -> String? {
        WindowRegistry.registerClass(Self.className)
        let width = 360
        let messageHeight = message.isEmpty ? 0 : 40
        let height = 12 + messageHeight + 26 + 14 + 28 + 12
        let (w, h) = UI.windowSize(clientWidth: UI.px(width), clientHeight: UI.px(height), style: Self.style, exStyle: Self.exStyle)
        guard let hwnd = CreateWindowExW(
            Self.exStyle, wide(Self.className), wide(title), Self.style,
            Win32.CW_USEDEFAULT, Win32.CW_USEDEFAULT, w, h, nil, nil, WindowRegistry.instance, nil
        ) else { return nil }
        self.hwnd = hwnd
        WindowRegistry.handlers[hwnd] = self
        DialogNavigation.windows.insert(hwnd)
        defer {
            DialogNavigation.windows.remove(hwnd)
            WindowRegistry.handlers[hwnd] = nil
            DestroyWindow(hwnd)
        }

        var y = 12
        if !message.isEmpty {
            UI.control("STATIC", message, style: Win32.SS_LEFT | Win32.SS_NOPREFIX,
                       x: 12, y: y, width: width - 24, height: messageHeight, parent: hwnd)
            y += messageHeight
        }
        field = UI.control("EDIT", defaultValue, style: Win32.ES_AUTOHSCROLL | Win32.WS_TABSTOP,
                           exStyle: Win32.WS_EX_CLIENTEDGE, x: 12, y: y, width: width - 24, height: 24, parent: hwnd)
        if let field {
            let placeholder = wide(L("Account name"))
            placeholder.withUnsafeBufferPointer { buffer in
                _ = SendMessageW(field, Win32.EM_SETCUEBANNER, 0, LPARAM(Int(bitPattern: buffer.baseAddress)))
            }
            _ = SendMessageW(field, Win32.EM_SETSEL, 0, -1)
        }
        y += 26 + 14
        UI.control("BUTTON", L("Save"), style: Win32.BS_DEFPUSHBUTTON | Win32.WS_TABSTOP,
                   x: width - 12 - 2 * 90 - 8, y: y, width: 90, height: 28, parent: hwnd, id: Int(Win32.IDOK))
        UI.control("BUTTON", L("Cancel"), style: Win32.BS_PUSHBUTTON | Win32.WS_TABSTOP,
                   x: width - 12 - 90, y: y, width: 90, height: 28, parent: hwnd, id: Int(Win32.IDCANCEL))

        UI.center(hwnd, width: w, height: h)
        _ = ShowWindow(hwnd, Win32.SW_SHOW)
        _ = SetForegroundWindow(hwnd)
        if let field { _ = SetFocus(field) }

        var msg = MSG()
        while !done {
            guard GetMessageW(&msg, nil, 0, 0) else {
                // WM_QUIT: trả lại cho vòng lặp chính.
                PostQuitMessage(Int32(truncatingIfNeeded: msg.wParam))
                break
            }
            if !DialogNavigation.handle(&msg) {
                _ = TranslateMessage(&msg)
                _ = DispatchMessageW(&msg)
            }
        }
        guard let result else { return nil }
        let name = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    func handle(_ hwnd: HWND, _ message: UINT, _ wParam: WPARAM, _ lParam: LPARAM) -> LRESULT? {
        switch message {
        case Win32.WM_COMMAND:
            switch loWord(wParam) {
            case Win32.IDOK:
                result = UI.text(of: field)
                done = true
            case Win32.IDCANCEL:
                done = true
            default:
                return nil
            }
            return 0
        case Win32.WM_CLOSE:
            done = true
            return 0
        default:
            return nil
        }
    }
}
#endif
