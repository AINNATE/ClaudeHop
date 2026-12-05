import Foundation

// Thoát / mở Claude Desktop: phần riêng của từng nền tảng (macOS: NSWorkspace; Linux: /proc + tín
// hiệu; Windows: Win32). Chỉ tính instance dùng ClaudeDesktop.dataDirectory, bỏ qua instance mở
// bằng --user-data-dir khác.
@MainActor
public protocol ClaudeAppController: AnyObject {
    var isInstalled: Bool { get }
    var isRunning: Bool { get }
    // Thoát nhẹ nhàng (như Cmd+Q) rồi chờ mọi process tắt hẳn; quá hạn thì ném quitTimedOut.
    func quit(timeout: TimeInterval) async throws
    // Buộc tắt mọi process; không tắt được thì ném quitTimedOut.
    func forceQuit() async throws
    func launch() async throws
}

// Điều phối: thoát Claude → lưu đăng nhập của tài khoản hiện tại → nạp tài khoản đích → mở lại Claude.
@MainActor
public final class AccountSwitcher {
    private let store: ProfileStore
    private let app: ClaudeAppController
    // Hỏi người dùng có buộc tắt Claude không khi nó không chịu thoát (false = huỷ).
    private let confirmForceQuit: @MainActor () async -> Bool
    public private(set) var isBusy = false
    public var onStateChange: (() -> Void)?
    // false: không bao giờ mở Claude sau khi làm xong (CLI --no-launch, chạy thử trên thư mục giả).
    public var allowsLaunch = true

    public init(store: ProfileStore, app: ClaudeAppController, confirmForceQuit: @escaping @MainActor () async -> Bool) {
        self.store = store
        self.app = app
        self.confirmForceQuit = confirmForceQuit
    }

    public var currentProfile: Profile? {
        store.profile(forAccountUUID: ClaudeDesktop.currentAccountUUID())
    }

    // Đổi sang profile đích. Tài khoản hiện tại luôn được lưu lại trước (kể cả khi chưa có
    // trong danh sách) để không mất đăng nhập và để token vừa refresh được đồng bộ vào snapshot.
    public func switchTo(_ target: Profile) async throws {
        if let uuid = ClaudeDesktop.currentAccountUUID(), uuid == target.accountUUID {
            // Đã là tài khoản này: chỉ cần đưa Claude lên trước.
            if allowsLaunch { try await app.launch() }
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
    public func addAccount() async throws {
        try await perform(relaunch: true) {
            try self.saveCurrentIfLoggedIn()
            try self.store.removeCurrentLogin()
            try self.store.syncSessions()
        }
    }

    // Lưu tài khoản đang đăng nhập (mới đăng nhập, chưa có tên) thành profile.
    public func saveCurrentLogin(name: String) async throws {
        // Kiểm tra tên trước khi thoát Claude, để tên trùng không làm Claude tắt / mở lại vô ích.
        store.reloadIfChanged()
        try store.validateName(name, for: store.profile(forAccountUUID: ClaudeDesktop.currentAccountUUID()))
        try await perform(relaunch: true) {
            let existing = self.store.profile(forAccountUUID: ClaudeDesktop.currentAccountUUID())
            try self.store.adoptCurrentLogin(into: existing, name: name)
        }
    }

    // Chọn tài khoản master (nil = dừng đồng bộ). Cần thoát Claude để đổi thư mục session an toàn.
    public func setSessionMaster(_ profile: Profile?) async throws {
        try await perform(relaunch: false) {
            try self.saveCurrentIfLoggedIn()
            try self.store.setMaster(profile)
            try self.store.pullSettingsFromMaster(intoLiveAccount: ClaudeDesktop.currentAccountUUID())
            try self.store.pullSidebarFromMaster(intoLiveAccount: ClaudeDesktop.currentAccountUUID())
        }
    }

    // Đồng bộ ngay mà không đổi tài khoản: lưu tài khoản đang mở, gộp section của nó về master,
    // đồng bộ session, rồi nhận cài đặt + section của master. Giống các bước đồng bộ khi đổi tài
    // khoản, chỉ khác là tài khoản đích chính là tài khoản đang mở.
    // Không có master thì không có gì để đồng bộ: không tắt / mở lại Claude.
    public func syncNow() async throws {
        guard store.masterProfile != nil else { return }
        try await perform(relaunch: false) {
            let current = try self.saveCurrentIfLoggedIn()
            var syncError: Error?
            if let current {
                do { try self.store.pushSidebarToMaster(from: current) } catch { syncError = error }
            }
            do { try self.store.syncSessions() } catch { syncError = syncError ?? error }
            let account = current?.accountUUID
            do { try self.store.pullSettingsFromMaster(intoLiveAccount: account) } catch { syncError = syncError ?? error }
            do { try self.store.pullSidebarFromMaster(intoLiveAccount: account) } catch { syncError = syncError ?? error }
            if let syncError { throw syncError }
        }
    }

    // Xoá profile; nếu là master thì dừng đồng bộ trước để các tài khoản khác có lại bản riêng.
    public func delete(_ profile: Profile) async throws {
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
        // CLI có thể đã đổi danh sách tài khoản trong lúc app / tray đang chạy.
        store.reloadIfChanged()
        onStateChange?()
        defer {
            isBusy = false
            onStateChange?()
        }

        let wasRunning = app.isRunning
        do {
            try await app.quit(timeout: 20)
        } catch ClaudeDesktopError.quitTimedOut {
            guard await confirmForceQuit() else { throw CancellationError() }
            try await app.forceQuit()
        }

        var workError: Error?
        do {
            try work()
        } catch {
            workError = error
        }

        if allowsLaunch, relaunch || wasRunning {
            try await app.launch()
        }
        if let workError { throw workError }
    }
}
