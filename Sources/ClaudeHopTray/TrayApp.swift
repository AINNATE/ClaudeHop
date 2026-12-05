#if os(Windows)
import ClaudeHopCore
import ClaudeHopWindows
import Foundation
import WinSDK

// Icon ClaudeHop trên khay hệ thống (Shell_NotifyIcon). Bấm trái hoặc phải để mở menu: danh sách tài
// khoản (bấm để đổi), lưu / thêm tài khoản, cửa sổ Manage Accounts, Settings, thoát. Logic dùng chung
// core (ProfileStore, AccountSwitcher) như bản macOS.
@MainActor
final class TrayApp: WindowHandler {
    private static let className = WindowsUpdater.trayWindowClass
    private static let callbackMessage = Win32.WM_APP + 1
    private static let iconID: UINT = 1

    // ID lệnh menu. Tài khoản: profileBase + vị trí trong danh sách.
    private enum Command: Int {
        case saveCurrent = 100
        case addAccount
        case manageAccounts
        case launchAtLogin
        case showDataFolder
        case about
        case quit
        case checkForUpdates
        case installUpdate
        case autoUpdateCheck
    }
    // Timer kiểm tra cập nhật: lần đầu sau 1 phút, sau đó mỗi giờ (UpdateState quyết mỗi ngày một lần).
    private static let updateTimerID: UINT_PTR = 2
    private static let NIN_BALLOONUSERCLICK: UInt16 = 0x0405
    private static let profileBase = 1000
    // Settings ▸ Language: languageBase + vị trí trong LanguagePreference.allCases.
    private static let languageBase = 200

    let store: ProfileStore
    let switcher: AccountSwitcher
    private var hwnd: HWND?
    private var taskbarCreatedMessage: UINT = 0
    private var menuProfiles: [Foundation.UUID] = []
    private var accountsWindow: AccountsWindow?
    // Bản mới tìm thấy (hiện mục "Update to …" trên menu) và trạng thái đang cài.
    private var availableRelease: SoftwareUpdate.Release?
    private var isCheckingForUpdates = false
    private var isUpdating = false

    init(store: ProfileStore, app: ClaudeAppController) {
        self.store = store
        self.switcher = AccountSwitcher(store: store, app: app, confirmForceQuit: {
            Dialog.ask(
                L("Claude Desktop is still running"),
                L("It may be waiting for a dialog or finishing a task. Force quit it to continue switching?")
            )
        })
        switcher.onStateChange = { [weak self] in self?.updateIcon() }
    }

    func start() {
        WindowRegistry.registerClass(Self.className)
        // Cửa sổ top-level ẩn (không dùng HWND_MESSAGE vì cần nhận broadcast "TaskbarCreated").
        hwnd = CreateWindowExW(
            Win32.WS_EX_TOOLWINDOW, wide(Self.className), wide("ClaudeHop"), Win32.WS_POPUP,
            0, 0, 0, 0, nil, nil, WindowRegistry.instance, nil
        )
        guard let hwnd else {
            WindowsLog.write("tray: CreateWindowExW failed, GetLastError \(GetLastError())")
            return
        }
        WindowRegistry.handlers[hwnd] = self
        Dialog.owner = hwnd
        taskbarCreatedMessage = RegisterWindowMessageW(wide("TaskbarCreated"))
        _ = SetTimer(hwnd, MainQueuePump.timerID, 30, nil)
        _ = SetTimer(hwnd, Self.updateTimerID, 60_000, nil)
        addIcon()
        WindowsLog.write("tray: started, Claude data \(ClaudeDesktop.dataDirectory.path), ClaudeHop data \(store.rootDirectory.path)")
    }

    // MARK: - Notify icon

    private func notifyData() -> NOTIFYICONDATAW {
        var data = NOTIFYICONDATAW()
        data.cbSize = DWORD(MemoryLayout<NOTIFYICONDATAW>.size)
        data.hWnd = hwnd
        data.uID = Self.iconID
        data.uFlags = Win32.NIF_MESSAGE | Win32.NIF_ICON | Win32.NIF_TIP
        data.uCallbackMessage = Self.callbackMessage
        data.hIcon = AppIcon.small
        copyWide(tooltip(), into: &data.szTip)
        return data
    }

    // Chép chuỗi vào mảng WCHAR cố định của NOTIFYICONDATAW (cắt bớt, luôn kết thúc bằng 0).
    private func copyWide<T>(_ text: String, into field: inout T) {
        withUnsafeMutableBytes(of: &field) { raw in
            let buffer = raw.bindMemory(to: WCHAR.self)
            guard !buffer.isEmpty else { return }
            let units = Array(text.utf16.prefix(buffer.count - 1)) + [0]
            for (index, unit) in units.enumerated() { buffer[index] = unit }
        }
    }

    private func addIcon() {
        var data = notifyData()
        if !Shell_NotifyIconW(Win32.NIM_ADD, &data) {
            WindowsLog.write("tray: Shell_NotifyIconW(NIM_ADD) failed")
        }
    }

    func updateIcon() {
        var data = notifyData()
        _ = Shell_NotifyIconW(Win32.NIM_MODIFY, &data)
    }

    private func removeIcon() {
        var data = notifyData()
        _ = Shell_NotifyIconW(Win32.NIM_DELETE, &data)
    }

    private func tooltip() -> String {
        if isUpdating { return "ClaudeHop\n" + L("Updating…") }
        if switcher.isBusy { return "ClaudeHop\n" + L("Switching account…") }
        guard let line = statusLine() else { return "ClaudeHop" }
        return "ClaudeHop\n" + line
    }

    private func statusLine() -> String? {
        if switcher.isBusy { return L("Switching account…") }
        if let current = switcher.currentProfile {
            return String(format: L("Signed in: %@"), current.name)
        }
        if let uuid = ClaudeDesktop.currentAccountUUID() {
            return String(format: L("Signed in: unsaved account (%@)"), String(uuid.prefix(8)))
        }
        return L("Claude: not signed in")
    }

    // MARK: - Messages

    func handle(_ hwnd: HWND, _ message: UINT, _ wParam: WPARAM, _ lParam: LPARAM) -> LRESULT? {
        switch message {
        case Win32.WM_TIMER where wParam == WPARAM(MainQueuePump.timerID):
            MainQueuePump.drain()
            return 0
        case Win32.WM_TIMER where wParam == WPARAM(Self.updateTimerID):
            _ = SetTimer(hwnd, Self.updateTimerID, 3_600_000, nil)
            autoCheckForUpdates()
            return 0
        case Self.callbackMessage:
            let event = UINT(loWord(lParam))
            if loWord(lParam) == Self.NIN_BALLOONUSERCLICK {
                showPendingUpdate()
            } else if event == Win32.WM_LBUTTONUP || event == Win32.WM_RBUTTONUP || event == Win32.WM_CONTEXTMENU {
                showMenu()
            }
            return 0
        case Win32.WM_COMMAND:
            perform(command: Int(loWord(wParam)))
            return 0
        case Win32.WM_DESTROY:
            removeIcon()
            PostQuitMessage(0)
            return 0
        case taskbarCreatedMessage where taskbarCreatedMessage != 0:
            // Explorer khởi động lại: thêm lại icon.
            addIcon()
            return 0
        default:
            return nil
        }
    }

    // MARK: - Menu

    private func showMenu() {
        guard let hwnd, let menu = CreatePopupMenu() else { return }
        defer { DestroyMenu(menu) }
        // CLI có thể đã đổi danh sách tài khoản trong lúc tray đang chạy.
        store.reloadIfChanged()
        let busy = switcher.isBusy
        let current = switcher.currentProfile
        let currentUUID = ClaudeDesktop.currentAccountUUID()

        if let release = availableRelease {
            append(menu, String(format: L("Update to %@…"), release.version), id: Command.installUpdate.rawValue,
                   flags: isUpdating ? Win32.MF_GRAYED : Win32.MF_DEFAULT)
            appendSeparator(menu)
        }
        if let line = statusLine() { append(menu, line, flags: Win32.MF_GRAYED) }
        appendSeparator(menu)

        menuProfiles = store.profiles.map(\.id)
        if store.profiles.isEmpty {
            append(menu, L("No saved accounts yet"), flags: Win32.MF_GRAYED)
        }
        for (index, profile) in store.profiles.enumerated() {
            let title = profile.id == store.masterProfileID ? String(format: L("%@ (master)"), profile.name) : profile.name
            var flags = busy ? Win32.MF_GRAYED : 0
            if profile.accountUUID != nil, profile.accountUUID == currentUUID { flags |= Win32.MF_CHECKED }
            append(menu, title, id: Self.profileBase + index, flags: flags)
        }
        appendSeparator(menu)

        let saveTitle = current == nil ? L("Save Current Account…") : L("Rename Current Account…")
        append(menu, saveTitle, id: Command.saveCurrent.rawValue,
               flags: busy || (current == nil && currentUUID == nil) ? Win32.MF_GRAYED : 0)
        append(menu, L("Add Account…"), id: Command.addAccount.rawValue, flags: busy ? Win32.MF_GRAYED : 0)
        append(menu, L("Manage Accounts…"), id: Command.manageAccounts.rawValue)
        appendSeparator(menu)

        if let settings = CreatePopupMenu() {
            if let languages = languageMenu() {
                _ = AppendMenuW(settings, Win32.MF_POPUP, UINT_PTR(UInt(bitPattern: Int(bitPattern: languages))), wide(L("Language")))
                appendSeparator(settings)
            }
            append(settings, L("Launch at Login"), id: Command.launchAtLogin.rawValue,
                   flags: LaunchAtLogin.isEnabled ? Win32.MF_CHECKED : 0)
            append(settings, L("Check for Updates Automatically"), id: Command.autoUpdateCheck.rawValue,
                   flags: UpdateState.load().autoCheck ? Win32.MF_CHECKED : 0)
            append(settings, L("Show Data Folder"), id: Command.showDataFolder.rawValue)
            _ = AppendMenuW(menu, Win32.MF_POPUP, UINT_PTR(UInt(bitPattern: Int(bitPattern: settings))), wide(L("Settings")))
        }
        append(menu, L("Check for Updates…"), id: Command.checkForUpdates.rawValue,
               flags: isUpdating || isCheckingForUpdates ? Win32.MF_GRAYED : 0)
        append(menu, L("About"), id: Command.about.rawValue)
        append(menu, L("Quit"), id: Command.quit.rawValue)

        var point = POINT()
        _ = GetCursorPos(&point)
        // Bắt buộc theo tài liệu Shell_NotifyIcon: đưa cửa sổ lên trước để menu tự đóng khi bấm ra ngoài.
        _ = SetForegroundWindow(hwnd)
        _ = TrackPopupMenu(menu, Win32.TPM_RIGHTBUTTON | Win32.TPM_BOTTOMALIGN, point.x, point.y, 0, hwnd, nil)
        _ = PostMessageW(hwnd, Win32.WM_NULL, 0, 0)
    }

    // "System Default" theo ngôn ngữ hiển thị của Windows; tên các ngôn ngữ ghi bằng chính ngôn ngữ đó
    // (không dịch), như bản macOS. Mục đang chọn có dấu chọn.
    private func languageMenu() -> HMENU? {
        guard let menu = CreatePopupMenu() else { return nil }
        let current = Localization.shared.preference
        for (index, preference) in LanguagePreference.allCases.enumerated() {
            let title: String
            switch preference {
            case .system: title = L("System Default")
            case .fixed(let language): title = language.nativeName
            }
            append(menu, title, id: Self.languageBase + index, flags: preference == current ? Win32.MF_CHECKED : 0)
            if preference == .system { appendSeparator(menu) }
        }
        return menu
    }

    private func append(_ menu: HMENU, _ title: String, id: Int = 0, flags: UINT = 0) {
        // "&" trong tên tài khoản là ký tự gạch chân phím tắt của menu: nhân đôi để hiện đúng.
        let text = title.replacingOccurrences(of: "&", with: "&&")
        _ = AppendMenuW(menu, Win32.MF_STRING | flags, UINT_PTR(id), wide(text))
    }

    private func appendSeparator(_ menu: HMENU) {
        _ = AppendMenuW(menu, Win32.MF_SEPARATOR, 0, nil)
    }

    // MARK: - Commands

    private func perform(command id: Int) {
        if id >= Self.profileBase {
            let index = id - Self.profileBase
            guard index < menuProfiles.count,
                  let profile = store.profiles.first(where: { $0.id == menuProfiles[index] })
            else { return }
            run { try await self.switcher.switchTo(profile) }
            return
        }
        let languages = LanguagePreference.allCases
        if (Self.languageBase..<Self.languageBase + languages.count).contains(id) {
            chooseLanguage(languages[id - Self.languageBase])
            return
        }
        switch Command(rawValue: id) {
        case .saveCurrent: saveCurrent()
        case .addAccount: addAccount()
        case .manageAccounts: showAccountsWindow()
        case .launchAtLogin:
            do { try LaunchAtLogin.set(!LaunchAtLogin.isEnabled) } catch { Dialog.showError(error) }
        case .showDataFolder:
            _ = ShellExecuteW(nil, wide("open"), wide(nativePath(store.rootDirectory)), nil, nil, Win32.SW_SHOWNORMAL)
        case .about:
            let credits = String(format: L("Created by %@"), "Xuan Linh Nguyen")
                + "\n" + L("Switch between Claude Desktop accounts while sharing sessions.")
            Dialog.message(credits, title: L("About ClaudeHop"), flags: Win32.MB_OK | Win32.MB_ICONINFORMATION)
        case .quit:
            quit()
        case .checkForUpdates:
            checkForUpdatesManually()
        case .installUpdate:
            showPendingUpdate()
        case .autoUpdateCheck:
            var state = UpdateState.load()
            state.autoCheck.toggle()
            state.save()
        case nil:
            break
        }
    }

    // Có hiệu lực ngay: menu dựng lại mỗi lần mở; tooltip và cửa sổ Manage Accounts (nếu đang mở)
    // vẽ lại chữ ở đây.
    private func chooseLanguage(_ preference: LanguagePreference) {
        Localization.shared.preference = preference
        // Ghi ngay ra %LOCALAPPDATA%\ClaudeHop.plist (corelibs không tự ghi) để CLI và lần mở sau thấy.
        _ = Localization.sharedDefaults.synchronize()
        WindowsLog.write("tray: language \(preference.rawValue) -> \(Localization.shared.language.rawValue)")
        updateIcon()
        accountsWindow?.reload()
    }

    private func saveCurrent() {
        let current = switcher.currentProfile
        guard let name = Prompt.run(
            title: current == nil ? L("Save Current Account") : L("Rename Current Account"),
            message: L("Give this Claude account a name (for example: Personal, Work)."),
            defaultValue: current?.name ?? ""
        ) else { return }
        if let current {
            perform { try self.store.rename(current, to: name) }
        } else {
            run { try await self.switcher.saveCurrentLogin(name: name) }
        }
    }

    private func addAccount() {
        guard Dialog.confirm(
            L("Add another Claude account"),
            L("Claude Desktop will restart on the sign-in screen. Your current account is saved first, so you can switch back at any time. After signing in, choose \"Save Current Account…\" in this menu.")
        ) else { return }
        run { try await self.switcher.addAccount() }
    }

    private func showAccountsWindow() {
        if accountsWindow == nil {
            accountsWindow = AccountsWindow(store: store, isBusy: { [unowned self] in self.switcher.isBusy }, actions: .init(
                chooseMaster: { [unowned self] in self.chooseSessionMaster($0) },
                stopSync: { [unowned self] in self.stopSessionSync() },
                rename: { [unowned self] in self.renameProfile($0) },
                delete: { [unowned self] in self.deleteProfile($0) },
                move: { [unowned self] profile, offset in self.perform { try self.store.move(profile, by: offset) } },
                setOptions: { [unowned self] profile, options in
                    self.perform { try self.store.setSyncOptions(options, for: profile) }
                }
            ))
        }
        accountsWindow?.show()
    }

    private func renameProfile(_ profile: Profile) {
        guard let name = Prompt.run(title: L("Rename Account"), message: "", defaultValue: profile.name) else { return }
        perform { try self.store.rename(profile, to: name) }
    }

    private func deleteProfile(_ profile: Profile) {
        guard Dialog.confirm(
            String(format: L("Delete \"%@\"?"), profile.name),
            L("Only the saved sign-in is removed from ClaudeHop. Chats and Claude Code sessions stay in Claude. If this account is currently signed in, it stays signed in.")
        ) else { return }
        run { try await self.switcher.delete(profile) }
    }

    private func chooseSessionMaster(_ profile: Profile) {
        guard profile.id != store.masterProfileID else { return }
        guard Dialog.confirm(
            String(format: L("Sync from \"%@\"?"), profile.name),
            L("This account becomes the master. Every other saved account gets the sessions, sidebar sections and Claude settings that are ticked for it in Manage Accounts. Sessions are copied between accounts each time you switch, and files that get replaced are kept in ClaudeHop's data folder. Claude Desktop will quit while this runs.")
        ) else {
            accountsWindow?.reload()
            return
        }
        run { try await self.switcher.setSessionMaster(profile) }
    }

    private func stopSessionSync() {
        guard Dialog.confirm(
            L("Stop syncing sessions?"),
            L("Each account gets its own copy of the sessions it can see now, and new sessions stop being shared. Claude Desktop will quit while this runs.")
        ) else { return }
        run { try await self.switcher.setSessionMaster(nil) }
    }

    // MARK: - Updates

    // Mỗi giờ: tới lịch (mỗi ngày một lần, lỗi thì 6 giờ sau) thì hỏi GitHub; có bản mới thì hiện mục
    // trên menu và báo bằng bong bóng một lần cho mỗi version. Chỉ cài khi người dùng đồng ý.
    private func autoCheckForUpdates() {
        guard !isCheckingForUpdates, !isUpdating, UpdateState.load().isDue() else { return }
        checkForUpdates { [weak self] outcome in
            guard let self, case .update(let release) = outcome else { return }
            var state = UpdateState.load()
            guard state.lastNotifiedVersion != release.version else { return }
            state.lastNotifiedVersion = release.version
            state.save()
            self.showBalloon(title: String(format: L("ClaudeHop %@ is available"), release.version),
                             text: L("Click to see what's new and update."))
        }
    }

    private func checkForUpdatesManually() {
        checkForUpdates { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .upToDate(let version):
                Dialog.message(String(format: L("Version %@ is the newest version."), version),
                               title: L("ClaudeHop is up to date"), flags: Win32.MB_OK | Win32.MB_ICONINFORMATION)
            case .failed(let reason):
                Dialog.message(reason, title: L("Couldn't check for updates"), flags: Win32.MB_OK | Win32.MB_ICONWARNING)
            case .update(let release):
                self.presentUpdate(release)
            }
        }
    }

    private func checkForUpdates(_ done: @escaping @MainActor (SoftwareUpdate.Outcome) -> Void) {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        Task { @MainActor in
            let outcome = await SoftwareUpdate.check(repository: BuildInfo.updateRepository, currentVersion: BuildInfo.version)
            self.isCheckingForUpdates = false
            var state = UpdateState.load()
            state.record(outcome)
            state.save()
            WindowsLog.write("tray: update check \(outcome)")
            switch outcome {
            case .update(let release): self.availableRelease = release
            case .upToDate: self.availableRelease = nil
            case .failed: break
            }
            done(outcome)
        }
    }

    private func showPendingUpdate() {
        if let availableRelease { presentUpdate(availableRelease) } else { checkForUpdatesManually() }
    }

    // Lý do không tự cài được (nil = cài được): bản build không có khoá, release thiếu gói/chữ ký, hoặc
    // không phải bản cài từ gói release (vd chạy trong .build).
    private func installBlocker(_ release: SoftwareUpdate.Release) -> Error? {
        guard let installer = UpdateInstaller.forRunningBuild() else { return SoftwareUpdate.Failure.notConfigured }
        guard release.hasSignedPackage else { return SoftwareUpdate.Failure.missingPackage }
        do { try installer.checkInstallable() } catch { return error }
        return nil
    }

    private func presentUpdate(_ release: SoftwareUpdate.Release) {
        let title = String(format: L("ClaudeHop %@ is available"), release.version)
        var text = String(format: L("You have version %@."), BuildInfo.version)
        if let notes = release.notes { text += "\n\n" + notes }
        if let blocker = installBlocker(release) {
            text += "\n\n" + L("This update can't be installed automatically. Download it from the release page.")
                + "\n(" + blocker.localizedDescription + ")\n\n" + L("Open the release page?")
            if Dialog.message(text, title: title, flags: Win32.MB_OKCANCEL | Win32.MB_ICONINFORMATION) == Win32.IDOK_RESULT {
                openPage(release.pageURL)
            }
            return
        }
        text += "\n\n" + L("Install it now? ClaudeHop restarts when the update is done.")
        if Dialog.message(text, title: title, flags: Win32.MB_YESNO | Win32.MB_ICONQUESTION) == Win32.IDYES_RESULT {
            install(release)
        }
    }

    private func install(_ release: SoftwareUpdate.Release) {
        // Không thay file giữa lúc đang đổi tài khoản (Claude đang tắt, file đang được chép).
        guard !switcher.isBusy, !isUpdating else {
            Dialog.message(L("Wait until the account switch finishes, then try again."), flags: Win32.MB_OK | Win32.MB_ICONWARNING)
            return
        }
        guard let installer = UpdateInstaller.forRunningBuild() else { return }
        isUpdating = true
        updateIcon()
        Task { @MainActor in
            do {
                let staged = try await installer.prepare(release)
                try WindowsUpdater.launchSwap(installDirectory: installer.installDirectory, staged: staged,
                                              waitFor: [], relaunchTray: true)
                WindowsLog.write("tray: installing \(release.version), quitting so the files can be replaced")
                self.quit()
            } catch {
                self.isUpdating = false
                self.updateIcon()
                WindowsLog.write("tray: update failed: \(error)")
                let text = error.localizedDescription + "\n\n" + L("Open the release page?")
                if Dialog.message(text, title: L("Update failed"), flags: Win32.MB_OKCANCEL | Win32.MB_ICONWARNING) == Win32.IDOK_RESULT {
                    self.openPage(release.pageURL)
                }
            }
        }
    }

    private func openPage(_ url: URL) {
        _ = ShellExecuteW(nil, wide("open"), wide(url.absoluteString), nil, nil, Win32.SW_SHOWNORMAL)
    }

    // Bong bóng thông báo của icon khay; bấm vào thì hiện hộp thoại cập nhật (NIN_BALLOONUSERCLICK).
    private func showBalloon(title: String, text: String) {
        var data = notifyData()
        data.uFlags = Win32.NIF_INFO
        data.dwInfoFlags = 0x1 // NIIF_INFO
        copyWide(text, into: &data.szInfo)
        copyWide(title, into: &data.szInfoTitle)
        _ = Shell_NotifyIconW(Win32.NIM_MODIFY, &data)
    }

    private func quit() {
        accountsWindow?.close()
        if let hwnd { DestroyWindow(hwnd) } else { PostQuitMessage(0) }
    }

    // MARK: - Helpers

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        updateIcon()
        accountsWindow?.reload()
        Task { @MainActor in
            do {
                try await work()
            } catch is CancellationError {
                // Người dùng đã huỷ.
            } catch {
                Dialog.showError(error)
            }
            self.updateIcon()
            self.accountsWindow?.reload()
        }
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            Dialog.showError(error)
        }
        updateIcon()
        accountsWindow?.reload()
    }
}
#endif
