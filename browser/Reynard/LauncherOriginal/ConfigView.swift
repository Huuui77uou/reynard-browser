import SwiftUI
import UIKit
import PhotosUI
import Network

struct ConfigView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State var account: Account
    @State private var tagsText: String = ""
    @State private var proxyStatus: String = ""
    @State private var testing = false
    @State private var detecting = false
    @State private var showPhotoPicker = false
    @State private var showShortcutHelp = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    card {
                        HStack(spacing: 16) {
                            AvatarView(account: account, size: 76)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.l.t("头像", "Avatar"))
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundColor(store.palette.textPrimary)
                                Text(account.avatarImageFile != nil
                                     ? store.l.t("已使用图片头像", "Image avatar in use")
                                     : store.l.t("1-2 个字符或 Emoji，也可上传图片",
                                                 "1-2 characters or emoji, or upload an image"))
                                    .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                                HStack(spacing: 10) {
                                    Button(store.l.t("选择图片", "Pick image")) { showPhotoPicker = true }
                                        .font(.system(size: 13)).foregroundColor(store.palette.blue)
                                    if account.avatarImageFile != nil {
                                        Button(store.l.t("清除图片", "Clear image")) {
                                            account.avatarImageFile = nil
                                        }
                                        .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                                    }
                                }
                            }
                            Spacer()
                        }
                        field($account.avatarText, placeholder: "m")
                    }
                    card {
                        cardTitle(store.l.t("名称", "Name"))
                        field($account.name, placeholder: store.l.t("账号名称", "Account name"))
                    }
                    card {
                        HStack {
                            cardTitle(store.l.t("代理", "Proxy"))
                            Spacer()
                            Button(detecting ? store.l.t("探测中…", "Scanning…")
                                              : store.l.t("探测", "Detect")) { detectClash() }
                                .font(.system(size: 14))
                                .padding(.horizontal, 16).padding(.vertical, 8)
                                .background(store.palette.btnGray)
                                .foregroundColor(store.palette.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .disabled(detecting)
                            Button(testing ? store.l.t("测活中…", "Testing…")
                                           : store.l.t("测活", "Test")) { testProxy() }
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 16).padding(.vertical, 8)
                                .background(store.palette.blue).foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .disabled(testing)
                        }
                        field($account.proxy, placeholder: store.l.t("如 127.0.0.1:7890 或 socks5://127.0.0.1:1080",
                                                                     "e.g. 127.0.0.1:7890 or socks5://127.0.0.1:1080"))
                        Text(store.l.t("留空则跟随系统网络，支持 http / https / socks5。",
                                       "Empty follows system network. Supports http / https / socks5."))
                            .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                        if !proxyStatus.isEmpty {
                            Text(proxyStatus).font(.system(size: 13))
                                .foregroundColor(store.palette.textPrimary)
                        }
                        Text(store.l.t("提示：Gecko 内核下代理按当前账号生效（切换账号自动切换代理），带账号密码的代理暂不支持认证。",
                                       "Note: with the Gecko engine the proxy applies to the current account (switching accounts switches proxy). Authenticated proxies are not supported yet."))
                            .font(.system(size: 12)).foregroundColor(.orange)
                    }
                    card {
                        cardTitle(store.l.t("标签", "Tags"))
                        field($tagsText, placeholder: store.l.t("用逗号分隔，如：电商, 主力, 测试",
                                                                 "Comma separated, e.g. shop, main, test"))
                        Text(store.l.t("标签用于侧栏搜索过滤，每个最多 8 个字符。",
                                       "Tags are used for drawer search, max 8 characters each."))
                            .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                    }
                    card {
                        cardTitle(store.l.t("桌面快捷方式", "Home screen shortcut"))
                        Text(store.l.t("iOS 不允许应用直接创建桌面图标。用「快捷指令」新建打开 URL 的快捷方式，地址填下面的链接，再添加到主屏幕，点击即直达该账号并全屏。",
                                       "iOS apps cannot create home-screen icons directly. Create a Shortcuts action that opens the URL below and add it to the Home Screen."))
                            .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                        Text("muselauncher://account/\(account.id.uuidString)")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(store.palette.blue)
                            .textSelection(.enabled)
                        Button(store.l.t("复制快捷方式链接", "Copy shortcut URL")) {
                            UIPasteboard.general.string = "muselauncher://account/\(account.id.uuidString)"
                            store.showToast(store.l.t("已复制到剪贴板", "Copied"))
                        }
                        .font(.system(size: 14)).foregroundColor(store.palette.blue)
                    }
                    Button {
                        save()
                    } label: {
                        Text(store.l.t("保存", "Save"))
                            .font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(store.palette.blue)
                            .clipShape(RoundedRectangle(cornerRadius: 28))
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(store.palette.bg.ignoresSafeArea())
            .navigationTitle(store.l.t("账号配置", "Account Config"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(content: {
                SwiftUI.ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").foregroundColor(store.palette.textPrimary)
                    }
                }
            })
        }
        .navigationViewStyle(.stack)
        .onAppear { tagsText = account.tags.joined(separator: ", ") }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker { image in
                if let image, let data = image.jpegData(compressionQuality: 0.9) {
                    let name = "avatar-\(account.id.uuidString).jpg"
                    try? data.write(to: AppStore.supportDir.appendingPathComponent(name))
                    account.avatarImageFile = name
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(store.palette.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    private func cardTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 17, weight: .medium)).foregroundColor(store.palette.textPrimary)
    }
    private func field(_ binding: Binding<String>, placeholder: String) -> some View {
        TextField(placeholder, text: binding)
            .foregroundColor(store.palette.textPrimary)
            .autocapitalization(.none).disableAutocorrection(true)
            .padding(.horizontal, 14).padding(.vertical, 13)
            .background(store.palette.inputBg)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(store.palette.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func save() {
        var a = account
        a.name = a.name.trimmingCharacters(in: .whitespaces)
        if a.name.isEmpty { a.name = "Muse" }
        a.avatarText = String(a.avatarText.prefix(2))
        if a.avatarText.isEmpty { a.avatarText = "m" }
        a.proxy = a.proxy.trimmingCharacters(in: .whitespaces)
        a.tags = tagsText.split(separator: ",")
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(8)) }
            .filter { !$0.isEmpty }
        let finish = {
            store.update(a)
            store.showToast(store.l.t("已保存到账号", "Saved"))
            dismiss()
        }
        if a.proxy.isEmpty { finish(); return }
        // Like Android: a proxy that fails the health check is not saved.
        testing = true
        ProxyTester.test(a.proxy) { ok, msg in
            testing = false
            if ok { finish() } else {
                proxyStatus = msg
                store.showToast(store.l.t("测活不通过，代理未保存", "Proxy test failed, not saved"))
            }
        }
    }

    private func testProxy() {
        let raw = account.proxy.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty {
            proxyStatus = store.l.t("请先填写代理地址", "Enter a proxy first")
            return
        }
        testing = true
        proxyStatus = store.l.t("测活中…", "Testing…")
        ProxyTester.test(raw) { ok, msg in
            testing = false
            proxyStatus = msg
        }
    }

    private func detectClash() {
        detecting = true
        proxyStatus = store.l.t("正在探测本机 Clash 端口…", "Scanning local Clash ports…")
        ProxyTester.detectClash { port in
            detecting = false
            if let port {
                account.proxy = "http://127.0.0.1:\(port)"
                proxyStatus = store.l.t("已检测到本机 Clash 端口 \(port)（HTTP），已自动填入（保存后生效）",
                                        "Found local Clash port \(port) (HTTP), filled in")
            } else {
                proxyStatus = store.l.t("未检测到 Clash 端口（7890–7899），Clash 未启动或使用了非默认端口",
                                        "No Clash port found (7890-7899)")
            }
        }
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var cfg = PHPickerConfiguration()
        cfg.filter = .images
        cfg.selectionLimit = 1
        let vc = PHPickerViewController(configuration: cfg)
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: PHPickerViewController, context: Context) { }
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: (UIImage?) -> Void
        init(onPick: @escaping (UIImage?) -> Void) { self.onPick = onPick }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { onPick(nil); return }
            provider.loadObject(ofClass: UIImage.self) { obj, _ in
                DispatchQueue.main.async { self.onPick(obj as? UIImage) }
            }
        }
    }
}

enum ProxyTester {
    static func test(_ raw: String, completion: @escaping (Bool, String) -> Void) {
        guard let p = ProxyParse.parse(raw) else {
            completion(false, "连接失败：代理格式不正确")
            return
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        if #available(iOS 17.0, *) {
            let endpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host(p.host),
                port: NWEndpoint.Port(rawValue: UInt16(p.port)) ?? 7890)
            var pc: ProxyConfiguration
            if p.scheme == "socks5" {
                pc = ProxyConfiguration(socksv5Proxy: endpoint)
            } else {
                pc = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            }
            if let user = p.user, let pw = p.password {
                pc.applyCredential(username: user, password: pw)
            }
            cfg.proxyConfigurations = [pc]
        } else {
            var dict: [AnyHashable: Any] = [:]
            if p.scheme == "socks5" {
                dict["SOCKSEnable"] = 1
                dict["SOCKSProxy"] = p.host
                dict["SOCKSPort"] = p.port
            } else {
                dict["HTTPEnable"] = 1
                dict["HTTPProxy"] = p.host
                dict["HTTPPort"] = p.port
                dict["HTTPSEnable"] = 1
                dict["HTTPSProxy"] = p.host
                dict["HTTPSPort"] = p.port
            }
            cfg.connectionProxyDictionary = dict
        }
        let session = URLSession(configuration: cfg)
        let start = Date()
        let url = URL(string: "https://api.ipify.org?format=json")!
        session.dataTask(with: url) { data, _, error in
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            DispatchQueue.main.async {
                if let error {
                    let ns = error as NSError
                    if ns.code == NSURLErrorTimedOut {
                        completion(false, "连接超时（10 秒）")
                    } else {
                        completion(false, "连接失败：\(error.localizedDescription)")
                    }
                    return
                }
                var ip = ""
                if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    ip = obj["ip"] as? String ?? ""
                }
                let proto = p.scheme.uppercased()
                completion(true, ip.isEmpty
                           ? "连接成功（\(ms)ms）· \(proto) · 出口 IP 未能获取"
                           : "连接成功（\(ms)ms）· \(proto) · 出口 IP \(ip)")
            }
        }.resume()
    }

    static func detectClash(completion: @escaping (Int?) -> Void) {
        let ports = Array(7890...7899)
        var found: Int? = nil
        let group = DispatchGroup()
        let lock = NSLock()
        for port in ports {
            group.enter()
            let conn = NWConnection(host: "127.0.0.1",
                                    port: NWEndpoint.Port(rawValue: UInt16(port))!,
                                    using: .tcp)
            var done = false
            conn.stateUpdateHandler = { state in
                if done { return }
                switch state {
                case .ready:
                    done = true
                    lock.lock(); if found == nil { found = port }; lock.unlock()
                    conn.cancel(); group.leave()
                case .failed, .cancelled:
                    done = true
                    conn.cancel(); group.leave()
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) {
                if !done { done = true; conn.cancel(); group.leave() }
            }
        }
        group.notify(queue: .main) { completion(found) }
    }
}
