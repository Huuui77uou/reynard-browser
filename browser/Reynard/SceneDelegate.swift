//
//  SceneDelegate.swift
//  Reynard
//
//  Created by Minh Ton on 1/2/26.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var browserWindow: BrowserWindow?
    
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = (scene as? UIWindowScene) else { return }
        
        let draggedTabID = connectionOptions.userActivities.lazy.compactMap(\.draggedTabID).first
        let browserWindow = BrowserWindowManager.shared.connect(windowScene, draggedTabID: draggedTabID)
        window = browserWindow.window
        self.browserWindow = browserWindow
        
        handleIncomingURLContexts(connectionOptions.urlContexts)
        openLauncherPageIfNeeded()
        MuseLauncherStore.logStep("scene: connected")
    }

    private var launcherOpened = false

    /// 1.8.3：账号列表做成 Gecko 内部页面（Documents/launcher.html），
    /// 不再弹原生 modal。1.8.2 已排除 -profile/applyProxy/按钮注入/信号处理，
    /// 仍进网页闪退，嫌疑在原生 modal 盖 Gecko scene + dismiss 后导航时序；
    /// 这版全程在 Gecko 内导航：启动打开本地账号页，点账号同页跳 muse.ai。
    private func openLauncherPageIfNeeded() {
        guard !launcherOpened else { return }
        launcherOpened = true
        // 等 Gecko session 就绪再导航；若 session 未 open 导航会被丢弃，
        // 3s/6s 时检查当前 tab 仍是空白页才重试，避免打断用户已点的页面。
        for delay in [1.2, 3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let browserWindow = self.browserWindow else { return }
                let current = (browserWindow.browser.tabManager.selectedTab?.url ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard current.isEmpty || current.hasPrefix("about:") else {
                    MuseLauncherStore.logStep("scene: launcher skip, tab=\(current)")
                    return
                }
                if let url = MuseLauncherStore.launcherPageURL() {
                    MuseLauncherStore.logStep("scene: open launcher page delay=\(delay)")
                    browserWindow.openExternalURL(url)
                } else {
                    MuseLauncherStore.logStep("scene: launcher page generate failed")
                }
            }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        handleIncomingURLContexts(URLContexts)
    }
    
    func sceneDidDisconnect(_ scene: UIScene) {
        guard let browserWindow else {
            return
        }
        
        BrowserWindowManager.shared.disconnect(browserWindow)
        self.browserWindow = nil
        window = nil
    }
    
    func sceneDidBecomeActive(_ scene: UIScene) {
        guard let browserWindow else {
            return
        }
        
        BrowserWindowManager.shared.activate(browserWindow)
        browserWindow.sceneDidBecomeActive()
    }
    
    func sceneWillResignActive(_ scene: UIScene) {
        browserWindow?.sceneWillResignActive()
    }
    
    func windowScene(
        _ windowScene: UIWindowScene,
        didUpdate previousCoordinateSpace: UICoordinateSpace,
        interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
        traitCollection previousTraitCollection: UITraitCollection
    ) {
        browserWindow?.interfaceOrientationDidChange(to: windowScene.interfaceOrientation)
    }
    
    func sceneWillEnterForeground(_ scene: UIScene) {
        browserWindow?.setForeground(true)
    }
    
    func sceneDidEnterBackground(_ scene: UIScene) {
        browserWindow?.setForeground(false)
    }
    
    private func handleIncomingURLContexts(_ urlContexts: Set<UIOpenURLContext>) {
        guard let incomingURL = urlContexts.first?.url,
              let resolvedURL = resolvedBrowserURL(from: incomingURL) else {
            return
        }
        
        browserWindow?.openExternalURL(resolvedURL)
    }
    
    private func resolvedBrowserURL(from incomingURL: URL) -> URL? {
        guard let scheme = incomingURL.scheme?.lowercased() else {
            return nil
        }
        
        if scheme == "http" || scheme == "https" {
            return incomingURL
        }
        
        guard scheme == "reynard",
              let components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: false),
              let encodedURL = components.queryItems?.first(where: { $0.name == "url" })?.value else {
            return nil
        }
        
        return URL(string: encodedURL)
    }
}
