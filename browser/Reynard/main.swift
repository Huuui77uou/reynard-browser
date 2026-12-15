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

private func configureSandboxExtension()
// 1.9.2: 启动即在共享 Documents 写日志，确保文件 App 可见该文件夹。
if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
    let f = docs.appendingPathComponent("launcher-crash.log")
    let line = "\(Date()) [1.9.2] app start, documents=\(docs.path)\n"
    if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.synchronize(); h.closeFile() }
    else { try? line.data(using: .utf8)!.write(to: f) }
} {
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

configureSandboxExtension()
// 1.9.2: 启动即在共享 Documents 写日志，确保文件 App 可见该文件夹。
if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
    let f = docs.appendingPathComponent("launcher-crash.log")
    let line = "\(Date()) [1.9.2] app start, documents=\(docs.path)\n"
    if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.synchronize(); h.closeFile() }
    else { try? line.data(using: .utf8)!.write(to: f) }
}

_ = NotificationCenter.default.addObserver(forName: Notification.Name("GeckoView.BuildMenu"), object: nil, queue: .main) { notification in
    guard let builder = notification.object as? UIMenuBuilder else { return }
    ApplicationMenuBuilder.build(with: builder)
}

// 1.9.0：原版登陆器界面/功能不变，只换 Gecko 内核（见 README-1.9.0.md）。
GeckoRuntime.main(argc: CommandLine.argc, argv: CommandLine.unsafeArgv)
