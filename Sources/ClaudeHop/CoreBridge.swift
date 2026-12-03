import AppKit
@_exported import ClaudeHopCore

// Mọi file của app dùng ClaudeHopCore (ProfileStore, AccountSwitcher, ClaudeDesktop...) mà không
// cần import riêng. Chuỗi dịch đi qua L() của core để app và core dùng chung một bảng dịch.
func L(_ key: String) -> String {
    localizedString(key)
}

extension AccountSwitcher {
    // Switcher của app macOS: thoát/mở Claude qua NSWorkspace, hỏi bằng NSAlert trước khi buộc tắt.
    convenience init(store: ProfileStore) {
        self.init(store: store, app: MacClaudeApp.shared, confirmForceQuit: {
            let alert = NSAlert()
            alert.messageText = L("Claude Desktop is still running")
            alert.informativeText = L("It may be waiting for a dialog or finishing a task. Force quit it to continue switching?")
            alert.addButton(withTitle: L("Force Quit"))
            alert.addButton(withTitle: L("Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal() == .alertFirstButtonReturn
        })
    }
}

extension ClaudeDesktop {
    @MainActor static var isInstalled: Bool { MacClaudeApp.shared.isInstalled }
    @MainActor static var isRunning: Bool { MacClaudeApp.shared.isRunning }
}
