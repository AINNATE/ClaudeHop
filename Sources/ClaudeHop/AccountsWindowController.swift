import AppKit

// Cửa sổ quản lý tài khoản: mỗi tài khoản một dòng, chọn master và bật/tắt riêng từng loại đồng bộ
// (session, section sidebar, cài đặt Claude), kèm đổi tên/xoá; kéo thả dòng để đổi thứ tự hiển thị
// trên menu. Việc cần thoát Claude (đổi
// master, xoá master, dừng đồng bộ) do AppDelegate làm qua `Actions`; bật/tắt đồng bộ chỉ ghi cài
// đặt và có hiệu lực từ lần đổi tài khoản kế tiếp.
@MainActor
final class AccountsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    struct Actions {
        var chooseMaster: (Profile) -> Void
        var stopSync: () -> Void
        var rename: (Profile) -> Void
        var delete: (Profile) -> Void
        // Vị trí đích theo kiểu kéo thả của NSTableView (trước khi rút dòng nguồn ra).
        var move: (Profile, Int) -> Void
        var setOptions: (Profile, SyncOptions) -> Void
    }

    private enum Column: String, CaseIterable {
        case name, master, sessions, sidebar, settings

        var title: String {
            switch self {
            case .name: return L("Account")
            case .master: return L("Master")
            case .sessions: return L("Sessions")
            case .sidebar: return L("Sections")
            case .settings: return L("Settings")
            }
        }
    }

    private let store: ProfileStore
    private let actions: Actions
    private let isBusy: () -> Bool
    private let currentAccount: () -> String?

    private let table = NSTableView()
    private let renameButton = NSButton()
    private let deleteButton = NSButton()
    private let stopButton = NSButton()
    private let hint = NSTextField(wrappingLabelWithString: "")

    init(store: ProfileStore, isBusy: @escaping () -> Bool, currentAccount: @escaping () -> String?, actions: Actions) {
        self.store = store
        self.isBusy = isBusy
        self.currentAccount = currentAccount
        self.actions = actions
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 340),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 600, height: 280)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("ClaudeHopAccountsWindow2")
        super.init(window: window)
        buildContent()
        applyLanguage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        reload()
        if window?.isVisible != true { window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // Gọi sau mỗi thay đổi (kể cả từ menu) để bảng khớp với ProfileStore.
    func reload() {
        // Nhớ dòng đang chọn theo danh sách cũ trước khi đọc lại danh sách (CLI có thể đã đổi nó).
        let selected = selectedProfile?.id
        store.reloadIfChanged()
        table.reloadData()
        if let selected, let row = store.profiles.firstIndex(where: { $0.id == selected }) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        updateButtons()
        hint.stringValue = store.masterProfileID == nil
            ? L("Pick a master account to start syncing. The other accounts then get what you tick from the master.")
            : L("Sessions: share Claude Code and Cowork sessions with the master. Sections: sidebar sections. Settings: permission modes, auto mode, preferred editor, dismissed tips and other Claude preferences. Changes apply from the next account switch. Drag rows to reorder the menu.")
    }

    // Đặt lại mọi chữ cố định theo ngôn ngữ đang chọn (gọi lúc tạo và mỗi khi đổi ngôn ngữ);
    // chữ trong các ô và dòng gợi ý thì reload() vẽ lại.
    func applyLanguage() {
        window?.title = L("Manage Accounts")
        for tableColumn in table.tableColumns {
            guard let column = Column(rawValue: tableColumn.identifier.rawValue) else { continue }
            tableColumn.title = column.title
        }
        table.headerView?.needsDisplay = true
        renameButton.title = L("Rename…")
        deleteButton.title = L("Delete…")
        stopButton.title = L("Stop Session Sync…")
        reload()
    }

    // MARK: - Layout

    private func buildContent() {
        for column in Column.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            switch column {
            case .name:
                tableColumn.minWidth = 160
                tableColumn.width = 320
                tableColumn.resizingMask = .autoresizingMask
            case .master:
                tableColumn.width = 64
            case .sessions:
                tableColumn.width = 76
            case .sidebar:
                tableColumn.width = 76
            case .settings:
                tableColumn.width = 76
            }
            if column != .name {
                tableColumn.resizingMask = []
                tableColumn.headerCell.alignment = .center
            }
            table.addTableColumn(tableColumn)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 26
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsColumnReordering = false
        table.target = self
        table.doubleAction = #selector(renameSelected)
        table.registerForDraggedTypes([.string])
        table.draggingDestinationFeedbackStyle = .gap

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        configure(renameButton, #selector(renameSelected))
        configure(deleteButton, #selector(deleteSelected))
        configure(stopButton, #selector(stopSync))

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [renameButton, deleteButton, spacer, stopButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [scroll, hint, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            hint.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
        window?.contentView = content
    }

    private func configure(_ button: NSButton, _ action: Selector) {
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
    }

    private func updateButtons() {
        let busy = isBusy()
        let row = table.selectedRow
        let hasSelection = store.profiles.indices.contains(row)
        renameButton.isEnabled = hasSelection
        deleteButton.isEnabled = hasSelection && !busy
        stopButton.isEnabled = store.masterProfileID != nil && !busy
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        store.profiles.count
    }

    // Kéo thả để đổi thứ tự: dòng được kéo mang chỉ số của nó trên pasteboard.
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        String(row) as NSString
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard info.draggingSource as? NSTableView === table else { return [] }
        if dropOperation == .on { tableView.setDropRow(row, dropOperation: .above) }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard let text = info.draggingPasteboard.string(forType: .string), let from = Int(text),
              store.profiles.indices.contains(from), row != from, row != from + 1
        else { return false }
        actions.move(store.profiles[from], row)
        return true
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, let column = Column(rawValue: tableColumn.identifier.rawValue),
              store.profiles.indices.contains(row)
        else { return nil }
        let profile = store.profiles[row]
        let isMaster = profile.id == store.masterProfileID
        let syncing = store.masterProfileID != nil
        let busy = isBusy()

        switch column {
        case .name:
            var title = profile.name
            if let account = profile.accountUUID, account == currentAccount() {
                title += "  " + L("(signed in)")
            }
            let label = NSTextField(labelWithString: title)
            label.lineBreakMode = .byTruncatingTail
            label.font = isMaster ? .boldSystemFont(ofSize: NSFont.systemFontSize) : .systemFont(ofSize: NSFont.systemFontSize)
            label.toolTip = String(format: L("Saved %@"), profile.savedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Localization.shared.locale)))
            return centered(label, leading: true)

        case .master:
            let radio = NSButton(radioButtonWithTitle: "", target: self, action: #selector(masterClicked(_:)))
            radio.state = isMaster ? .on : .off
            radio.isEnabled = !busy && profile.accountUUID != nil
            radio.toolTip = L("The account every other account syncs from")
            return centered(radio)

        case .sessions, .sidebar, .settings:
            let options = profile.syncOptions
            let on: Bool
            switch column {
            case .sessions: on = options.sessions
            case .sidebar: on = options.sidebar
            default: on = options.settings
            }
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(optionClicked(_:)))
            box.identifier = tableColumn.identifier
            // Master là nguồn nên không có tuỳ chọn; chưa có master thì chưa đồng bộ gì.
            box.state = isMaster || on ? .on : .off
            box.isEnabled = syncing && !isMaster
            box.toolTip = isMaster ? L("The master is the source of every sync") : nil
            return centered(box)
        }
    }

    private func centered(_ view: NSView, leading: Bool = false) -> NSView {
        let cell = NSTableCellView()
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(view)
        var constraints = [view.centerYAnchor.constraint(equalTo: cell.centerYAnchor)]
        if leading {
            constraints += [
                view.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                view.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            ]
        } else {
            constraints.append(view.centerXAnchor.constraint(equalTo: cell.centerXAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        return cell
    }

    // MARK: - Actions

    private var selectedProfile: Profile? {
        store.profiles.indices.contains(table.selectedRow) ? store.profiles[table.selectedRow] : nil
    }

    private func profile(for sender: NSView) -> Profile? {
        let row = table.row(for: sender)
        return store.profiles.indices.contains(row) ? store.profiles[row] : nil
    }

    @objc private func masterClicked(_ sender: NSButton) {
        guard let profile = profile(for: sender) else { return }
        // Radio của các dòng không chung nhóm: vẽ lại theo store, việc đổi master (nếu người dùng
        // đồng ý) sẽ gọi reload lần nữa.
        reload()
        guard profile.id != store.masterProfileID else { return }
        actions.chooseMaster(profile)
    }

    @objc private func optionClicked(_ sender: NSButton) {
        guard let profile = profile(for: sender), let id = sender.identifier?.rawValue,
              let column = Column(rawValue: id)
        else { return }
        var options = profile.syncOptions
        let on = sender.state == .on
        switch column {
        case .sessions: options.sessions = on
        case .sidebar: options.sidebar = on
        case .settings: options.settings = on
        default: return
        }
        actions.setOptions(profile, options)
    }

    @objc private func renameSelected() {
        guard let profile = selectedProfile else { return }
        actions.rename(profile)
    }

    @objc private func deleteSelected() {
        guard let profile = selectedProfile else { return }
        actions.delete(profile)
    }

    @objc private func stopSync() {
        actions.stopSync()
    }
}
