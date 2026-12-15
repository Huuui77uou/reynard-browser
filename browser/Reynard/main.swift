//
//  main.swift
//  Reynard
//
//  Created by Minh Ton on 1/2/26.
//

import Foundation
import GeckoView
import UIKit
import Darwin

@available(iOS, introduced: 13.0, obsoleted: 14.0)
private func configureUnsandboxedAppDataDirectories() {
    guard let cachesDirectory = FileManager.default.urls(
        for: .cachesDirectory,
        in: .userDomainMask
    ).first else {
        return
    }
    
    guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
        return
    }
    
    let appDataDirectory = cachesDirectory
        .appendingPathComponent(bundleIdentifier, isDirectory: true)
        .appendingPathComponent(".mozilla", isDirectory: true)
        .appendingPathComponent("firefox", isDirectory: true)
    
    do {
        try FileManager.default.createDirectory(
            at: appDataDirectory,
            withIntermediateDirectories: true
        )
    } catch {
        return
    }
    
    setenv("MOZ_APP_DATA", appDataDirectory.path, 1)
    setenv("MOZ_LOCAL_APP_DATA", appDataDirectory.path, 1)
}

private func configureSandboxExtension() {
    guard let documentsDirectoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
        return
    }
    
    typealias IssueFileExtension = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UInt32) -> UnsafeMutablePointer<CChar>?
    
    // I can't seem to find any public documentation for these stuff on iOS?
    // Also I'm surprised that this works on iOS
    // https://github.com/WebKit/WebKit/blob/main/Source/WTF/wtf/spi/darwin/SandboxSPI.h
    // https://github.com/WebKit/WebKit/blob/main/Source/WebKit/Shared/Cocoa/SandboxExtensionCocoa.mm
    guard let sandboxHandle = dlopen("/usr/lib/system/libsystem_sandbox.dylib", RTLD_LAZY),
          let symbol = dlsym(sandboxHandle, "sandbox_extension_issue_file") else {
        return
    }
    
    let issueFileExtension = unsafeBitCast(symbol, to: IssueFileExtension.self)
    let extensionClass = "com.apple.app-sandbox.read"
    
    guard let token = extensionClass.withCString({ extensionClassPointer in
        documentsDirectoryURL.path.withCString { pathPointer in
            issueFileExtension(extensionClassPointer, pathPointer, 0)
        }
    }) else {
        return
    }
    
    let tokenString = String(cString: token)
    free(UnsafeMutableRawPointer(token))
    setenv("MOZ_DOCUMENTS_SANDBOX_EXTENSION", tokenString, 1)
}

LocalizationBundle.activate()
JITController.shared.start()

if #unavailable(iOS 14.0),
   getEntitlementValue("com.apple.private.security.no-sandbox") {
    configureUnsandboxedAppDataDirectories()
}

configureSandboxExtension()

_ = NotificationCenter.default.addObserver(forName: Notification.Name("GeckoView.BuildMenu"), object: nil, queue: .main) { notification in
    guard let builder = notification.object as? UIMenuBuilder else { return }
    ApplicationMenuBuilder.build(with: builder)
}

// Muse 登录器：按当前账号选独立 Gecko profile 目录启动（cookie/登录态按账号隔离）。
// Gecko 运行时单 profile，切换账号靠重启进程后这里重新选目录。
let launcherLoaded = MuseLauncherStore.load()
let launcherCurrentID = launcherLoaded.currentID ?? launcherLoaded.accounts.first?.id
var launcherArgv = CommandLine.unsafeArgv
var launcherArgc = CommandLine.argc
if let currentID = launcherCurrentID {
    let profileDir = MuseLauncherStore.profileDir(for: currentID)
    try? currentID.uuidString.write(to: MuseLauncherStore.activeMarkerURL, atomically: true, encoding: .utf8)
    // 1.8.1 修复：不要覆盖 MOZ_APP_DATA/MOZ_LOCAL_APP_DATA。
    // 它们是 Gecko 的 app-data 根目录（放 profiles.ini/Profiles），不是 profile 目录本身；
    // 1.8.0 把它们指向空的账号 profile 目录，页面加载后子进程写 session/cache 时闪退。
    // 只用 -profile 指定账号目录，其余与 1.7.0 纯浏览器版保持一致。
    var args: [UnsafeMutablePointer<CChar>?] = [CommandLine.unsafeArgv[0], strdup("-profile"), strdup(profileDir.path)]
    for i in 1..<Int(CommandLine.argc) { args.append(CommandLine.unsafeArgv[i]) }
    args.append(nil)
    let buffer = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: args.count)
    buffer.initialize(from: args, count: args.count)
    launcherArgv = buffer
    launcherArgc = Int32(args.count - 1)
}

// 崩溃日志：写到 Documents/launcher-crash.log，方便下次闪退定位（文件 App 里可见）。
MuseLauncherStore.installCrashLog()
GeckoRuntime.main(argc: launcherArgc, argv: launcherArgv)
