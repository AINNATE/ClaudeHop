#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// "Launch at Login": giá trị ClaudeHop trong HKCU\Software\Microsoft\Windows\CurrentVersion\Run
// trỏ tới exe đang chạy (install.ps1 -LaunchAtLogin đặt cùng giá trị này).
enum LaunchAtLogin {
    static let keyPath = "Software\\Microsoft\\Windows\\CurrentVersion\\Run"
    static let valueName = "ClaudeHop"

    struct RegistryError: LocalizedError {
        let status: Int32
        var errorDescription: String? {
            String(format: L("Couldn't change the Windows startup setting (error %d)."), Int(status))
        }
    }

    // HKEY_CURRENT_USER = (HKEY)(ULONG_PTR)(LONG)0x80000001: LONG âm nên mở rộng dấu trên 64-bit.
    private static let currentUser = HKEY(bitPattern: Int(Int32(bitPattern: 0x8000_0001)))
    private static let keyQueryValue: DWORD = 0x0001
    private static let keySetValue: DWORD = 0x0002
    private static let regSZ: DWORD = 1

    static var isEnabled: Bool {
        guard let key = open(access: keyQueryValue) else { return false }
        defer { RegCloseKey(key) }
        var type: DWORD = 0
        var size: DWORD = 0
        return RegQueryValueExW(key, wide(valueName), nil, &type, nil, &size) == 0 && size > 0
    }

    static func set(_ enabled: Bool) throws {
        guard let key = open(access: keySetValue) else { throw RegistryError(status: -1) }
        defer { RegCloseKey(key) }
        let status: Int32
        if enabled {
            let command = wide("\"" + executablePath + "\"")
            status = command.withUnsafeBytes { bytes in
                RegSetValueExW(key, wide(valueName), 0, regSZ,
                               bytes.bindMemory(to: BYTE.self).baseAddress, DWORD(bytes.count))
            }
        } else {
            status = RegDeleteValueW(key, wide(valueName))
            if status == 2 /* ERROR_FILE_NOT_FOUND */ { return }
        }
        guard status == 0 else { throw RegistryError(status: status) }
    }

    private static func open(access: DWORD) -> HKEY? {
        var key: HKEY?
        let status = RegOpenKeyExW(currentUser, wide(keyPath), 0, access, &key)
        return status == 0 ? key : nil
    }
}
#endif
