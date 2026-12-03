import AppKit

// Điều phối: thoát Claude → lưu đăng nhập của tài khoản hiện tại → nạp tài khoản đích → mở lại Claude.
@MainActor
final class AccountSwitcher {
    private let store: ProfileStore
    private(set) var isBusy = false
    var onStateChange: (() -> Void)?

    init(store: ProfileStore) {
        self.store = store
    }

    var currentProfile: Profile? {
        store.profile(forAccountUUID: ClaudeDesktop.currentAccountUUID())
    }

    // Đổi sang profile đích. Tài khoản hiện tại luôn được lưu lại trước (kể cả khi chưa có
    // trong danh sách) để không mất đăng nhập và để token vừa refresh được đồng bộ vào snapshot.
    func switchTo(_ target: Profile) async throws {
        if let uuid = ClaudeDesktop.currentAccountUUID(), uuid == target.accountUUID {
            // Đã là tài khoản này: chỉ cần đưa Claude lên trước.
            try await ClaudeDesktop.launch()
            return
        }
        // Lỗi đồng bộ (session, sidebar) không được chặn việc đổi tài khoản: gom lại, báo sau.
        try await perform(relaunch: true) {
            // Rời tài khoản phụ: gộp chỉnh sửa section của nó về master (trước khi nạp đích,
            // vì đích có thể chính là master).
            let previous = try self.saveCurrentIfLoggedIn()
            var syncError: Error?
            if let previous {
                do { try self.store.pushSidebarToMaster(from: previous) } catch { syncError = error }
            }
            try self.store.restoreLogin(of: target)
            do { try self.store.syncSessions() } catch { syncError = syncError ?? error }
            do { try self.store.pullSettingsFromMaster(intoLiveAccount: target.accountUUID) } catch { syncError = syncError ?? error }
            do { try self.store.pullSidebarFromMaster(intoLiveAccount: target.accountUUID) } catch { syncError = syncError ?? error }
            if let syncError { throw syncError }
        }
    }

    // Lưu tài khoản hiện tại rồi xoá đăng nhập, mở Claude ở màn hình login.
    func addAccount() async throws {
        try await perform(relaunch: true) {
            try self.saveCurrentIfLoggedIn()
            try self.store.removeCurrentLogin()
            try self.store.syncSessions()
        }
    }

    // Lưu tài khoản đang đăng nhập (mới đăng nhập, chưa có tên) thành profile.
    func saveCurrentLogin(name: String) async throws {
        try await perform(relaunch: true) {
            let existing = self.store.profile(forAccountUUID: ClaudeDesktop.currentAccountUUID())
            try self.store.adoptCurrentLogin(into: existing, name: name)
        }
    }

    // Chọn tài khoản master (nil = dừng đồng bộ). Cần thoát Claude để đổi thư mục session an toàn.
    func setSessionMaster(_ profile: Profile?) async throws {
        try await perform(relaunch: false) {
            try self.saveCurrentIfLoggedIn()
            try self.store.setMaster(profile)
            try self.store.pullSettingsFromMaster(intoLiveAccount: ClaudeDesktop.currentAccountUUID())
            try self.store.pullSidebarFromMaster(intoLiveAccount: ClaudeDesktop.currentAccountUUID())
        }
    }

    // Xoá profile; nếu là master thì dừng đồng bộ trước để các tài khoản khác có lại bản riêng.
    func delete(_ profile: Profile) async throws {
        guard profile.id == store.masterProfileID else {
            try store.delete(profile)
            return
        }
        try await perform(relaunch: false) {
            try self.store.setMaster(nil)
            try self.store.delete(profile)
        }
    }

    @discardableResult
    private func saveCurrentIfLoggedIn() throws -> Profile? {
        guard let uuid = ClaudeDesktop.currentAccountUUID() else { return nil }
        if let existing = store.profile(forAccountUUID: uuid) {
            return try store.saveCurrentLogin(into: existing, name: nil)
        } else {
            let name = String(format: L("Account %@"), String(uuid.prefix(8)))
            return try store.saveCurrentLogin(into: nil, name: name)
        }
    }

    private func perform(relaunch: Bool, _ work: @escaping () throws -> Void) async throws {
        guard !isBusy else { return }
        isBusy = true
        onStateChange?()
        defer {
            isBusy = false
            onStateChange?()
        }

        let wasRunning = ClaudeDesktop.isRunning
        do {
            try await ClaudeDesktop.quit()
        } catch ClaudeDesktopError.quitTimedOut {
            guard confirmForceQuit() else { throw CancellationError() }
            try await ClaudeDesktop.forceQuit()
        }

        var workError: Error?
        do {
            try work()
        } catch {
            workError = error
        }

        if relaunch || wasRunning {
            try await ClaudeDesktop.launch()
        }
        if let workError { throw workError }
    }

    private func confirmForceQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Claude Desktop is still running")
        alert.informativeText = L("It may be waiting for a dialog or finishing a task. Force quit it to continue switching?")
        alert.addButton(withTitle: L("Force Quit"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
