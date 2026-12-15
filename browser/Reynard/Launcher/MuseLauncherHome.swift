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

    /// 1.8.2：只写步骤日志，不装信号/异常处理（Gecko/JIT 自己用 SIGSEGV/SIGBUS，
    /// 覆盖处理函数会破坏 wasm/JIT guard page，是闪退嫌疑之一）。
    static func logStep(_ msg: String) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("launcher-crash.log")
        let line = "[\(Date())] \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.synchronize(); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    /// 1.8.3：生成 Gecko 内部账号页 Documents/launcher.html。
    /// 账号种子数据从 store.json 读并注入；页面内增删改存 localStorage，
    /// 点账号是普通链接同页导航 muse.ai，全程不弹原生 modal。
    /// 注意：页面内改动暂不回写 store.json（无 JS bridge），隔离/代理仍关闭，
    /// 先验证进网页不闪退，再逐项加回。
    static func launcherPageURL() -> URL? {
        let loaded = load()
        struct Seed: Encodable {
            var id: String
            var name: String
            var proxy: String
        }
        let seeds = loaded.accounts.map {
            Seed(id: $0.id.uuidString, name: $0.name, proxy: $0.proxy)
        }
        guard let seedData = try? JSONEncoder().encode(seeds),
              var seedJSON = String(data: seedData, encoding: .utf8) else {
            return nil
        }
        seedJSON = seedJSON.replacingOccurrences(of: "</", with: "<\\/")
        let html = launcherHTML.replacingOccurrences(of: "__SEED_ACCOUNTS__", with: seedJSON)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("launcher.html")
        do {
            try Data(html.utf8).write(to: url, options: .atomic)
            logStep("launcher: page written accounts=\(seeds.count)")
            return url
        } catch {
            logStep("launcher: page write failed \(error)")
            return nil
        }
    }

    private static let launcherHTML = """
    <!DOCTYPE html>
    <html lang="zh-CN"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <title>Muse 登录器</title>
    <style>
    body{font-family:-apple-system,sans-serif;margin:0;padding:24px 16px;background:#f2f2f7;color:#111}
    @media(prefers-color-scheme:dark){body{background:#000;color:#fff}.card{background:#1c1c1e!important}.sub{color:#98989f!important}}
    h1{font-size:28px;margin:8px 4px 4px}.hint{color:#8e8e93;font-size:13px;margin:0 4px 16px}
    .card{background:#fff;border-radius:14px;padding:16px;margin:0 0 12px;display:flex;align-items:center;gap:12px}
    .avatar{width:44px;height:44px;border-radius:50%;background:#007aff;color:#fff;display:flex;align-items:center;justify-content:center;font-size:20px;flex:none}
    .main{flex:1;min-width:0}.name{font-size:17px;font-weight:600}.sub{color:#8e8e93;font-size:13px;margin-top:2px;word-break:break-all}
    a.enter{background:#007aff;color:#fff;text-decoration:none;padding:9px 16px;border-radius:10px;font-size:15px;flex:none}
    button{border:0;background:none;color:#007aff;font-size:15px;padding:6px}
    .row{display:flex;gap:8px;margin-top:8px}
    #add{width:100%;padding:15px;background:#fff;border-radius:14px;font-size:16px}
    @media(prefers-color-scheme:dark){#add{background:#1c1c1e}}
    </style></head><body>
    <h1>Muse 登录器</h1>
    <p class="hint">1.8.3：账号列表在 Gecko 内，点「进入」打开 muse.ai。账号隔离/代理暂时关闭，先验证不闪退。</p>
    <div id="list"></div>
    <button id="add">＋ 新增账号</button>
    <script>
    var seed = __SEED_ACCOUNTS__;
    var KEY = 'muse-launcher-accounts-v1';
    var accounts;
    try { accounts = JSON.parse(localStorage.getItem(KEY)) || seed; } catch(e) { accounts = seed; }
    if (!accounts.length) accounts = seed;
    function save(){ try{ localStorage.setItem(KEY, JSON.stringify(accounts)); }catch(e){} }
    function render(){
      var list = document.getElementById('list'); list.innerHTML = '';
      accounts.forEach(function(a, i){
        var card = document.createElement('div'); card.className = 'card';
        var av = document.createElement('div'); av.className = 'avatar';
        av.textContent = (a.name || 'M').charAt(0).toUpperCase();
        var main = document.createElement('div'); main.className = 'main';
        var nm = document.createElement('div'); nm.className = 'name'; nm.textContent = a.name;
        var sub = document.createElement('div'); sub.className = 'sub';
        sub.textContent = a.proxy ? a.proxy : '直连';
        var row = document.createElement('div'); row.className = 'row';
        var edit = document.createElement('button'); edit.textContent = '配置';
        edit.onclick = function(){
          var name = prompt('账号名称', a.name); if (name === null) return;
          var proxy = prompt('代理 http://host:port 或 socks5://host:port，留空直连', a.proxy || '');
          if (proxy === null) return;
          a.name = name || a.name; a.proxy = proxy; save(); render();
        };
        var del = document.createElement('button'); del.textContent = '删除'; del.style.color = '#ff3b30';
        del.onclick = function(){
          if (!confirm('删除 ' + a.name + '？')) return;
          accounts.splice(i, 1); if (!accounts.length) accounts = seed.slice();
          save(); render();
        };
        row.appendChild(edit); row.appendChild(del);
        main.appendChild(nm); main.appendChild(sub); main.appendChild(row);
        var enter = document.createElement('a'); enter.className = 'enter';
        enter.href = 'https://muse.ai'; enter.textContent = '进入';
        card.appendChild(av); card.appendChild(main); card.appendChild(enter);
        list.appendChild(card);
      });
    }
    document.getElementById('add').onclick = function(){
      var name = prompt('账号名称', 'Muse ' + (accounts.length + 1));
      if (!name) return;
      accounts.push({id: String(Date.now()), name: name, proxy: ''});
      save(); render();
    };
    render();
    </script></body></html>
    """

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
            self.reload()
        })
        present(alert, animated: true)
    }

    private func select(_ account: LauncherAccount) {
        // 1.8.2 二分版：不 applyProxy、不重启、不切 profile，先验证进网页不闪退。
        MuseLauncherStore.save(accounts: accounts, currentID: account.id)
        MuseLauncherStore.logStep("home: select \(account.name)")
        dismiss(animated: true) { [weak self] in self?.onOpenMuse?() }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        accounts.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "账号（点按进入，左滑配置/删除）"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "1.8.2 二分排查版：先验证进网页不闪退，账号隔离/代理暂时关闭，确认后再逐项加回。"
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
