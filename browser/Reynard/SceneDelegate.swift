//
//  SceneDelegate.swift
//  Muse 登录器 (Gecko 内核版)
//
//  原版登陆器是 SwiftUI @main App；Gecko 引擎要求 main 走
//  GeckoRuntime.main（见 main.swift，mozilla-firefox/firefox 的
//  GeckoView iOS 入口），故此处以 UIHostingController 全屏承载
//  原版 ContentView，界面与原版完全一致，不是 modal 叠加
//  （1.8.x 闪退教训：原生 modal 盖 Gecko scene 疑似崩溃）。
//

import SwiftUI
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var store: AppStore?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        // 1.9.4: ensure auto-approve built-in extension early so its
        // content script injects on first muse.ai load.
        WebController.ensureAutoApproveExtension()
        let store = AppStore()
        self.store = store
        let root = LauncherContentView()
            .environmentObject(store)
            .onAppear {
                // 与原版 MuseLauncherApp 一致：预热当前账号显示登录态。
                if let a = store.current {
                    store.controller(for: a).refreshLoginState()
                }
            }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        self.window = window
        handleURLContexts(connectionOptions.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        handleURLContexts(URLContexts)
    }

    private func handleURLContexts(_ contexts: Set<UIOpenURLContext>) {
        // muselauncher://account/<uuid> 主屏幕快捷方式，与原版 onOpenURL 一致。
        for context in contexts {
            let url = context.url
            if url.host == "account",
               let id = UUID(uuidString: url.lastPathComponent),
               let store,
               let account = store.accounts.first(where: { $0.id == id }) {
                store.select(account)
                store.fullscreen = true
            }
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        store?.persistAllWebState()
        store?.save()
        window = nil
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // 与原版 scenePhase .background/.inactive 处理一致。
        store?.persistAllWebState()
        store?.save()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        store?.persistAllWebState()
        store?.save()
    }
}
