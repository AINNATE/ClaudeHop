import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = ProfileStore.shared
    private lazy var switcher = AccountSwitcher(store: store)
    private var statusItem: NSStatusItem!
    private var refreshTimer: Timer?
    private var updateTimer: Timer?
    // Bản mới tìm thấy ở lần kiểm tra gần nhất (giữ trong bộ nhớ để cài mà không phải hỏi lại).
    private var availableRelease: UpdateCheck.Release?
    private var isUpdating = false

    // Tuỳ chọn giao diện của riêng máy này nên để trong UserDefaults, không lẫn vào settings.json
    // (cài đặt đồng bộ). Mặc định hiện tên tài khoản cạnh icon.
    private static let showNameKey = "showAccountNameInMenuBar"
    private var showsAccountName: Bool {
        get { UserDefaults.standard.object(forKey: Self.showNameKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.showNameKey) }
    }

    // Icon template vẽ từ logo (Resources/Icon/MenuBarIcon.svg); thiếu file thì dùng symbol hệ thống.
    private lazy var menuBarIcon: NSImage? = {
        let image = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "person.2.circle", accessibilityDescription: nil)
        image?.size = NSSize(width: 18, height: 18)
        image?.isTemplate = true
        image?.accessibilityDescription = "ClaudeHop"
        return image
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        switcher.onStateChange = { [weak self] in self?.updateStatusButton() }
        updateStatusButton()

        // Cập nhật tên tài khoản trên thanh menu khi người dùng đăng nhập/đăng xuất trong Claude.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateStatusButton() }
        }

        if !ClaudeDesktop.isInstalled {
            showError(ClaudeDesktopError.appNotFound)
        }

        // Tự kiểm tra cập nhật: lúc mở app và mỗi giờ một lần; việc có hỏi GitHub hay không do
        // UpdateCheck.shouldAutoCheck quyết (mỗi ngày một lần, lỗi thì thử lại sau 6 giờ).
        maybeAutoCheckForUpdates()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.maybeAutoCheckForUpdates() }
        }
    }

    // MARK: - Status bar

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        button.image = switcher.isBusy
            ? NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "ClaudeHop")
            : menuBarIcon
        let label: String
        if switcher.isBusy {
            label = L("Switching…")
        } else {
            label = switcher.currentProfile?.name ?? ""
        }
        // Ẩn tên: chỉ còn icon; tên vẫn xem được khi rê chuột và ở dòng đầu menu.
        button.title = showsAccountName && !label.isEmpty ? " " + label : ""
        button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = label.isEmpty ? "ClaudeHop" : "ClaudeHop — " + label
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let currentUUID = ClaudeDesktop.currentAccountUUID()
        let current = store.profile(forAccountUUID: currentUUID)
        let busy = switcher.isBusy

        if busy {
            menu.addItem(disabledItem(L("Switching account…")))
        } else if let current {
            menu.addItem(disabledItem(String(format: L("Signed in: %@"), current.name)))
        } else if let currentUUID {
            menu.addItem(disabledItem(String(format: L("Signed in: unsaved account (%@)"), String(currentUUID.prefix(8)))))
        } else {
            menu.addItem(disabledItem(L("Claude: not signed in")))
        }
        menu.addItem(.separator())

        if store.profiles.isEmpty {
            menu.addItem(disabledItem(L("No saved accounts yet")))
        }
        for profile in store.profiles {
            let title = profile.id == store.masterProfileID ? String(format: L("%@ (master)"), profile.name) : profile.name
            let item = NSMenuItem(title: title, action: #selector(switchProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.id
            item.state = profile.id == current?.id ? .on : .off
            item.isEnabled = !busy
            item.toolTip = String(format: L("Saved %@"), profile.savedAt.formatted(date: .abbreviated, time: .shortened))
            menu.addItem(item)
        }
        menu.addItem(.separator())

        if currentUUID != nil {
            let title = current == nil ? L("Save Current Account…") : L("Rename Current Account…")
            let save = NSMenuItem(title: title, action: #selector(saveCurrent), keyEquivalent: "s")
            save.target = self
            save.isEnabled = !busy
            menu.addItem(save)
        }

        let add = NSMenuItem(title: L("Add Account…"), action: #selector(addAccount), keyEquivalent: "n")
        add.target = self
        add.isEnabled = !busy
        menu.addItem(add)

        let manage = NSMenuItem(title: L("Manage Accounts"), action: nil, keyEquivalent: "")
        manage.submenu = buildManageMenu(busy: busy)
        manage.isEnabled = !store.profiles.isEmpty
        menu.addItem(manage)
        menu.addItem(.separator())

        // Chỉ hiện khi có bản mới đang chờ: lối tắt duy nhất của phần cập nhật trên menu chính.
        if let pending = UpdatePreferences.pendingVersion {
            let update = NSMenuItem(title: String(format: L("Update to %@…"), pending), action: #selector(showPendingUpdate), keyEquivalent: "")
            update.target = self
            update.isEnabled = !isUpdating
            update.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
            menu.addItem(update)
        }

        let sync = NSMenuItem(title: L("Session Sync"), action: nil, keyEquivalent: "")
        sync.submenu = buildSyncMenu(busy: busy)
        menu.addItem(sync)

        let settings = NSMenuItem(title: L("Settings"), action: nil, keyEquivalent: "")
        settings.submenu = buildSettingsMenu()
        menu.addItem(settings)
        menu.addItem(.separator())

        let about = NSMenuItem(title: L("About ClaudeHop"), action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: L("Quit ClaudeHop"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    // Các tuỳ chọn của riêng máy này và phần cập nhật, gom một chỗ cho menu chính gọn.
    private func buildSettingsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let showName = NSMenuItem(title: L("Show Account Name in Menu Bar"), action: #selector(toggleShowAccountName), keyEquivalent: "")
        showName.target = self
        showName.state = showsAccountName ? .on : .off
        menu.addItem(showName)

        let loginItem = NSMenuItem(title: L("Launch at Login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(.separator())

        let configured = UpdateCheck.repository != nil
        let autoCheck = NSMenuItem(title: L("Check for Updates Automatically"), action: #selector(toggleAutoUpdateCheck), keyEquivalent: "")
        autoCheck.target = self
        autoCheck.state = UpdatePreferences.autoCheck ? .on : .off
        autoCheck.isEnabled = configured
        menu.addItem(autoCheck)

        let check = NSMenuItem(title: isUpdating ? L("Updating…") : L("Check for Updates…"), action: #selector(checkForUpdatesManually), keyEquivalent: "")
        check.target = self
        check.isEnabled = configured && !isUpdating
        if UpdatePreferences.lastSuccessAt > 0 {
            check.toolTip = String(format: L("Last checked %@"), Date(timeIntervalSince1970: UpdatePreferences.lastSuccessAt).formatted(date: .abbreviated, time: .shortened))
        }
        menu.addItem(check)
        menu.addItem(.separator())

        let folder = NSMenuItem(title: L("Show Data Folder"), action: #selector(showDataFolder), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)
        return menu
    }

    private func buildManageMenu(busy: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, profile) in store.profiles.enumerated() {
            let sub = NSMenu()
            sub.autoenablesItems = false
            sub.addItem(actionItem(L("Rename…"), #selector(renameProfile(_:)), profile))
            let up = actionItem(L("Move Up"), #selector(moveProfileUp(_:)), profile)
            up.isEnabled = index > 0
            sub.addItem(up)
            let down = actionItem(L("Move Down"), #selector(moveProfileDown(_:)), profile)
            down.isEnabled = index < store.profiles.count - 1
            sub.addItem(down)
            sub.addItem(.separator())
            let delete = actionItem(L("Delete…"), #selector(deleteProfile(_:)), profile)
            delete.isEnabled = !busy
            sub.addItem(delete)

            let item = NSMenuItem(title: profile.name, action: nil, keyEquivalent: "")
            item.submenu = sub
            menu.addItem(item)
        }
        return menu
    }

    // Mọi thứ về đồng bộ giữa các tài khoản: chọn master, đồng bộ section sidebar, dừng đồng bộ.
    private func buildSyncMenu(busy: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(disabledItem(L("Session Master")))
        if store.profiles.isEmpty {
            menu.addItem(disabledItem(L("No saved accounts yet")))
        }
        for profile in store.profiles {
            let item = actionItem(profile.name, #selector(chooseSessionMaster(_:)), profile)
            item.state = profile.id == store.masterProfileID ? .on : .off
            item.isEnabled = !busy && profile.accountUUID != nil
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let syncing = store.masterProfileID != nil
        let settingsSync = NSMenuItem(title: L("Sync Claude Settings from Master"), action: #selector(toggleSettingsSync), keyEquivalent: "")
        settingsSync.target = self
        settingsSync.state = store.syncsSettings ? .on : .off
        settingsSync.isEnabled = !busy && syncing
        settingsSync.toolTip = L("Permission modes, auto mode consent, preferred editor, dismissed tips and other Claude preferences are copied from the master each time you switch to another account.")
        menu.addItem(settingsSync)

        let sidebarSync = NSMenuItem(title: L("Sync Sidebar Sections from Master"), action: #selector(toggleSidebarSync), keyEquivalent: "")
        sidebarSync.target = self
        sidebarSync.state = store.syncsSidebar ? .on : .off
        sidebarSync.isEnabled = !busy && syncing
        menu.addItem(sidebarSync)
        menu.addItem(.separator())

        let stopSync = NSMenuItem(title: L("Stop Session Sync…"), action: #selector(stopSessionSync), keyEquivalent: "")
        stopSync.target = self
        stopSync.isEnabled = !busy && syncing
        menu.addItem(stopSync)
        return menu
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, _ profile: Profile) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = profile.id
        return item
    }

    private func profile(from sender: NSMenuItem) -> Profile? {
        guard let id = sender.representedObject as? UUID else { return nil }
        return store.profiles.first { $0.id == id }
    }

    // MARK: - Actions

    @objc private func switchProfile(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender) else { return }
        switchTo(profile)
    }

    private func switchTo(_ profile: Profile) {
        run { try await self.switcher.switchTo(profile) }
    }

    @objc private func saveCurrent() {
        let current = switcher.currentProfile
        guard let name = promptForName(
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

    @objc private func addAccount() {
        let alert = NSAlert()
        alert.messageText = L("Add another Claude account")
        alert.informativeText = L("Claude Desktop will restart on the sign-in screen. Your current account is saved first, so you can switch back at any time. After signing in, choose \"Save Current Account…\" in this menu.")
        alert.addButton(withTitle: L("Continue"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        run { try await self.switcher.addAccount() }
    }

    @objc private func renameProfile(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender),
              let name = promptForName(title: L("Rename Account"), message: "", defaultValue: profile.name)
        else { return }
        perform { try self.store.rename(profile, to: name) }
    }

    @objc private func moveProfileUp(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender) else { return }
        perform { try self.store.move(profile, by: -1) }
    }

    @objc private func moveProfileDown(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender) else { return }
        perform { try self.store.move(profile, by: 1) }
    }

    @objc private func deleteProfile(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(format: L("Delete \"%@\"?"), profile.name)
        alert.informativeText = L("Only the saved sign-in is removed from ClaudeHop. Chats and Claude Code sessions stay in Claude. If this account is currently signed in, it stays signed in.")
        alert.addButton(withTitle: L("Delete"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        run { try await self.switcher.delete(profile) }
    }

    // Chọn master như nút radio: bấm lại master hiện tại không làm gì (dừng đồng bộ có mục riêng).
    @objc private func chooseSessionMaster(_ sender: NSMenuItem) {
        guard let profile = profile(from: sender), profile.id != store.masterProfileID else { return }
        let alert = NSAlert()
        alert.messageText = String(format: L("Sync all sessions from \"%@\"?"), profile.name)
        alert.informativeText = L("Every other saved account will see the same Claude Code and Cowork sessions as this account. Sessions are copied between accounts each time you switch, and files that get replaced are kept in ClaudeHop's data folder. Claude Desktop will quit while this runs.")
        alert.addButton(withTitle: L("Sync"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        run { try await self.switcher.setSessionMaster(profile) }
    }

    @objc private func stopSessionSync() {
        let alert = NSAlert()
        alert.messageText = L("Stop syncing sessions?")
        alert.informativeText = L("Each account gets its own copy of the sessions it can see now, and new sessions stop being shared. Claude Desktop will quit while this runs.")
        alert.addButton(withTitle: L("Stop Sync"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        run { try await self.switcher.setSessionMaster(nil) }
    }

    // Chỉ đổi cài đặt; có hiệu lực từ lần đổi tài khoản kế tiếp nên không cần thoát Claude.
    @objc private func toggleSettingsSync() {
        perform { try self.store.setSettingsSync(!self.store.syncsSettings) }
    }

    @objc private func toggleSidebarSync() {
        perform { try self.store.setSidebarSync(!self.store.syncsSidebar) }
    }

    @objc private func showDataFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.rootDirectory])
    }

    // MARK: - Updates

    private func maybeAutoCheckForUpdates() {
        guard UpdatePreferences.autoCheck, UpdateCheck.repository != nil, !isUpdating else { return }
        let now = Date().timeIntervalSince1970
        guard UpdateCheck.shouldAutoCheck(now: now, lastSuccessAt: UpdatePreferences.lastSuccessAt,
                                          lastAttemptAt: UpdatePreferences.lastAttemptAt) else { return }
        UpdatePreferences.lastAttemptAt = now
        Task { @MainActor in
            let outcome = await UpdateCheck.check()
            if case .failed(let reason) = outcome {
                NSLog("ClaudeHop: update check failed: %@", reason)
                return
            }
            UpdatePreferences.lastSuccessAt = now
            guard case .update(let release) = outcome else { return }
            record(release)
            // Mỗi bản chỉ báo một lần; mục "Cập nhật lên…" trên menu thì còn đến khi cài.
            guard UpdatePreferences.lastNotifiedVersion != release.version else { return }
            UpdatePreferences.lastNotifiedVersion = release.version
            UpdateNotifier.post(version: release.version) { self.showPendingUpdate() }
        }
    }

    private func record(_ release: UpdateCheck.Release) {
        availableRelease = release
        UpdatePreferences.pendingVersion = release.version
    }

    @objc private func checkForUpdatesManually() {
        Task { @MainActor in
            let outcome = await UpdateCheck.check()
            switch outcome {
            case .update(let release):
                UpdatePreferences.lastSuccessAt = Date().timeIntervalSince1970
                record(release)
                presentUpdate(release)
            case .upToDate(let version):
                UpdatePreferences.lastSuccessAt = Date().timeIntervalSince1970
                UpdatePreferences.pendingVersion = nil
                availableRelease = nil
                let alert = NSAlert()
                alert.messageText = L("ClaudeHop is up to date")
                alert.informativeText = String(format: L("Version %@ is the newest version."), version)
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            case .failed(let reason):
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L("Couldn't check for updates")
                alert.informativeText = reason
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    // Bấm thông báo hoặc mục "Cập nhật lên…": bản đã có trong bộ nhớ thì mở luôn, không thì hỏi lại GitHub.
    @objc private func showPendingUpdate() {
        if let availableRelease, availableRelease.version == UpdatePreferences.pendingVersion {
            presentUpdate(availableRelease)
        } else {
            checkForUpdatesManually()
        }
    }

    private func presentUpdate(_ release: UpdateCheck.Release) {
        let canInstall = UpdateCheck.publicKey != nil && release.zipURL != nil && release.signatureURL != nil
        let alert = NSAlert()
        alert.messageText = String(format: L("ClaudeHop %@ is available"), release.version)
        var info = String(format: L("You have version %@."), UpdateCheck.currentVersion())
        if let notes = release.notes { info += "\n\n" + notes }
        if !canInstall { info += "\n\n" + L("This update can't be installed automatically. Download it from the release page.") }
        alert.informativeText = info
        alert.addButton(withTitle: canInstall ? L("Update Now") : L("Open Release Page"))
        alert.addButton(withTitle: L("Later"))
        if canInstall { alert.addButton(withTitle: L("Release Notes")) }
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if canInstall { install(release) } else { NSWorkspace.shared.open(release.pageURL) }
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    private func install(_ release: UpdateCheck.Release) {
        // Không thay app giữa lúc đang đổi tài khoản (Claude đang tắt, file đang được chép).
        guard !switcher.isBusy, !isUpdating else {
            showError(SelfUpdaterError.refused(L("Wait until the account switch finishes, then try again.")))
            return
        }
        isUpdating = true
        Task { @MainActor in
            defer { isUpdating = false }
            do {
                try await SelfUpdater.install(release)
                UpdatePreferences.pendingVersion = nil
                SelfUpdater.relaunch()
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L("Update failed")
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: L("Open Release Page"))
                alert.addButton(withTitle: L("Close"))
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
            }
        }
    }

    @objc private func toggleAutoUpdateCheck() {
        UpdatePreferences.autoCheck.toggle()
        if UpdatePreferences.autoCheck { maybeAutoCheckForUpdates() }
    }

    @objc private func toggleShowAccountName() {
        showsAccountName.toggle()
        updateStatusButton()
    }

    // Bảng About chuẩn của macOS: tên, icon, version (CFBundleShortVersionString + build) và
    // bản quyền lấy từ Info.plist; phần credits ghi tác giả và mô tả ngắn.
    @objc private func showAbout() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let credits = String(format: L("Created by %@"), "Xuan Linh Nguyen")
            + "\n" + L("Switch between Claude Desktop accounts while sharing sessions.")
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: credits, attributes: attributes),
        ])
    }

    @objc private func toggleLaunchAtLogin() {
        perform {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        }
    }

    // MARK: - Helpers

    private func run(_ work: @escaping () async throws -> Void) {
        Task { @MainActor in
            do {
                try await work()
            } catch is CancellationError {
                // Người dùng đã huỷ.
            } catch {
                showError(error)
            }
            updateStatusButton()
        }
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            showError(error)
        }
        updateStatusButton()
    }

    private func promptForName(title: String, message: String, defaultValue: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultValue
        field.placeholderString = L("Account name")
        alert.accessoryView = field
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("ClaudeHop")
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
