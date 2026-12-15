//
//  MuseLauncherHome.swift
//  Muse 登录器 (Gecko)
//
//  原 Muse 登陆器的账号壳：打开先是账号列表，选账号进入 Gecko 浏览 muse.ai。
//  每个账号一个独立 Gecko profile 目录（Application Support/MuseLauncher/profiles/<uuid>），
//  cookie/登录态互不串。Gecko 运行时是单 profile 设计，切换账号 = 写 currentID 后重启进程，
//  main.swift 启动时按 currentID 用 -profile 指定目录。
//

import UIKit
import GeckoView
import Darwin

struct LauncherAccount: Codable, Equatable {
    var id: UUID
    var name: String
    var avatarText: String
    var proxy: String
    var tags: [String]

    init(id: UUID = UUID(), name: String, avatarText: String = "m",
         proxy: String = "", tags: [String] = []) {
        self.id = id
        self.name = name
        self.avatarText = avatarText
        self.proxy = proxy
        self.tags = tags
    }

    enum CodingKeys: String, CodingKey { case id, name, avatarText, proxy, tags }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Muse"
        avatarText = try c.decodeIfPresent(String.self, forKey: .avatarText) ?? "m"
        proxy = try c.decodeIfPresent(String.self, forKey: .proxy) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }
}

private var launcherCrashLogPath: UnsafeMutablePointer<CChar>?

private func launcherSignalHandler(_ s: Int32) {
    if let path = launcherCrashLogPath {
        let fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if fd >= 0 {
            var buf = "[signal] "
            buf += String(s)
            buf += "\n"
            _ = buf.withCString { write(fd, $0, strlen($0)) }
            close(fd)
        }
    }
    signal(s, SIG_DFL)
    raise(s)
}

enum MuseLauncherStore {
    static var supportDir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MuseLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var storeURL: URL { supportDir.appendingPathComponent("store.json") }
    static var activeMarkerURL: URL { supportDir.appendingPathComponent("active-profile.txt") }

    /// 账号 Gecko profile 放在 Documents 下：内容子进程是沙盒扩展，
    /// main.swift 只给它发了 Documents 的 sandbox extension（ConsumeDocumentsSandboxExtension），
    /// 放 Application Support 子进程够不着，页面加载后写 cookie/cache/storage 会闪退（1.8.0 问题）。
    static var profilesRoot: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("MuseLauncher", isDirectory: true)
            .appendingPathComponent("profiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func profileDir(for id: UUID) -> URL {
        let d = profilesRoot.appendingPathComponent(id.uuidString, isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: d.path) {
            // 迁移 1.8.0 在 Application Support 下的旧 profile（有登录态就带过来）
            let old = supportDir.appendingPathComponent("profiles", isDirectory: true)
                .appendingPathComponent(id.uuidString, isDirectory: true)
            if fm.fileExists(atPath: old.path) {
                try? fm.copyItem(at: old, to: d)
            }
        }
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func installCrashLog() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let logURL = docs.appendingPathComponent("launcher-crash.log")
        launcherCrashLogPath = strdup(logURL.path)
        NSSetUncaughtExceptionHandler { ex in
            let text = "[exception] \(ex.name.rawValue) \(ex.reason ?? "")\n\(ex.callStackSymbols.joined(separator: "\n"))\n"
            if let path = launcherCrashLogPath {
                try? text.write(toFile: String(cString: path), atomically: true, encoding: .utf8)
            }
        }
        for sig in [SIGSEGV, SIGABRT, SIGBUS, SIGILL] {
            signal(sig, launcherSignalHandler)
        }
    }

    /// 与原登陆器共用同一份 store.json（同 bundle id，覆盖安装数据保留）。
    static func load() -> (accounts: [LauncherAccount], currentID: UUID?) {
        struct Snapshot: Decodable {
            var accounts: [LauncherAccount]?
            var currentID: UUID?
        }
        if let data = try? Data(contentsOf: storeURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data),
           let accounts = snap.accounts, !accounts.isEmpty {
            return (accounts, snap.currentID)
        }
        let a = LauncherAccount(name: "Muse 1")
        save(accounts: [a], currentID: a.id)
        return ([a], a.id)
    }

    static func save(accounts: [LauncherAccount], currentID: UUID?) {
        // 合并写回，保留原 store.json 里的其它字段（dark/language/history 等）
        var dict: [String: Any] = [:]
        if let data = try? Data(contentsOf: storeURL),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dict = obj
        }
        if let data = try? JSONEncoder().encode(accounts),
           let arr = try? JSONSerialization.jsonObject(with: data) {
            dict["accounts"] = arr
        }
        dict["currentID"] = currentID?.uuidString
        if let data = try? JSONSerialization.data(withJSONObject: dict) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    /// 本次进程 Gecko 实际打开的 profile 对应账号（main.swift 启动时写入）。
    static var activeAccountID: UUID? {
        guard let s = try? String(contentsOf: activeMarkerURL, encoding: .utf8) else { return nil }
        return UUID(uuidString: s.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func applyProxy(for account: LauncherAccount) {
        let raw = account.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            GeckoRuntime.setDefaultPrefs(["network.proxy.type": 0])
            return
        }
        var s = raw
        if !s.contains("://") { s = "http://" + s }
        guard let c = URLComponents(string: s), let host = c.host, let port = c.port else {
            GeckoRuntime.setDefaultPrefs(["network.proxy.type": 0])
            return
        }
        let scheme = (c.scheme ?? "http").lowercased()
        var prefs: [String: Any] = [
            "network.proxy.type": 1,
            "network.proxy.share_proxy_settings": true,
            "network.proxy.no_proxies_on": "localhost, 127.0.0.1",
        ]
        if scheme == "socks5" || scheme == "socks" {
            prefs["network.proxy.socks"] = host
            prefs["network.proxy.socks_port"] = port
            prefs["network.proxy.socks_version"] = 5
            prefs["network.proxy.socks_remote_dns"] = true
        } else {
            prefs["network.proxy.http"] = host
            prefs["network.proxy.http_port"] = port
            prefs["network.proxy.ssl"] = host
            prefs["network.proxy.ssl_port"] = port
        }
        GeckoRuntime.setDefaultPrefs(prefs)
    }

    /// 切换账号后重启进程，让 Gecko 用新 profile 启动。
    /// TrollStore 版是 no-sandbox，尝试 posix_spawn 自身；失败就退出，由用户手动重开。
    static func restartApp() {
        if let exe = Bundle.main.executablePath {
            var pid: pid_t = 0
            let argv: [UnsafeMutablePointer<CChar>?] = [strdup(exe), nil]
            let rc = posix_spawn(&pid, exe, nil, nil, argv, environ)
            if rc == 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { exit(0) }
                return
            }
        }
        exit(0)
    }
}

final class MuseLauncherHomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    var onOpenMuse: (() -> Void)?
    private var accounts: [LauncherAccount] = []
    private var currentID: UUID?
    private let table = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Muse 登录器"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addAccount))
        table.dataSource = self
        table.delegate = self
        table.register(LauncherAccountCell.self, forCellReuseIdentifier: "account")
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(table)
        reload()
    }

    private func reload() {
        let loaded = MuseLauncherStore.load()
        accounts = loaded.accounts
        currentID = loaded.currentID
        table.reloadData()
    }

    @objc private func addAccount() {
        let n = (accounts.map { Int($0.name.replacingOccurrences(of: "Muse ", with: "")) ?? 0 }.max() ?? accounts.count) + 1
        let a = LauncherAccount(name: "Muse \(n)")
        accounts.append(a)
        MuseLauncherStore.save(accounts: accounts, currentID: currentID)
        reload()
        editAccount(a)
    }

    private func editAccount(_ account: LauncherAccount) {
        let alert = UIAlertController(title: "账号配置", message: "代理格式 http://host:port 或 socks5://host:port，留空直连。改代理在下次进入该账号时生效。",
                                      preferredStyle: .alert)
        alert.addTextField { $0.text = account.name; $0.placeholder = "账号名称" }
        alert.addTextField { $0.text = account.proxy; $0.placeholder = "代理（可空）"; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
            guard let self else { return }
            var a = account
            if let name = alert.textFields?[0].text, !name.isEmpty { a.name = name }
            a.proxy = alert.textFields?[1].text ?? ""
            if let i = self.accounts.firstIndex(where: { $0.id == a.id }) { self.accounts[i] = a }
            MuseLauncherStore.save(accounts: self.accounts, currentID: self.currentID)
            if a.id == MuseLauncherStore.activeAccountID {
                MuseLauncherStore.applyProxy(for: a)
            }
            self.reload()
        })
        present(alert, animated: true)
    }

    private func select(_ account: LauncherAccount) {
        if account.id == MuseLauncherStore.activeAccountID {
            MuseLauncherStore.save(accounts: accounts, currentID: account.id)
            MuseLauncherStore.applyProxy(for: account)
            dismiss(animated: true) { [weak self] in self?.onOpenMuse?() }
            return
        }
        let alert = UIAlertController(
            title: "切换到 \(account.name)",
            message: "每个账号是独立的 Gecko 环境（cookie/登录态隔离）。Gecko 引擎一次只能开一个环境，切换需要重启应用，重启后直接进这个账号。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "切换并重启", style: .default) { [weak self] _ in
            guard let self else { return }
            MuseLauncherStore.save(accounts: self.accounts, currentID: account.id)
            MuseLauncherStore.restartApp()
        })
        present(alert, animated: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        accounts.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "账号（点按进入，左滑配置/删除）"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "底层 Gecko 内核，每个账号独立 profile 隔离登录态；切换账号会重启应用。代理按账号走 Gecko 设置。"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "account", for: indexPath)
        let a = accounts[indexPath.row]
        let isActive = a.id == MuseLauncherStore.activeAccountID
        cell.textLabel?.text = a.name
        let proxyText = a.proxy.isEmpty ? "直连" : a.proxy
        cell.detailTextLabel?.text = isActive ? "当前环境 · \(proxyText)" : proxyText
        cell.imageView?.image = UIImage(systemName: isActive ? "person.crop.circle.fill" : "person.crop.circle")
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        select(accounts[indexPath.row])
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let a = accounts[indexPath.row]
        let edit = UIContextualAction(style: .normal, title: "配置") { [weak self] _, _, done in
            self?.editAccount(a)
            done(true)
        }
        let delete = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            guard let self else { done(false); return }
            let alert = UIAlertController(title: "删除 \(a.name) 的隔离环境？",
                                          message: "该账号的登录数据将被清除。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in done(false) })
            alert.addAction(UIAlertAction(title: "删除", style: .destructive) { _ in
                self.accounts.removeAll { $0.id == a.id }
                if self.accounts.isEmpty {
                    self.accounts = [LauncherAccount(name: "Muse 1")]
                }
                let next = self.currentID == a.id ? self.accounts.first?.id : self.currentID
                MuseLauncherStore.save(accounts: self.accounts, currentID: next)
                if a.id != MuseLauncherStore.activeAccountID {
                    try? FileManager.default.removeItem(at: MuseLauncherStore.profileDir(for: a.id))
                }
                self.reload()
                done(true)
            })
            self.present(alert, animated: true)
        }
        return UISwipeActionsConfiguration(actions: [delete, edit])
    }
}

final class LauncherAccountCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
