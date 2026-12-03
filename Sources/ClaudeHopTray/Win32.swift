#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// Chuỗi hiển thị đi qua bảng dịch chung của core (Resources/<lang>.lproj/Localizable.strings).
func L(_ key: String) -> String {
    localizedString(key)
}

// Hằng số Win32 cần dùng. Viết số trực tiếp vì nhiều macro (kiểu ghép, có ép kiểu) Swift không nhập
// được hoặc nhập ra kiểu Int32 không khớp DWORD/UINT.
enum Win32 {
    // Window styles
    static let WS_OVERLAPPED: DWORD = 0x0000_0000
    static let WS_CAPTION: DWORD = 0x00C0_0000
    static let WS_SYSMENU: DWORD = 0x0008_0000
    static let WS_MINIMIZEBOX: DWORD = 0x0002_0000
    static let WS_CHILD: DWORD = 0x4000_0000
    static let WS_VISIBLE: DWORD = 0x1000_0000
    static let WS_TABSTOP: DWORD = 0x0001_0000
    static let WS_GROUP: DWORD = 0x0002_0000
    static let WS_BORDER: DWORD = 0x0080_0000
    static let WS_POPUP: DWORD = 0x8000_0000
    static let WS_EX_DLGMODALFRAME: DWORD = 0x0000_0001
    static let WS_EX_TOPMOST: DWORD = 0x0000_0008
    static let WS_EX_CLIENTEDGE: DWORD = 0x0000_0200
    static let WS_EX_TOOLWINDOW: DWORD = 0x0000_0080

    // Control styles
    static let BS_PUSHBUTTON: DWORD = 0x0
    static let BS_DEFPUSHBUTTON: DWORD = 0x1
    static let BS_CHECKBOX: DWORD = 0x2
    static let BS_RADIOBUTTON: DWORD = 0x4
    static let SS_LEFT: DWORD = 0x0
    static let SS_NOPREFIX: DWORD = 0x80
    static let SS_ENDELLIPSIS: DWORD = 0x4000
    static let ES_AUTOHSCROLL: DWORD = 0x80

    // Messages
    static let WM_DESTROY: UINT = 0x0002
    static let WM_CLOSE: UINT = 0x0010
    static let WM_QUIT: UINT = 0x0012
    static let WM_NULL: UINT = 0x0000
    static let WM_SETFONT: UINT = 0x0030
    static let WM_COMMAND: UINT = 0x0111
    static let WM_TIMER: UINT = 0x0113
    static let WM_LBUTTONUP: UINT = 0x0202
    static let WM_RBUTTONUP: UINT = 0x0205
    static let WM_CONTEXTMENU: UINT = 0x007B
    static let WM_APP: UINT = 0x8000
    static let BM_GETCHECK: UINT = 0x00F0
    static let BM_SETCHECK: UINT = 0x00F1
    static let EM_SETSEL: UINT = 0x00B1
    static let EM_SETCUEBANNER: UINT = 0x1501
    static let BN_CLICKED: UInt16 = 0
    static let BST_CHECKED: WPARAM = 1
    static let IDOK: UInt16 = 1
    static let IDCANCEL: UInt16 = 2

    // Menus
    static let MF_STRING: UINT = 0x0000
    static let MF_GRAYED: UINT = 0x0001
    static let MF_CHECKED: UINT = 0x0008
    static let MF_POPUP: UINT = 0x0010
    static let MF_SEPARATOR: UINT = 0x0800
    static let MF_DEFAULT: UINT = 0x1000
    static let TPM_RIGHTBUTTON: UINT = 0x0002
    static let TPM_BOTTOMALIGN: UINT = 0x0020

    // Message boxes
    static let MB_OK: UINT = 0x0
    static let MB_OKCANCEL: UINT = 0x1
    static let MB_YESNO: UINT = 0x4
    static let MB_ICONWARNING: UINT = 0x30
    static let MB_ICONQUESTION: UINT = 0x20
    static let MB_ICONINFORMATION: UINT = 0x40
    static let MB_SETFOREGROUND: UINT = 0x1_0000
    static let IDOK_RESULT: Int32 = 1
    static let IDYES_RESULT: Int32 = 6

    // Shell_NotifyIcon
    static let NIM_ADD: DWORD = 0
    static let NIM_MODIFY: DWORD = 1
    static let NIM_DELETE: DWORD = 2
    static let NIF_MESSAGE: UINT = 0x1
    static let NIF_ICON: UINT = 0x2
    static let NIF_TIP: UINT = 0x4
    static let NIF_INFO: UINT = 0x10

    static let SW_HIDE: Int32 = 0
    static let SW_SHOWNORMAL: Int32 = 1
    static let SW_SHOW: Int32 = 5
    static let CW_USEDEFAULT: Int32 = Int32(bitPattern: 0x8000_0000)
    static let COLOR_BTNFACE: Int = 15
    static let SPI_GETNONCLIENTMETRICS: UINT = 0x0029
    static let LOGPIXELSY: Int32 = 90
    static let IMAGE_ICON: UINT = 1
    static let LR_LOADFROMFILE: UINT = 0x10
    static let LR_DEFAULTSIZE: UINT = 0x40
    static let ERROR_ALREADY_EXISTS: DWORD = 183
}

func loWord(_ value: WPARAM) -> UInt16 { UInt16(truncatingIfNeeded: value) }
func hiWord(_ value: WPARAM) -> UInt16 { UInt16(truncatingIfNeeded: value >> 16) }
func loWord(_ value: LPARAM) -> UInt16 { UInt16(truncatingIfNeeded: value) }

// MARK: - Window procedure

// Mỗi cửa sổ của app đăng ký một handler theo HWND; một WNDPROC chung chuyển message tới handler.
@MainActor
protocol WindowHandler: AnyObject {
    // nil = để DefWindowProcW xử lý.
    func handle(_ hwnd: HWND, _ message: UINT, _ wParam: WPARAM, _ lParam: LPARAM) -> LRESULT?
}

@MainActor
enum WindowRegistry {
    static var handlers: [HWND: WindowHandler] = [:]
    static var registeredClasses: Set<String> = []
    static let instance: HINSTANCE? = GetModuleHandleW(nil)

    static func registerClass(_ name: String) {
        guard !registeredClasses.contains(name) else { return }
        let className = wide(name)
        className.withUnsafeBufferPointer { buffer in
            var windowClass = WNDCLASSEXW()
            windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            windowClass.lpfnWndProc = sharedWindowProc
            windowClass.hInstance = instance
            windowClass.hCursor = LoadCursorW(nil, UnsafePointer<WCHAR>(bitPattern: 32512) /* IDC_ARROW */)
            windowClass.hbrBackground = HBRUSH(bitPattern: Win32.COLOR_BTNFACE + 1)
            windowClass.hIcon = AppIcon.large
            windowClass.hIconSm = AppIcon.small
            windowClass.lpszClassName = buffer.baseAddress
            _ = RegisterClassExW(&windowClass)
        }
        registeredClasses.insert(name)
    }
}

private func sharedWindowProc(_ hwnd: HWND?, _ message: UINT, _ wParam: WPARAM, _ lParam: LPARAM) -> LRESULT {
    guard let hwnd else { return 0 }
    let handled: LRESULT? = MainActor.assumeIsolated {
        WindowRegistry.handlers[hwnd]?.handle(hwnd, message, wParam, lParam)
    }
    return handled ?? DefWindowProcW(hwnd, message, wParam, lParam)
}

// MARK: - Controls, fonts, DPI

@MainActor
enum UI {
    // Hệ số DPI của hệ thống (process khai báo system-DPI-aware trong main.swift).
    static let scale: Double = {
        guard let dc = GetDC(nil) else { return 1 }
        defer { ReleaseDC(nil, dc) }
        let dpi = GetDeviceCaps(dc, Win32.LOGPIXELSY)
        return dpi > 0 ? Double(dpi) / 96 : 1
    }()

    static func px(_ value: Int) -> Int32 { Int32((Double(value) * scale).rounded()) }

    // Font giao diện của hệ thống (Segoe UI), thay cho font bitmap mặc định của control.
    static let font: HFONT? = {
        var metrics = NONCLIENTMETRICSW()
        metrics.cbSize = UINT(MemoryLayout<NONCLIENTMETRICSW>.size)
        guard SystemParametersInfoW(Win32.SPI_GETNONCLIENTMETRICS, metrics.cbSize, &metrics, 0) else {
            return nil
        }
        return CreateFontIndirectW(&metrics.lfMessageFont)
    }()

    @discardableResult
    static func control(
        _ className: String, _ text: String, style: DWORD, exStyle: DWORD = 0,
        x: Int, y: Int, width: Int, height: Int, parent: HWND, id: Int = 0
    ) -> HWND? {
        let hwnd = CreateWindowExW(
            exStyle, wide(className), wide(text), Win32.WS_CHILD | Win32.WS_VISIBLE | style,
            px(x), px(y), px(width), px(height), parent, HMENU(bitPattern: id), WindowRegistry.instance, nil
        )
        if let hwnd, let font {
            _ = SendMessageW(hwnd, Win32.WM_SETFONT, WPARAM(UInt(bitPattern: Int(bitPattern: font))), 1)
        }
        return hwnd
    }

    static func setText(_ hwnd: HWND?, _ text: String) {
        guard let hwnd else { return }
        _ = SetWindowTextW(hwnd, wide(text))
    }

    static func text(of hwnd: HWND?) -> String {
        guard let hwnd else { return "" }
        let length = GetWindowTextLengthW(hwnd)
        guard length > 0 else { return "" }
        var buffer = [WCHAR](repeating: 0, count: Int(length) + 1)
        let copied = GetWindowTextW(hwnd, &buffer, Int32(buffer.count))
        return String(decoding: buffer[0..<Int(max(copied, 0))], as: UTF16.self)
    }

    static func setChecked(_ hwnd: HWND?, _ checked: Bool) {
        guard let hwnd else { return }
        _ = SendMessageW(hwnd, Win32.BM_SETCHECK, checked ? Win32.BST_CHECKED : 0, 0)
    }

    // Đặt cửa sổ ra giữa màn hình chính.
    static func center(_ hwnd: HWND, width: Int32, height: Int32) {
        let screenWidth = GetSystemMetrics(0 /* SM_CXSCREEN */)
        let screenHeight = GetSystemMetrics(1 /* SM_CYSCREEN */)
        _ = SetWindowPos(hwnd, nil, max(0, (screenWidth - width) / 2), max(0, (screenHeight - height) / 3),
                         width, height, 0x0004 /* SWP_NOZORDER */)
    }

    // Kích thước cửa sổ ngoài để vùng client có kích thước cho trước.
    static func windowSize(clientWidth: Int32, clientHeight: Int32, style: DWORD, exStyle: DWORD) -> (Int32, Int32) {
        var rect = RECT(left: 0, top: 0, right: clientWidth, bottom: clientHeight)
        _ = AdjustWindowRectEx(&rect, style, false, exStyle)
        return (rect.right - rect.left, rect.bottom - rect.top)
    }
}

// MARK: - Icon

@MainActor
enum AppIcon {
    // ClaudeHop.ico nằm cạnh exe; không có thì dùng icon mặc định của Windows.
    static let path: String = executableDirectory + "\\ClaudeHop.ico"

    static let large: HICON? = load(size: 32)
    static let small: HICON? = load(size: 16)

    private static func load(size: Int32) -> HICON? {
        let pixels = Int32((Double(size) * UI.scale).rounded())
        if let handle = LoadImageW(nil, wide(path), Win32.IMAGE_ICON, pixels, pixels, Win32.LR_LOADFROMFILE) {
            return HICON(OpaquePointer(handle))
        }
        return LoadIconW(nil, UnsafePointer<WCHAR>(bitPattern: 32512) /* IDI_APPLICATION */)
    }
}

// Thư mục chứa exe đang chạy.
let executableDirectory: String = {
    var buffer = [WCHAR](repeating: 0, count: 32_768)
    let length = GetModuleFileNameW(nil, &buffer, DWORD(buffer.count))
    let path = String(decoding: buffer[0..<Int(length)], as: UTF16.self)
    guard let slash = path.lastIndex(of: "\\") else { return "." }
    return String(path[..<slash])
}()

let executablePath: String = {
    var buffer = [WCHAR](repeating: 0, count: 32_768)
    let length = GetModuleFileNameW(nil, &buffer, DWORD(buffer.count))
    return String(decoding: buffer[0..<Int(length)], as: UTF16.self)
}()

// MARK: - Dialogs

@MainActor
enum Dialog {
    static var owner: HWND?

    @discardableResult
    static func message(_ text: String, title: String = L("ClaudeHop"), flags: UINT) -> Int32 {
        MessageBoxW(owner, wide(text), wide(title), flags | Win32.MB_SETFOREGROUND)
    }

    static func confirm(_ title: String, _ text: String) -> Bool {
        message(text, title: title, flags: Win32.MB_OKCANCEL | Win32.MB_ICONQUESTION) == Win32.IDOK_RESULT
    }

    static func ask(_ title: String, _ text: String) -> Bool {
        message(text, title: title, flags: Win32.MB_YESNO | Win32.MB_ICONWARNING) == Win32.IDYES_RESULT
    }

    static func showError(_ error: Error) {
        WindowsLog.write("error: \(error)")
        message(error.localizedDescription, flags: Win32.MB_OK | Win32.MB_ICONWARNING)
    }
}

// MARK: - Main-thread pump

// Swift concurrency trên Windows chạy job @MainActor qua hàng đợi main của libdispatch, mà hàng đợi đó
// chỉ được xả khi RunLoop.main chạy. App tự chạy vòng lặp message Win32, nên một timer trên cửa sổ ẩn
// gọi RunLoop.main.run(…) mỗi 30 ms (kể cả khi đang mở menu / MessageBox, vì các vòng lặp modal đó vẫn
// phát WM_TIMER).
enum MainQueuePump {
    static let timerID: UINT_PTR = 1

    static func drain() {
        _ = RunLoop.main.run(mode: .default, before: Date())
    }
}
#endif
