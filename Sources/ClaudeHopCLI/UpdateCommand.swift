import ClaudeHopCore
import Foundation
#if os(Windows)
import ClaudeHopWindows
#endif

// `claudehop update [--check] [--yes] [--json]`: hỏi GitHub bản release mới nhất; có bản mới thì
// (trừ khi --check) hỏi người dùng rồi mới tải, kiểm tra chữ ký và cài. Tray Linux gọi
// `update --check --json [--if-due]` để kiểm tra (--if-due: chỉ khi tới lịch mỗi ngày một lần) và
// `update --yes` sau khi người dùng đồng ý trong hộp thoại của tray.
extension CLI {
    func update(_ options: Options) async throws {
        let current = Self.version
        let stateURL = UpdateState.url(in: store.rootDirectory)
        var state = UpdateState.load(from: stateURL)
        if options.ifDue, !state.isDue() {
            if options.json { try printJSON(["status": "not-due", "current": current]) }
            return
        }

        let outcome = await SoftwareUpdate.check(repository: BuildInfo.updateRepository, currentVersion: current)
        state.record(outcome)
        state.save(to: stateURL)

        let release: SoftwareUpdate.Release
        switch outcome {
        case .failed(let reason):
            throw Failure.message(L("Couldn't check for updates") + ": " + reason)
        case .upToDate:
            if options.json {
                try printJSON(["status": "up-to-date", "current": current])
            } else {
                out(String(format: L("Version %@ is the newest version."), current))
            }
            return
        case .update(let found):
            release = found
        }

        let installer = UpdateInstaller.forRunningBuild()
        let blocker = installBlocker(release, installer)
        if options.json {
            try printJSON([
                "status": "update",
                "current": current,
                "version": release.version,
                "notes": release.notes ?? NSNull(),
                "page": release.pageURL.absoluteString,
                "installable": blocker == nil,
                "reason": blocker?.localizedDescription ?? NSNull(),
            ])
        } else if options.check || !options.yes {
            out(String(format: L("ClaudeHop %@ is available"), release.version)
                + " — " + String(format: L("You have version %@."), current))
            if let notes = release.notes { out(""); out(notes); out("") }
            out(release.pageURL.absoluteString)
        }
        if options.check { return }

        if let blocker { throw blocker }
        guard let installer else { throw SoftwareUpdate.Failure.notConfigured }
        guard options.yes || confirm(String(format: L("Install ClaudeHop %@ now? [y/N]"), release.version)) else {
            throw CancellationError()
        }
        if !options.json { out(String(format: L("Downloading ClaudeHop %@…"), release.version)) }
        let staged = try await installer.prepare(release)
        try finishInstall(installer, staged: staged, version: release.version, json: options.json)
    }

    // Lý do không tự cài được bản này trên máy này (nil = cài được).
    private func installBlocker(_ release: SoftwareUpdate.Release, _ installer: UpdateInstaller?) -> Error? {
        #if os(macOS)
        return Failure.message(L("On macOS, update from the ClaudeHop menu: Check for Updates…"))
        #else
        guard let installer else {
            if SoftwareUpdate.Platform.current == nil { return SoftwareUpdate.Failure.missingPackage }
            return SoftwareUpdate.Failure.notConfigured
        }
        guard release.hasSignedPackage else { return SoftwareUpdate.Failure.missingPackage }
        do { try installer.checkInstallable() } catch { return error }
        return nil
        #endif
    }

    private func finishInstall(_ installer: UpdateInstaller, staged: URL, version: String, json: Bool) throws {
        #if os(Windows)
        // Tray đang chạy giữ file trong thư mục cài: đóng nó, script đổi thư mục xong sẽ mở lại.
        let trays = WindowsUpdater.closeTrays()
        try WindowsUpdater.launchSwap(installDirectory: installer.installDirectory, staged: staged,
                                      waitFor: trays, relaunchTray: !trays.isEmpty)
        if json {
            try printJSON(["status": "installing", "version": version])
        } else {
            out(String(format: L("ClaudeHop %@ will be installed in a few seconds."), version))
        }
        #else
        try installer.swap(staged: staged)
        if json {
            try printJSON(["status": "installed", "version": version])
        } else {
            out(String(format: L("Updated to ClaudeHop %@."), version))
        }
        #endif
    }
}
