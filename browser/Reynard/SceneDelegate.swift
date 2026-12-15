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
    }

    private var launcherPresented = false
    private var accountButton: UIButton?

    /// 打开先是 Muse 登录器账号列表，选账号后进入 Gecko 浏览 muse.ai。
    private func presentLauncherHomeIfNeeded() {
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
            if let window = self.window, self.accountButton == nil {
                self.installAccountButton(in: window)
            }
            // 等 modal dismiss + 浏览器 viewDidLoad/初始 tab 就绪再导航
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

    /// 浏览中左下角「账号」按钮，随时回账号列表切换。
    private func installAccountButton(in window: UIWindow) {
        let button = UIButton(type: .system)
        button.setTitle("账号", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        button.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.85)
        button.layer.cornerRadius = 16
        button.layer.borderWidth = 0.5
        button.layer.borderColor = UIColor.separator.cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(accountButtonTapped), for: .touchUpInside)
        window.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: window.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            button.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -72),
            button.widthAnchor.constraint(equalToConstant: 56),
            button.heightAnchor.constraint(equalToConstant: 32),
        ])
        accountButton = button
    }

    @objc private func accountButtonTapped() {
        presentLauncherHome()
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
