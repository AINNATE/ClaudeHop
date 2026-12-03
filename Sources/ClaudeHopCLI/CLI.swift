import ClaudeHopCore
import Foundation

// CLI `claudehop`: lớp nền trên Linux/Windows (giao diện tray chỉ gọi lại CLI), cũng chạy được trên
// macOS. Mọi lệnh đi qua ProfileStore/AccountSwitcher của core, nên hành vi đồng bộ giống hệt app.
@MainActor
public struct CLI {
    // Version của bản build (scripts/stamp-version.sh ghi vào BuildInfo).
    public static var version: String { BuildInfo.version }

    public var store: ProfileStore
    public var app: ClaudeAppController
    // Ghi ra stdout / stderr (test thay bằng bộ đệm).
    public var out: (String) -> Void
    public var err: (String) -> Void
    // Đọc một dòng trả lời khi hỏi xác nhận (nil = không hỏi được, coi như "không").
    public var ask: (String) -> String?

    public init(
        store: ProfileStore = .shared,
        app: ClaudeAppController,
        out: @escaping (String) -> Void = { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) },
        err: @escaping (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) },
        ask: @escaping (String) -> String? = CLI.askOnTerminal
    ) {
        self.store = store
        self.app = app
        self.out = out
        self.err = err
        self.ask = ask
    }

    // Hỏi trên terminal; không có terminal (chạy từ tray, script) thì không hỏi.
    nonisolated public static func askOnTerminal(_ question: String) -> String? {
        guard isatty(0) != 0 else { return nil }
        FileHandle.standardError.write(Data((question + " ").utf8))
        return readLine()
    }

    // Trạng thái của một lần chạy: hỏi buộc tắt mà không có ai trả lời (chạy từ tray/script).
    final class RunState {
        var forceQuitUnanswered = false
    }
    private let state = RunState()

    public enum Failure: Error {
        case usage(String)
        case message(String)
    }

    struct Options {
        var json = false
        var launch = true
        var force = false
        var yes = false
        var check = false
        var ifDue = false
        var positional: [String] = []
        var named: [String: String] = [:]
    }

    // Chạy một lệnh; trả về exit code (0 = thành công, 1 = lỗi, 2 = sai cú pháp, 3 = Claude không
    // chịu thoát và không hỏi được người dùng: chạy lại với --force để buộc tắt).
    public func run(_ arguments: [String]) async -> Int32 {
        state.forceQuitUnanswered = false
        do {
            try await dispatch(arguments)
            return 0
        } catch Failure.usage(let text) {
            err(text)
            err(L("Run \"claudehop help\" to see every command."))
            return 2
        } catch Failure.message(let text) {
            err(text)
            return 1
        } catch is CancellationError {
            if state.forceQuitUnanswered {
                err(L("Claude Desktop did not quit in time. Run the command again with --force to force quit it."))
                return 3
            }
            err(L("Cancelled."))
            return 1
        } catch {
            // Lỗi từ core: trên Linux/Windows L() của core chưa theo LANG, tra lại bảng dịch ở đây.
            err(localizedString(error.localizedDescription))
            return 1
        }
    }

    private func dispatch(_ arguments: [String]) async throws {
        guard let command = arguments.first else {
            out(Self.usage)
            return
        }
        let options = try parse(Array(arguments.dropFirst()))
        switch command {
        case "help", "-h", "--help":
            out(Self.usage)
        case "tray-strings":
            try printJSON(Self.trayStrings)
        case "version", "--version":
            out("claudehop " + Self.version)
        case "list", "ls":
            try printState(options, verbose: false)
        case "status":
            try printState(options, verbose: true)
        case "switch", "use":
            let target = try profile(named: try single(options, L("Which account? Give its name or number from \"claudehop list\".")))
            let switcher = makeSwitcher(options)
            try await switcher.switchTo(target)
            out(String(format: L("Switched to %@."), target.name))
        case "save":
            try await save(options)
        case "add":
            let switcher = makeSwitcher(options)
            try await switcher.addAccount()
            out(options.launch
                ? L("Claude Desktop is on the sign-in screen. Sign in, then run \"claudehop save <name>\".")
                : L("Signed out. Open Claude Desktop, sign in, then run \"claudehop save <name>\"."))
        case "rename":
            guard options.positional.count == 2 else {
                throw Failure.usage(L("Usage: claudehop rename <account> <new name>"))
            }
            let target = try profile(named: options.positional[0])
            let name = options.positional[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw Failure.usage(L("The new name can't be empty.")) }
            try store.rename(target, to: name)
            out(String(format: L("Renamed \"%@\" to \"%@\"."), target.name, name))
        case "delete", "remove", "rm":
            let target = try profile(named: try single(options, L("Which account? Give its name or number from \"claudehop list\".")))
            guard options.yes || confirm(String(format: L("Delete \"%@\"? Only the saved sign-in is removed. [y/N]"), target.name)) else {
                throw CancellationError()
            }
            try await makeSwitcher(options).delete(target)
            out(String(format: L("Deleted \"%@\"."), target.name))
        case "master":
            try await setMaster(options)
        case "sync-options":
            try syncOptions(options)
        case "update":
            try await update(options)
        case "sync":
            try await makeSwitcher(options).syncNow()
            out(store.masterProfile == nil ? L("No master account, so there is nothing to sync.") : L("Synced with the master account."))
        default:
            throw Failure.usage(String(format: L("Unknown command \"%@\"."), command))
        }
    }

    // MARK: - Commands

    private func save(_ options: Options) async throws {
        guard let account = ClaudeDesktop.currentAccountUUID() else {
            throw Failure.message(L("Claude is not signed in to any account. Sign in to Claude Desktop first."))
        }
        let name = options.positional.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = store.profile(forAccountUUID: account) {
            // Đã lưu: có tên mới thì đổi tên (như "Rename Current Account…"), không thì chỉ lưu lại snapshot.
            if !name.isEmpty, name != existing.name {
                try store.rename(existing, to: name)
                out(String(format: L("Renamed \"%@\" to \"%@\"."), existing.name, name))
                return
            }
            try await makeSwitcher(options).saveCurrentLogin(name: existing.name)
            out(String(format: L("Saved the current sign-in of \"%@\"."), existing.name))
            return
        }
        let finalName = name.isEmpty ? String(format: L("Account %@"), String(account.prefix(8))) : name
        try await makeSwitcher(options).saveCurrentLogin(name: finalName)
        out(String(format: L("Saved the current account as \"%@\"."), finalName))
    }

    private func setMaster(_ options: Options) async throws {
        if options.named["none"] != nil || options.positional == ["none"] && store.profiles.allSatisfy({ $0.name.lowercased() != "none" }) {
            try await makeSwitcher(options).setSessionMaster(nil)
            out(L("Stopped syncing. Each account keeps its own copy of the sessions."))
            return
        }
        guard !options.positional.isEmpty else {
            if let master = store.masterProfile {
                out(String(format: L("Master: %@"), master.name))
            } else {
                out(L("No master account."))
            }
            return
        }
        let target = try profile(named: options.positional.joined(separator: " "))
        try await makeSwitcher(options).setSessionMaster(target)
        out(String(format: L("\"%@\" is now the master account."), target.name))
    }

    private func syncOptions(_ options: Options) throws {
        let target = try profile(named: try single(options, L("Which account? Give its name or number from \"claudehop list\".")))
        var sync = target.syncOptions
        var changed = false
        for (key, path) in [("sessions", \SyncOptions.sessions), ("sidebar", \SyncOptions.sidebar), ("settings", \SyncOptions.settings)] {
            guard let raw = options.named[key] ?? (key == "sidebar" ? options.named["sections"] : nil) else { continue }
            guard let value = Self.parseSwitch(raw) else {
                throw Failure.usage(String(format: L("\"%@\" is not on or off."), raw))
            }
            sync[keyPath: path] = value
            changed = true
        }
        if changed {
            try store.setSyncOptions(sync, for: target)
        }
        let updated = store.profiles.first { $0.id == target.id } ?? target
        if options.json {
            try printJSON(Self.syncJSON(updated.syncOptions))
            return
        }
        out(String(format: L("%@: sessions %@, sections %@, settings %@"), updated.name,
                   Self.onOff(updated.syncOptions.sessions), Self.onOff(updated.syncOptions.sidebar), Self.onOff(updated.syncOptions.settings)))
        if changed { out(L("Changes apply from the next account switch.")) }
    }

    private func printState(_ options: Options, verbose: Bool) throws {
        let current = ClaudeDesktop.currentAccountUUID()
        if options.json {
            try printJSON(stateJSON(current: current))
            return
        }
        if verbose {
            let profile = store.profile(forAccountUUID: current)
            if let profile {
                out(String(format: L("Signed in: %@"), profile.name))
            } else if let current {
                out(String(format: L("Signed in: unsaved account (%@)"), String(current.prefix(8))))
            } else {
                out(L("Claude: not signed in"))
            }
            out(String(format: L("Master: %@"), store.masterProfile?.name ?? L("none")))
            out(String(format: L("Claude Desktop: %@"), !app.isInstalled ? L("not found") : app.isRunning ? L("running") : L("not running")))
            out(String(format: L("Claude data folder: %@"), ClaudeDesktop.dataDirectory.path))
            out(String(format: L("ClaudeHop data folder: %@"), store.rootDirectory.path))
            out("")
        }
        if store.profiles.isEmpty {
            out(L("No saved accounts yet"))
            return
        }
        for (index, profile) in store.profiles.enumerated() {
            let marker = profile.accountUUID != nil && profile.accountUUID == current ? "*" : " "
            var line = "\(marker) \(index + 1). "
            line += profile.id == store.masterProfileID ? String(format: L("%@ (master)"), profile.name) : profile.name
            if store.masterProfileID != nil, profile.id != store.masterProfileID {
                let sync = profile.syncOptions
                var parts: [String] = []
                if sync.sessions { parts.append(L("sessions")) }
                if sync.sidebar { parts.append(L("sections")) }
                if sync.settings { parts.append(L("settings")) }
                line += "  [" + (parts.isEmpty ? L("no sync") : parts.joined(separator: ", ")) + "]"
            }
            out(line)
        }
    }

    // MARK: - JSON (cho tray và script)

    func stateJSON(current: String?) -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let currentProfile = store.profile(forAccountUUID: current)
        return [
            "version": Self.version,
            "claudeDataDirectory": ClaudeDesktop.dataDirectory.path,
            "claudeHopDirectory": store.rootDirectory.path,
            "claudeInstalled": app.isInstalled,
            "claudeRunning": app.isRunning,
            "currentAccount": current ?? NSNull(),
            "currentProfile": currentProfile?.id.uuidString ?? NSNull(),
            "master": store.masterProfileID?.uuidString ?? NSNull(),
            "profiles": store.profiles.enumerated().map { index, profile -> [String: Any] in
                [
                    "index": index + 1,
                    "id": profile.id.uuidString,
                    "name": profile.name,
                    "accountUUID": profile.accountUUID ?? NSNull(),
                    "isMaster": profile.id == store.masterProfileID,
                    "isCurrent": profile.id == currentProfile?.id,
                    "savedAt": formatter.string(from: profile.savedAt),
                    "sync": Self.syncJSON(profile.syncOptions),
                ]
            },
        ]
    }

    static func syncJSON(_ sync: SyncOptions) -> [String: Any] {
        ["sessions": sync.sessions, "sidebar": sync.sidebar, "settings": sync.settings]
    }

    func printJSON(_ object: Any) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        out(String(decoding: data, as: UTF8.self))
    }

    // MARK: - Helpers

    private func makeSwitcher(_ options: Options) -> AccountSwitcher {
        let ask = self.ask
        let force = options.force
        let state = self.state
        let switcher = AccountSwitcher(store: store, app: app) {
            if force { return true }
            guard let answer = ask(L("Claude Desktop is still running. Force quit it to continue? [y/N]")) else {
                state.forceQuitUnanswered = true
                return false
            }
            return Self.isYes(answer)
        }
        switcher.allowsLaunch = options.launch
        return switcher
    }

    func confirm(_ question: String) -> Bool {
        Self.isYes(ask(question))
    }

    static func isYes(_ answer: String?) -> Bool {
        guard let answer = answer?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return ["y", "yes", "c", "có", "co"].contains(answer)
    }

    static func parseSwitch(_ raw: String) -> Bool? {
        switch raw.lowercased() {
        case "on", "yes", "true", "1": return true
        case "off", "no", "false", "0": return false
        default: return nil
        }
    }

    static func onOff(_ value: Bool) -> String { value ? L("on") : L("off") }

    private func single(_ options: Options, _ message: String) throws -> String {
        let value = options.positional.joined(separator: " ")
        guard !value.isEmpty else { throw Failure.usage(message) }
        return value
    }

    // Tìm tài khoản theo: số thứ tự trong "list", tên (không phân biệt hoa thường), hoặc đầu UUID
    // tài khoản / id profile.
    func profile(named query: String) throws -> Profile {
        let profiles = store.profiles
        if let number = Int(query), profiles.indices.contains(number - 1) {
            return profiles[number - 1]
        }
        if let exact = profiles.first(where: { $0.name == query }) { return exact }
        let lowered = query.lowercased()
        let byName = profiles.filter { $0.name.lowercased() == lowered }
        if byName.count == 1 { return byName[0] }
        if lowered.count >= 4 {
            let byID = profiles.filter {
                $0.id.uuidString.lowercased().hasPrefix(lowered) || ($0.accountUUID?.lowercased().hasPrefix(lowered) ?? false)
            }
            if byID.count == 1 { return byID[0] }
        }
        throw Failure.message(String(format: L("No saved account matches \"%@\". Run \"claudehop list\" to see them."), query))
    }

    private func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var index = 0
        var onlyPositional = false
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if onlyPositional || !argument.hasPrefix("--") {
                options.positional.append(argument)
                continue
            }
            switch argument {
            case "--": onlyPositional = true
            case "--json": options.json = true
            case "--no-launch": options.launch = false
            case "--force": options.force = true
            case "--yes", "-y": options.yes = true
            case "--none": options.named["none"] = ""
            case "--check": options.check = true
            case "--if-due": options.ifDue = true
            default:
                var name = String(argument.dropFirst(2))
                var value: String?
                if let equals = name.firstIndex(of: "=") {
                    value = String(name[name.index(after: equals)...])
                    name = String(name[..<equals])
                }
                guard ["sessions", "sidebar", "sections", "settings"].contains(name) else {
                    throw Failure.usage(String(format: L("Unknown option \"%@\"."), argument))
                }
                if value == nil {
                    guard index < arguments.count else {
                        throw Failure.usage(String(format: L("Option \"%@\" needs on or off."), argument))
                    }
                    value = arguments[index]
                    index += 1
                }
                options.named[name] = value
            }
        }
        return options
    }

    // Mỗi dòng mô tả là một chuỗi dịch riêng (cột lệnh giữ nguyên tiếng Anh).
    public static var usage: String {
        let commands: [(String, String)] = [
            ("list", L("Saved accounts (* = signed in now)")),
            ("status", L("Signed-in account, master, Claude Desktop and data folders")),
            ("switch <account>", L("Quit Claude, save the current account, load <account>, reopen Claude")),
            ("save [name]", L("Save the signed-in account (or rename it when it is already saved)")),
            ("add", L("Save the current account and sign out, to sign in to another one")),
            ("rename <account> <name>", L("Rename a saved account")),
            ("delete <account>", L("Remove a saved account (its chats and sessions stay in Claude)")),
            ("master [<account>|--none]", L("Show or choose the master account; --none stops syncing")),
            ("sync-options <account> [--sessions on|off] [--sidebar on|off] [--settings on|off]",
             L("Show or change what <account> syncs from the master")),
            ("sync", L("Sync now without switching (Claude quits while it runs)")),
            ("update [--check]", L("Check for a new ClaudeHop release and install it after you confirm; --check only checks")),
        ]
        let options: [(String, String)] = [
            ("--json", L("Machine-readable output (list, status, sync-options, update)")),
            ("--no-launch", L("Don't open Claude Desktop afterwards")),
            ("--force", L("Force quit Claude Desktop if it doesn't quit in time")),
            ("--yes", L("Don't ask for confirmation")),
        ]
        func rows(_ items: [(String, String)], width: Int) -> [String] {
            items.flatMap { name, text -> [String] in
                name.count < width
                    ? ["  " + name.padding(toLength: width, withPad: " ", startingAt: 0) + " " + text]
                    : ["  " + name, String(repeating: " ", count: width + 3) + text]
            }
        }
        return ([L("claudehop: switch between Claude Desktop accounts and sync sessions, sidebar sections and settings from a master account."),
                 "", L("Commands:")]
            + rows(commands, width: 24)
            + ["", L("<account> is a name, a number from \"list\", or the start of the account UUID."), "", L("Options:")]
            + rows(options, width: 11)).joined(separator: "\n")
    }

    // Chuỗi của tray Linux (linux/claudehop-tray), dịch theo cùng ngôn ngữ với CLI. Tray đọc bằng
    // `claudehop tray-strings` thay vì tự đọc bảng dịch, nên mọi key đều là literal trong code Swift.
    static var trayStrings: [String: String] {
        [
            "ClaudeHop": L("ClaudeHop"),
            "Switching account…": L("Switching account…"),
            "Switching…": L("Switching…"),
            "Signed in: %@": L("Signed in: %@"),
            "Signed in: unsaved account (%@)": L("Signed in: unsaved account (%@)"),
            "Claude: not signed in": L("Claude: not signed in"),
            "No saved accounts yet": L("No saved accounts yet"),
            "%@ (master)": L("%@ (master)"),
            "Save Current Account…": L("Save Current Account…"),
            "Rename Current Account…": L("Rename Current Account…"),
            "Save Current Account": L("Save Current Account"),
            "Rename Current Account": L("Rename Current Account"),
            "Give this Claude account a name (for example: Personal, Work).": L("Give this Claude account a name (for example: Personal, Work)."),
            "Account name": L("Account name"),
            "Save": L("Save"),
            "Cancel": L("Cancel"),
            "Continue": L("Continue"),
            "Add Account…": L("Add Account…"),
            "Add another Claude account": L("Add another Claude account"),
            "Claude Desktop will restart on the sign-in screen. Your current account is saved first, so you can switch back at any time. After signing in, choose \"Save Current Account…\" in this menu.":
                L("Claude Desktop will restart on the sign-in screen. Your current account is saved first, so you can switch back at any time. After signing in, choose \"Save Current Account…\" in this menu."),
            "Master Account": L("Master Account"),
            "Sync from \"%@\"?": L("Sync from \"%@\"?"),
            "This account becomes the master. Every other saved account gets the sessions, sidebar sections and Claude settings that are ticked for it under \"What Each Account Syncs\". Sessions are copied between accounts each time you switch, and files that get replaced are kept in ClaudeHop's data folder. Claude Desktop will quit while this runs.":
                L("This account becomes the master. Every other saved account gets the sessions, sidebar sections and Claude settings that are ticked for it under \"What Each Account Syncs\". Sessions are copied between accounts each time you switch, and files that get replaced are kept in ClaudeHop's data folder. Claude Desktop will quit while this runs."),
            "Sync": L("Sync"),
            "Stop Session Sync…": L("Stop Session Sync…"),
            "Stop syncing sessions?": L("Stop syncing sessions?"),
            "Each account gets its own copy of the sessions it can see now, and new sessions stop being shared. Claude Desktop will quit while this runs.":
                L("Each account gets its own copy of the sessions it can see now, and new sessions stop being shared. Claude Desktop will quit while this runs."),
            "Stop Sync": L("Stop Sync"),
            "What Each Account Syncs": L("What Each Account Syncs"),
            "Pick a master account first": L("Pick a master account first"),
            "Sessions": L("Sessions"),
            "Sections": L("Sections"),
            "Settings": L("Settings"),
            "Sync Now": L("Sync Now"),
            "Show Data Folder": L("Show Data Folder"),
            "Quit": L("Quit"),
            "Claude Desktop is still running": L("Claude Desktop is still running"),
            "It may be waiting for a dialog or finishing a task. Force quit it to continue switching?":
                L("It may be waiting for a dialog or finishing a task. Force quit it to continue switching?"),
            "Force Quit": L("Force Quit"),
            "claudehop is not working. Run \"claudehop status\" in a terminal to see why.":
                L("claudehop is not working. Run \"claudehop status\" in a terminal to see why."),
            "Check for Updates…": L("Check for Updates…"),
            "Update to %@…": L("Update to %@…"),
            "Updating…": L("Updating…"),
            "ClaudeHop %@ is available": L("ClaudeHop %@ is available"),
            "Click to see what's new and update.": L("Click to see what's new and update."),
            "You have version %@.": L("You have version %@."),
            "Install it now? ClaudeHop restarts when the update is done.": L("Install it now? ClaudeHop restarts when the update is done."),
            "This update can't be installed automatically. Download it from the release page.":
                L("This update can't be installed automatically. Download it from the release page."),
            "Update Now": L("Update Now"),
            "Later": L("Later"),
            "Open Release Page": L("Open Release Page"),
            "Update failed": L("Update failed"),
            "ClaudeHop is up to date": L("ClaudeHop is up to date"),
            "Version %@ is the newest version.": L("Version %@ is the newest version."),
            "Couldn't check for updates": L("Couldn't check for updates"),
        ]
    }
}
