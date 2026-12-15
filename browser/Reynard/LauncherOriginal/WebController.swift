import SwiftUI
import Combine
import UIKit
import GeckoView

// Muse 登陆器原版 WebController 的 Gecko 内核版。
// 对外接口与原版 WKWebView 版保持一致（isLoading/hasLoaded/loadFailed/
// currentURL/pageTitle/isExternal/loadHome/retry/goBackToMuse/persistState/
// refreshLoginState/destroyWebViewOnly/destroyData/applyTheme/
// updateAutoApprove），原版 SwiftUI 界面代码原样保留、零改动。
//
// 内核来源：mozilla-firefox/firefox 仓库的 Gecko 引擎，版本 162
// （tag FIREFOX_162_0_RELEASE），经 Reynard 的 iOS 补丁适配
// iOS 16.2 + TrollStore。账号隔离用 Gecko container
// （sessionContextId = 账号 UUID），cookie/localStorage 按账号隔离，
// 与原版 iOS 17+ 的 WKWebsiteDataStore(forIdentifier:) 等价，
// 且在 iOS 16.2 上即为真隔离（原版 16.2 只能快照恢复）。

final class WebController: NSObject, ObservableObject {
    let accountID: UUID
    let appliedProxy: String
    weak var store: AppStore?
    private(set) var geckoView: GeckoView!
    private var session: GeckoSession?
    private var promptCoordinator: PromptCoordinator?
    @Published var isLoading = true
    @Published var hasLoaded = false
    @Published var loadFailed = false
    @Published var loadErrorDetail: String = ""
    @Published var degradedNotice: String = ""
    private var degraded = false
    private var accountRef: Account?
    @Published var currentURL: URL? = nil
    @Published var pageTitle: String = ""
    @Published var isExternal = false
    private var canGoBack = false
    private var started = false
    // 1.9.1：session 未就绪时发出的 LoadUri 会被 Gecko 丢弃（1.8.3 已实测
    // 需延迟+重试），且丢弃后无任何回调，遮罩永不消失。改为上窗口后
    // 再发初始 load，并用看门狗在无 PageStart 时重发、超时出重试按钮。
    private var pageStarted = false
    private var initialLoadPending = true
    private var loadAttempts = 0
    private var watchdog: DispatchWorkItem?
    // 1.9.4 auto-approve: built-in WebExtension content script
    // (autoapprove-extension/, copied into GeckoView.framework by
    // AddGecko.sh) + native messaging toggle. GeckoSession has no
    // evaluateJavaScript API, so this is the injection path, same
    // mechanism as Reynard's ReaderView built-in extension.
    private var autoApprovePort: AddonPort?
    static let autoApproveExtensionID = "autoapprove@muselauncher"
    private static var autoApproveEnsureTask: Task<Void, Never>?
    static func ensureAutoApproveExtension() {
        guard autoApproveEnsureTask == nil else { return }
        autoApproveEnsureTask = Task {
            do {
                _ = try await AddonRuntime.shared.ensureBuiltIn(
                    location: "resource://app/extensions/autoapprove/",
                    id: autoApproveExtensionID)
                log("autoapprove extension ensured")
            } catch {
                log("autoapprove extension ensure failed: \(error)")
            }
        }
    }

    private static let logQueue = DispatchQueue(label: "launcher.log", qos: .utility)
    static func log(_ msg: String) {
        // 1.9.3: async log, no fsync on main thread during load.
        let line = "\(Date()) [1.9.4] \(msg)\n"
        logQueue.async {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let file = dir.appendingPathComponent("launcher-crash.log")
            if let h = try? FileHandle(forWritingTo: file) {
                h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
            } else { try? line.data(using: .utf8)!.write(to: file) }
        }
    }

    // 1.9.3 isolation fix: Gecko requires sessionContextId matching
    // /^gvctx(-)?([a-f0-9]+)$/ (GeckoViewNavigation.sys.mjs); raw UUID
    // throws "illegal format", navigation init fails, and 1.9.2 silently
    // degraded to the shared default session -> all accounts one login.
    static func safeContextId(_ id: UUID) -> String {
        "gvctx" + id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    init(account: Account, store: AppStore) {
        self.accountID = account.id
        self.appliedProxy = account.proxy
        self.store = store
        super.init()
        accountRef = account
        makeGeckoView(account: account)
    }

    private func makeGeckoView(account: Account, useContainer: Bool = true, useProxy: Bool = true) {
        let settings = GeckoSessionSettings(
            websiteMode: .mobile,
            pageZoom: .default,
            language: LanguageSetting(codes: [store?.l.isEN == true ? "en-US" : "zh-CN"])
        )
        let session = GeckoSession(
            settings: settings,
            isPrivateMode: false,
            isAddonPopup: false,
            contextId: useContainer ? Self.safeContextId(account.id) : nil
        )
        session.progressDelegate = self
        session.navigationDelegate = self
        session.contentDelegate = self
        session.permissionDelegate = self
        // 文件选择/弹窗/分享等走 Reynard 现成的 PromptPresenter，
        // 与浏览器版同一套实现，保证上传附件可用。
        let presenter = PromptPresenter(window: { [weak self] in
            self?.geckoView?.window
        })
        let coordinator = PromptCoordinator(presenter: presenter)
        promptCoordinator = coordinator
        session.promptDelegate = coordinator
        Self.ensureAutoApproveExtension()
        session.setAddonMessageDelegate(
            self, extensionID: Self.autoApproveExtensionID,
            nativeApp: "museAutoApprove")

        let gv = geckoView ?? GeckoView(frame: .zero)
        gv.backgroundColor = store?.dark == true
            ? UIColor(red: 0.07, green: 0.075, blue: 0.08, alpha: 1) : .white
        // 1.9.3: write proxy prefs BEFORE open so first load uses them directly.
        if useProxy { applyProxyPrefs() } else { GeckoRuntime.setDefaultPrefs(["network.proxy.type": 0]) }
        session.open()
        session.setActive(true)
        session.setFocused(true)
        gv.session = session
        self.session = session
        self.geckoView = gv
        Self.log("session open, container=\(useContainer) proxy=\(useProxy) contextId=\(useContainer ? Self.safeContextId(account.id) : "nil")")
    }

    // MARK: Proxy (Gecko prefs are profile-global; applied for current account)
    func applyProxyPrefs() {
        guard let p = ProxyParse.parse(appliedProxy) else {
            GeckoRuntime.setDefaultPrefs(["network.proxy.type": 0])
            return
        }
        if p.scheme == "socks5" {
            GeckoRuntime.setDefaultPrefs([
                "network.proxy.type": 1,
                "network.proxy.socks": p.host,
                "network.proxy.socks_port": p.port,
                "network.proxy.socks_version": 5,
                "network.proxy.socks_remote_dns": true,
                "network.proxy.share_proxy_settings": true,
            ])
        } else {
            GeckoRuntime.setDefaultPrefs([
                "network.proxy.type": 1,
                "network.proxy.http": p.host,
                "network.proxy.http_port": p.port,
                "network.proxy.ssl": p.host,
                "network.proxy.ssl_port": p.port,
                "network.proxy.share_proxy_settings": true,
            ])
        }
        // 带账号密码的代理认证 Gecko prefs 无直接入口，暂不支持（见报告）。
    }

    func loadHome() {
        loadFailed = false
        pageStarted = false
        loadAttempts = 0
        sendLoad("https://muse.ai")
        scheduleWatchdog()
    }

    private func sendLoad(_ url: String) {
        loadAttempts += 1
        Self.log("load attempt \(loadAttempts): \(url) inWindow=\(geckoView?.window != nil)")
        session?.load(url)
    }

    // GeckoView 上窗口后调用（WebViewHost.makeUIView/updateUIView）。
    func startInitialLoadIfNeeded() {
        guard initialLoadPending else { return }
        initialLoadPending = false
        // 1.9.4: if auto-approve is on, wait briefly for the built-in
        // extension to be ensured so its content script is injected on
        // first load; when off, load immediately (no speed regression).
        if (store?.autoApproveLevel ?? 0) > 0, let task = Self.autoApproveEnsureTask {
            Self.log("view in window, waiting autoapprove extension ensure (max 5s)")
            Task { @MainActor [weak self] in
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { await task.value }
                    group.addTask { try? await Task.sleep(nanoseconds: 5_000_000_000) }
                    await group.next()
                    group.cancelAll()
                }
                self?.loadHome()
            }
            return
        }
        Self.log("view in window, starting initial load immediately (1.9.3: no fixed 1.2s delay)")
        // 1.9.3: view already in window; send load now. Watchdog resends
        // only if Gecko drops it (no PageStart), instead of always waiting.
        loadHome()
    }

    private func scheduleWatchdog() {
        watchdog?.cancel()
        // 1.9.3: 4/10s 无 PageStart 才重发（过早重发会重启正在进行的导航）；25s 出重试，
        // 不再无限停在「正在加载独立环境」遮罩。
        for delay in [4.0, 10.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, !self.pageStarted, !self.hasLoaded, !self.loadFailed else { return }
                Self.log("watchdog \(delay)s: no PageStart, resending load")
                self.sendLoad("https://muse.ai")
            }
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.hasLoaded else { return }
            if self.pageStarted {
                // 页面已开始加载但 PageStop 未回：撤遮罩显示页面本身。
                Self.log("watchdog 25s: page started but no PageStop, revealing page")
                self.isLoading = false
                self.hasLoaded = true
            } else {
                Self.log("watchdog 25s: no PageStart after \(self.loadAttempts) attempts")
                self.handleLoadFailure(detail: "watchdog: no PageStart after \(self.loadAttempts) attempts (no onLoadError callback)")
            }
        }
        watchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: item)
    }
    // 1.9.2 降级：带 container+proxy 失败时自动降级为默认 session
    // （无 contextId，与官方 Reynard 浏览器一致）+ 无 proxy 重试一次，
    // 以区分 container/proxy 问题还是 session 本身问题。
    func handleLoadFailure(detail: String) {
        // 1.9.3: NO auto-degrade to shared default session (that broke
        // isolation silently). Stay in this account's container; user
        // retries from failure screen.
        Self.log("load failure (staying isolated, no degrade): \(detail)")
        loadErrorDetail = detail
        isLoading = false
        loadFailed = true
    }
    func loadURL(_ url: URL) {
        loadFailed = false
        session?.load(url.absoluteString)
    }
    func retry() {
        loadFailed = false
        if pageStarted { session?.reload() } else { loadHome() }
    }
    func goBackToMuse() {
        if canGoBack { session?.goBack() } else { loadHome() }
    }

    func setActive(_ active: Bool) {
        guard let session, session.isOpen() else { return }
        if active && !degraded { applyProxyPrefs() }
        session.setActive(active)
        session.setFocused(active)
    }

    // MARK: State persistence
    // Gecko container 自行持久化 cookie/localStorage，无需原版快照逻辑。
    func persistState() {
        session?.flushSessionState()
    }

    func refreshLoginState() {
        // Gecko 无 cookie 读取 API，按当前 URL 推断登录态：
        // 在 muse.ai 且不在登录页视为已登录。
        guard let url = currentURL, url.host?.hasSuffix("muse.ai") == true else { return }
        let logged = !url.path.lowercased().contains("login")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.store?.loggedIn[self.accountID] = logged
        }
    }

    func destroyWebViewOnly() {
        persistState()
        session?.close()
        session = nil
        geckoView?.session = nil
        geckoView?.removeFromSuperview()
    }

    func destroyData() {
        // GeckoStorageController 只能整 profile 清理，无按 container 清理 API；
        // 关闭 session 后该 container 数据不再被使用，彻底清除需整 profile。
        destroyWebViewOnly()
    }

    // MARK: Theme + auto-approve
    func applyTheme(dark: Bool) {
        geckoView?.overrideUserInterfaceStyle = dark ? .dark : .light
        // 原版靠注入 JS 写 localStorage 主题；GeckoView 无 JS 注入 API，
        // 页面 color-scheme 跟随系统 trait（overrideUserInterfaceStyle）。
    }

    // 与原版 WKWebView 版相同的等级语义：L1 仅当前观看账号，
    // L2/L3 全部账号；L0 关闭。状态经 native port 发给 content script。
    var autoApproveEligible: Bool {
        guard let store else { return false }
        let level = store.autoApproveLevel
        return level >= 2 || (level == 1 && store.currentID == accountID)
    }

    func updateAutoApprove() {
        Self.ensureAutoApproveExtension()
        let enabled = autoApproveEligible
        Self.log("autoapprove update level=\(store?.autoApproveLevel ?? -1) enabled=\(enabled) port=\(autoApprovePort != nil)")
        autoApprovePort?.postMessage(["action": "setEnabled", "enabled": enabled])
    }

    // MARK: Download (external response)
    fileprivate func handleDownload(_ response: WebResponse) {
        let name = Self.downloadFilename(response)
        store?.downloadMessage = store?.l.t("正在下载：\(name)", "Downloading: \(name)")
        let dir = AppStore.docsDir.appendingPathComponent("Muse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var dest = dir.appendingPathComponent(name)
        var n = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            let base = dest.deletingPathExtension().lastPathComponent
            dest = dir.appendingPathComponent("\(base)-\(n).\(dest.pathExtension)")
            n += 1
        }
        guard let body = response.body else {
            store?.downloadMessage = nil
            store?.showToast(store?.l.t("下载失败，请检查网络或代理后重试",
                                        "Download failed, check network or proxy") ?? "")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ok = false
            if let out = OutputStream(url: dest, append: false) {
                body.open(); out.open()
                var buffer = [UInt8](repeating: 0, count: 64 * 1024)
                ok = true
                while body.hasBytesAvailable {
                    let read = body.read(&buffer, maxLength: buffer.count)
                    if read < 0 { ok = false; break }
                    if read == 0 { break }
                    var written = 0
                    while written < read {
                        let w = out.write(Array(buffer[written..<read]), maxLength: read - written)
                        if w <= 0 { ok = false; break }
                        written += w
                    }
                    if !ok { break }
                }
                body.close(); out.close()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.store?.downloadMessage = nil
                if ok {
                    self.store?.showToast(self.store?.l.t(
                        "下载完成 · 文件/Muse/\(dest.lastPathComponent)",
                        "Downloaded · Files/Muse/\(dest.lastPathComponent)") ?? "")
                    if self.store?.sharedAutoArchive == true {
                        SharedSpace.archive(dest)
                        self.store?.showToast(self.store?.l.t(
                            "已自动收录到共享区：\(dest.lastPathComponent)",
                            "Archived to shared space: \(dest.lastPathComponent)") ?? "")
                    }
                } else {
                    self.store?.showToast(self.store?.l.t(
                        "下载失败，请检查网络或代理后重试",
                        "Download failed, check network or proxy") ?? "")
                }
            }
        }
    }

    private static func downloadFilename(_ response: WebResponse) -> String {
        if let cd = response.header("Content-Disposition"),
           let range = cd.range(of: "filename=") {
            var name = String(cd[range.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"; "))
            if name.hasPrefix("UTF-8''") {
                name = String(name.dropFirst(7)).removingPercentEncoding ?? name
            }
            if !name.isEmpty { return name }
        }
        let last = URL(string: response.uri)?.lastPathComponent ?? ""
        return last.isEmpty ? "download" : last
    }
}

extension WebController: ProgressDelegate, NavigationDelegate, ContentDelegate,
                         PermissionEmbedderDelegate {
    // Progress
    func onPageStart(session: GeckoSession, url: String) {
        pageStarted = true
        isLoading = true
        // 1.9.3: reveal page at PageStart instead of waiting for PageStop
        // (heavy SPA PageStop is late; mask made it feel much slower).
        hasLoaded = true
        WebController.log("PageStart: \(url)")
    }
    func onPageStop(session: GeckoSession, success: Bool) {
        WebController.log("PageStop success=\(success)")
        isLoading = false
        if success {
            hasLoaded = true
            loadFailed = false
        }
        if let store {
            applyTheme(dark: store.dark)
            updateAutoApprove()
            if let a = store.accounts.first(where: { $0.id == accountID }),
               let u = currentURL {
                store.recordHistory(account: a, title: pageTitle, url: u.absoluteString)
            }
        }
        refreshLoginState()
        persistState()
    }

    // Navigation
    func onLocationChange(session: GeckoSession, url: String?,
                          permissions: [ContentPermission]) {
        guard let url, let u = URL(string: url) else { return }
        currentURL = u
        isExternal = !(u.host?.hasSuffix("muse.ai") ?? true)
        refreshLoginState()
    }
    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        self.canGoBack = canGoBack
    }
    func onLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        if let url = URL(string: request.uri),
           !["http", "https", "about", "blob", "data", "file"].contains(url.scheme ?? "") {
            await MainActor.run { UIApplication.shared.open(url) }
            return .deny
        }
        return .allow
    }
    func onNewSession(session: GeckoSession, uri: String, windowId: String,
                      target: LoadRequestTarget) async -> GeckoSession? {
        // target=_blank 在当前账号 session 内打开，与原版 createWebView 行为一致。
        await MainActor.run { [weak self] in self?.session?.load(uri) }
        return nil
    }
    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        let detail = "onLoadError kind=\(error.kind.rawValue) uri=\(error.uri ?? "nil") cert=\(error.certificate != nil)"
        WebController.log(detail)
        DispatchQueue.main.async { [weak self] in self?.handleLoadFailure(detail: detail) }
        return nil
    }

    // Content
    func onTitleChange(session: GeckoSession, title: String) {
        pageTitle = title
    }
    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        handleDownload(response)
    }
    func onCrash(session: GeckoSession) {
        WebController.log("onCrash")
        DispatchQueue.main.async { [weak self] in self?.handleLoadFailure(detail: "onCrash: content process crashed") }
    }

    // Permission: 与原版 WKUIDelegate 媒体权限 grant 一致
    func permissionDelegate(decideContentPermission permission: ContentPermission,
                            session: GeckoSession) async -> ContentPermission.Value {
        .allow
    }
    func permissionDelegate(decideMediaPermission request: MediaPermissionRequest,
                            session: GeckoSession) async -> Bool {
        true
    }
}

// MARK: Auto-approve native messaging (content script <-> native)
extension WebController: AddonMessageDelegate, AddonPortDelegate {
    func addonPortDidConnect(_ port: AddonPort) {
        autoApprovePort = port
        port.delegate = self
        WebController.log("autoapprove port connected url=\(port.sender.url ?? "nil")")
        updateAutoApprove()
    }
    func addonPort(_ port: AddonPort, didReceive message: Any) {
        // Content script asks for current state on (re)connect.
        if let dict = message as? [String: Any],
           dict["action"] as? String == "getState" {
            updateAutoApprove()
        }
    }
    func addonPortDidDisconnect(_ port: AddonPort) {
        if autoApprovePort === port { autoApprovePort = nil }
        WebController.log("autoapprove port disconnected")
    }
}

struct WebViewHost: UIViewRepresentable {
    let controller: WebController
    func makeCoordinator() -> WebController { controller }
    func makeUIView(context: Context) -> GeckoView {
        controller.setActive(true)
        DispatchQueue.main.async { controller.startInitialLoadIfNeeded() }
        return controller.geckoView
    }
    func updateUIView(_ uiView: GeckoView, context: Context) {
        if uiView.window != nil { controller.startInitialLoadIfNeeded() }
    }
    static func dismantleUIView(_ uiView: GeckoView, coordinator: WebController) {
        // 账号切换时停活旧 session，避免多账号同时活跃抢代理/资源。
        coordinator.setActive(false)
    }
}

enum SharedSpace {
    static var dir: URL {
        let d = AppStore.docsDir.appendingPathComponent("SharedSpace", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func archive(_ file: URL) {
        let dest = dir.appendingPathComponent(file.lastPathComponent)
        try? FileManager.default.copyItem(at: file, to: dest)
    }
    static func files() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]))?
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }
}
