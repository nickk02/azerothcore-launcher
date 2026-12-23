import AppKit
import Observation

enum Status {
    case unconfigured, checking, online, unreachable

    var text: String {
        switch self {
        case .unconfigured: "No realm set"
        case .checking: "Checking…"
        case .online: "Online"
        case .unreachable: "Unreachable"
        }
    }
    var color: NSColor {
        switch self {
        case .online: .systemGreen
        case .unreachable: .systemRed
        default: .secondaryLabelColor
        }
    }
}

@MainActor
@Observable
final class LauncherModel {
    var wowPath = ""
    /// The server to play on. Empty until the player picks one on first run.
    var realm = ""
    /// The player's own server, kept while they are on ChromieCraft.
    var ownAddress = ""
    var useChromieCraft = false
    /// False until the player answers the first-run question.
    var chosen = false
    var account = ""
    var password = ""
    var remember = false
    var status: Status = .unconfigured
    var error: String?
    var busy: String?
    var wine = WineStatus(engine: nil, prefixReady: false, help: "")
    var update: UpdateStatus?
    var installing = false
    var upToDateNotice = false
    var checkFailedNotice = false

    @ObservationIgnored private let launcher = Launcher()

    var version: String { currentVersion() }
    /// Does not require a detected Wine: the core looks again on each launch, so Play works after Wine is installed while the app is open.
    var canPlay: Bool { busy == nil && !wowPath.isEmpty && !realm.trimmingCharacters(in: .whitespaces).isEmpty }

    func start() {
        let s = loadSettings()
        wowPath = s.wowPath
        let saved = s.realmAddress.trimmingCharacters(in: .whitespaces)
        chosen = !saved.isEmpty
        useChromieCraft = saved.lowercased().hasPrefix(chromiecraftAddress())
        realm = s.realmAddress
        ownAddress = !saved.isEmpty && !useChromieCraft ? saved : (s.ownAddress.isEmpty ? localServerAddress() : s.ownAddress)
        remember = s.rememberLogin
        // Only the account name is filled in. The password never goes into a visible control.
        if remember, chosen, let login = savedLogin(realmAddress: realm) { account = login.account }
        if let icon = Art.image("icon", maxPixel: 512) { NSApplication.shared.applicationIconImage = icon }
        refreshWine()
        Task { await checkForUpdate(manual: false) }
    }

    /// Switches between ChromieCraft and the player's own server, with that server's saved login.
    func chooseServer(chromiecraft: Bool) {
        useChromieCraft = chromiecraft
        realm = chromiecraft ? chromiecraftAddress() : ownAddress
        account = remember ? (savedLogin(realmAddress: realm)?.account ?? "") : ""
        password = ""
        chosen = true
        save()
    }

    func ownAddressEdited() {
        guard !useChromieCraft else { return }
        ownAddress = realm
        save()
    }

    /// Unchecking "Remember me" removes the saved login right away and keeps the choice.
    func rememberChanged() {
        if !remember { clearLogin() }
        save()
    }

    func refreshWine() {
        Task {
            let w = await Task.detached { wineStatus() }.value
            wine = w
        }
    }

    func save() {
        do {
            try saveSettings(settings: Settings(wowPath: wowPath, realmAddress: realm.trimmingCharacters(in: .whitespaces), ownAddress: ownAddress.trimmingCharacters(in: .whitespaces), rememberLogin: remember))
        } catch { self.error = describe(error) }
    }

    func choose(_ url: URL) {
        if isValidWowExe(path: url.path) {
            wowPath = url.path
            error = nil
            save()
        } else {
            error = "That isn't a 3.3.5a Wow.exe. Pick the Wow.exe next to the Data folder of your client."
        }
    }

    func checkRealm() async {
        let address = realm.trimmingCharacters(in: .whitespaces)
        if address.isEmpty { status = .unconfigured; return }
        status = .checking
        let result = await Task.detached { AzerothCore.checkRealm(address: address) }.value
        guard address == realm.trimmingCharacters(in: .whitespaces) else { return }
        switch result {
        case .online: status = .online
        case .unreachable: status = .unreachable
        case .unconfigured: status = .unconfigured
        }
    }

    func play() {
        error = nil
        if remember, !account.isEmpty, !password.isEmpty { try? storeLogin(realmAddress: realm, account: account, password: password) }
        if !remember { clearLogin() }
        save()
        let (path, address, launcher) = (wowPath, realm.trimmingCharacters(in: .whitespaces), self.launcher)
        busy = wine.prefixReady ? "Starting WoW…" : "Setting up Wine. The first run takes about a minute."
        Task {
            let result: Result<Void, Error> = await Task.detached {
                Result { try launcher.play(wowPath: path, realmAddress: address) }
            }.value
            busy = nil
            refreshWine()
            if case .failure(let e) = result { error = describe(e) }
        }
    }

    func checkForUpdate(manual: Bool) async {
        let info = await Task.detached { checkUpdate() }.value
        update = info.available ? info : nil
        guard manual, !info.available else { return }
        if info.checked { upToDateNotice = true } else { checkFailedNotice = true }
    }

    func installUpdate() {
        guard let info = update else { return }
        installing = true
        Task {
            let result: Result<Void, Error> = await Task.detached { Result { try AzerothCore.installUpdate(info: info) } }.value
            installing = false
            if case .failure(let e) = result { error = "The update failed to verify or install. \(describe(e))" }
        }
    }

    private func describe(_ e: Error) -> String {
        if case LauncherError.Message(let text) = e { return text }
        return "\(e)"
    }
}
