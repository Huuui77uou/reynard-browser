import SwiftUI
import Combine
import UIKit

final class AppStore: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var groups: [MergedGroup] = []
    @Published var currentID: UUID? = nil
    @Published var currentGroupID: UUID? = nil
    @Published var dark: Bool = true
    @Published var language: AppLanguage = .system
    @Published var autoApproveLevel: Int = 0
    @Published var taskBoardOn: Bool = false
    @Published var sharedSpaceOn: Bool = false
    @Published var sharedAutoArchive: Bool = false
    @Published var drawerOpen: Bool = false
    @Published var fullscreen: Bool = false
    @Published var toast: String? = nil
    @Published var loggedIn: [UUID: Bool] = [:]
    @Published var history: [HistoryEntry] = []
    @Published var downloadMessage: String? = nil

    var controllers: [UUID: WebController] = [:]
    private var toastWork: DispatchWorkItem?

    var palette: Palette { Palette.make(dark: dark) }
    var l: L10n { L10n(lang: language) }
    var current: Account? { accounts.first { $0.id == currentID } }
    var currentGroup: MergedGroup? { groups.first { $0.id == currentGroupID } }

    static var docsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static var supportDir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MuseLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() { load() }

    // MARK: Persistence
    private struct Snapshot: Codable {
        var accounts: [Account]; var groups: [MergedGroup]; var currentID: UUID?
        var dark: Bool; var language: AppLanguage; var autoApproveLevel: Int
        var taskBoardOn: Bool; var sharedSpaceOn: Bool; var sharedAutoArchive: Bool
        var history: [HistoryEntry]
    }
    private var snapshotURL: URL { Self.supportDir.appendingPathComponent("store.json") }

    func save() {
        let snap = Snapshot(accounts: accounts, groups: groups, currentID: currentID, dark: dark,
                            language: language, autoApproveLevel: autoApproveLevel,
                            taskBoardOn: taskBoardOn, sharedSpaceOn: sharedSpaceOn,
                            sharedAutoArchive: sharedAutoArchive, history: Array(history.prefix(200)))
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: snapshotURL, options: .atomic)
        }
    }
    private func load() {
        if let data = try? Data(contentsOf: snapshotURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            accounts = snap.accounts; groups = snap.groups; currentID = snap.currentID
            dark = snap.dark; language = snap.language; autoApproveLevel = snap.autoApproveLevel
            taskBoardOn = snap.taskBoardOn; sharedSpaceOn = snap.sharedSpaceOn
            sharedAutoArchive = snap.sharedAutoArchive; history = snap.history
        }
        if accounts.isEmpty {
            let a = Account(name: "Muse 1")
            accounts = [a]; currentID = a.id
        }
        if currentID == nil || !accounts.contains(where: { $0.id == currentID }) {
            currentID = accounts.first?.id
        }
    }

    func showToast(_ msg: String) {
        toast = msg
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    // MARK: Accounts
    @discardableResult
    func addAccount() -> Account {
        let n = (accounts.map { Int($0.name.replacingOccurrences(of: "Muse ", with: "")) ?? 0 }.max() ?? accounts.count) + 1
        let a = Account(name: "Muse \(n)")
        accounts.append(a)
        currentID = a.id
        currentGroupID = nil
        save()
        showToast(l.t("已创建独立无痕环境：\(a.name)", "Created isolated environment: \(a.name)"))
        return a
    }

    func deleteAccount(_ a: Account) {
        controllers[a.id]?.destroyData()
        controllers[a.id] = nil
        loggedIn[a.id] = nil
        if let f = a.avatarImageFile {
            try? FileManager.default.removeItem(at: Self.supportDir.appendingPathComponent(f))
        }
        accounts.removeAll { $0.id == a.id }
        for i in groups.indices { groups[i].memberIDs.removeAll { $0 == a.id } }
        groups.removeAll { $0.memberIDs.count < 2 }
        if currentID == a.id { currentID = accounts.first?.id }
        save()
        showToast(l.t("已删除账号环境，并清除其登录数据", "Account deleted and its login data cleared"))
    }

    func select(_ a: Account) {
        persistCurrentWebState()
        currentID = a.id
        save()
        controller(for: a).refreshLoginState()
        // 1.9.4: L1 auto-approve follows the viewed account.
        controllers.values.forEach { $0.updateAutoApprove() }
    }

    func move(_ a: Account, _ op: String) {
        guard let i = accounts.firstIndex(where: { $0.id == a.id }) else { return }
        let item = accounts.remove(at: i)
        switch op {
        case "up": accounts.insert(item, at: max(0, i - 1))
        case "down": accounts.insert(item, at: min(accounts.count, i + 1))
        case "top": accounts.insert(item, at: 0)
        default: accounts.append(item)
        }
        save()
    }

    func update(_ a: Account) {
        if let i = accounts.firstIndex(where: { $0.id == a.id }) { accounts[i] = a }
        save()
        // Proxy / language changes take effect on next (re)creation of the web view.
        if let c = controllers[a.id], c.appliedProxy != a.proxy {
            c.destroyWebViewOnly()
            controllers[a.id] = nil
        }
    }

    func controller(for a: Account) -> WebController {
        if let c = controllers[a.id] { return c }
        let c = WebController(account: a, store: self)
        controllers[a.id] = c
        // Low-resource policy: keep at most 3 live web views (mirrors Android LRU cap).
        if controllers.count > 3 {
            let evictable = controllers.keys.filter { $0 != currentID && $0 != a.id }
            for id in evictable.prefix(controllers.count - 3) {
                controllers[id]?.persistState()
                controllers[id]?.destroyWebViewOnly()
                controllers[id] = nil
            }
        }
        return c
    }

    func persistCurrentWebState() {
        if let id = currentID { controllers[id]?.persistState() }
    }
    func persistAllWebState() {
        controllers.values.forEach { $0.persistState() }
    }

    func recordHistory(account: Account, title: String, url: String) {
        guard url.contains("muse.ai") else { return }
        if history.first?.url == url && history.first?.accountID == account.id { return }
        history.insert(HistoryEntry(accountID: account.id, accountName: account.name,
                                    title: title.isEmpty ? "Muse" : title, url: url), at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        save()
    }

    // MARK: Backup
    func backupJSON(includeCredentials: Bool) -> Data? {
        struct Item: Codable {
            var id: UUID; var name: String; var avatarText: String
            var proxy: String; var tags: [String]
        }
        struct Backup: Codable { var app: String; var version: Int; var accounts: [Item] }
        let items = accounts.map {
            Item(id: $0.id, name: $0.name, avatarText: $0.avatarText,
                 proxy: includeCredentials ? $0.proxy : ProxyParse.strippingCredentials($0.proxy),
                 tags: $0.tags)
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(Backup(app: "muse-launcher", version: 1, accounts: items))
    }

    func importBackup(_ data: Data) -> Int? {
        struct Item: Codable {
            var id: UUID?; var name: String; var avatarText: String?
            var proxy: String?; var tags: [String]?
        }
        struct Backup: Codable { var accounts: [Item] }
        guard let b = try? JSONDecoder().decode(Backup.self, from: data) else { return nil }
        for item in b.accounts {
            if let id = item.id, let i = accounts.firstIndex(where: { $0.id == id }) {
                accounts[i].name = item.name
                accounts[i].avatarText = item.avatarText ?? accounts[i].avatarText
                accounts[i].proxy = item.proxy ?? accounts[i].proxy
                accounts[i].tags = item.tags ?? accounts[i].tags
            } else {
                var a = Account(name: item.name)
                if let id = item.id { a.id = id }
                a.avatarText = item.avatarText ?? "m"
                a.proxy = item.proxy ?? ""
                a.tags = item.tags ?? []
                accounts.append(a)
            }
        }
        if currentID == nil { currentID = accounts.first?.id }
        save()
        return b.accounts.count
    }
}
