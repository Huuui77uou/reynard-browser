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
        presentLauncherHomeIfNeeded()
        MuseLauncherStore.logStep("scene: connected")
    }

    private var launcherPresented = false

    /// 打开先是 Muse 登录器账号列表，选账号后进入 Gecko 浏览 muse.ai。
    private func presentLauncherHomeIfNeeded() {
        MuseLauncherStore.logStep("scene: connected")
        guard !launcherPresented, let window else { return }
        launcherPresented = true
        // 1.8.1：不在 scene 连接时 applyProxy/installAccountButton，
        // 等用户选账号进网页、浏览器界面就绪后再做，避免启动时序冲突。
        DispatchQueue.main.async { [weak self] in
            self?.presentLauncherHome()
        }
    }

    private func presentLauncherHome() {
        guard let root = window?.rootViewController else { return }
        let home = MuseLauncherHomeViewController()
        home.onOpenMuse = { [weak self] in
            guard let self else { return }
            MuseLauncherStore.logStep("scene: account selected, navigating")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                if let url = URL(string: "https://muse.ai") {
                    self?.browserWindow?.openExternalURL(url)
                }
            }
        }
        let nav = UINavigationController(rootViewController: home)
        nav.modalPresentationStyle = .fullScreen
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        presenter.present(nav, animated: false)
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
