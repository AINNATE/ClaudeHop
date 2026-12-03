#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// Điểm vào của ClaudeHopTray.exe (subsystem Windows, không có cửa sổ console).
// Không dùng `await` ở top-level: nếu có, Swift biến main thành async và tự chạy dispatch_main(),
// còn app cần vòng lặp message Win32 của riêng mình (xem MainQueuePump).

// Chỉ một tray mỗi phiên đăng nhập.
let singleInstance = CreateMutexW(nil, false, wide("Local\\ClaudeHopTray"))
if GetLastError() == Win32.ERROR_ALREADY_EXISTS {
    exit(0)
}

// Comctl32 v6 (giao diện control hiện đại, ô nhập có placeholder): kích hoạt manifest đi kèm exe.
func activateVisualStyles() {
    let manifest = executableDirectory + "\\ClaudeHopTray.manifest"
    guard FileManager.default.fileExists(atPath: manifest) else { return }
    let path = wide(manifest)
    path.withUnsafeBufferPointer { buffer in
        var context = ACTCTXW()
        context.cbSize = ULONG(MemoryLayout<ACTCTXW>.size)
        context.lpSource = buffer.baseAddress
        let handle = CreateActCtxW(&context)
        guard let handle, handle != invalidHandle else { return }
        var cookie: ULONG_PTR = 0
        _ = ActivateActCtx(handle, &cookie)
    }
}

_ = SetProcessDPIAware()
_ = CoInitializeEx(nil, 0x2 /* COINIT_APARTMENTTHREADED */)
activateVisualStyles()
// Nạp comctl32 sau khi kích hoạt manifest để Windows chọn bản v6; DllMain của nó đăng ký lại các lớp
// BUTTON / EDIT / STATIC kiểu mới (thay cho InitCommonControlsEx, khỏi phụ thuộc CommCtrl.h).
_ = LoadLibraryW(wide("comctl32.dll"))

let tray = MainActor.assumeIsolated { () -> TrayApp in
    let app = TrayApp(store: ProfileStore.shared, app: WindowsClaudeApp())
    app.start()
    return app
}

var message = MSG()
while GetMessageW(&message, nil, 0, 0) {
    let handled = MainActor.assumeIsolated { DialogNavigation.handle(&message) }
    if !handled {
        _ = TranslateMessage(&message)
        _ = DispatchMessageW(&message)
    }
}
withExtendedLifetime(tray) {}
withExtendedLifetime(singleInstance) {}
#else
// ClaudeHopTray chỉ build trên Windows (Package.swift chỉ khai báo target này khi build trên Windows).
#endif
