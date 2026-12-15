import SwiftUI
import UIKit

struct AvatarView: View {
    @EnvironmentObject var store: AppStore
    let account: Account
    var size: CGFloat = 44
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let f = account.avatarImageFile,
                   let img = UIImage(contentsOfFile: AppStore.supportDir.appendingPathComponent(f).path) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    ZStack {
                        store.palette.mtileBg
                        Text(account.avatarText.isEmpty ? "m" : account.avatarText)
                            .font(.system(size: size * 0.52, weight: .semibold, design: .serif))
                            .italic()
                            .foregroundColor(Color(hex: 0x2F7CF6))
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28))
            Circle()
                .fill(store.loggedIn[account.id] == true ? store.palette.green : store.palette.dotOff)
                .frame(width: size * 0.26, height: size * 0.26)
                .overlay(Circle().stroke(store.palette.railBg, lineWidth: 2))
                .offset(x: 2, y: 2)
        }
        .frame(width: size, height: size)
    }
}

struct LauncherContentView: View {
    @EnvironmentObject var store: AppStore
    @State private var configAccount: Account? = nil
    @State private var showSettings = false
    @State private var showMerge = false
    @State private var deleteTarget: Account? = nil
    @State private var drawerTab = 0 // 0 accounts 1 tasks 2 shared

    var body: some View {
        ZStack {
            store.palette.bg.ignoresSafeArea()
            HStack(spacing: 0) {
                if !store.fullscreen { rail }
                webArea
            }
            if store.drawerOpen {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { withAnimation { store.drawerOpen = false } }
                HStack(spacing: 0) {
                    drawer
                        .frame(width: min(340, UIScreen.main.bounds.width * 0.82))
                    Spacer()
                }
                .transition(.move(edge: .leading))
            }
            if let toast = store.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 14))
                        .foregroundColor(store.palette.textPrimary)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(store.palette.cardBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(radius: 8)
                        .padding(.bottom, 36)
                }
            }
            if let dl = store.downloadMessage {
                VStack {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(dl).font(.system(size: 13)).foregroundColor(store.palette.textPrimary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(store.palette.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 8)
                    Spacer()
                }
                .padding(.top, 54)
            }
        }
        .preferredColorScheme(store.dark ? .dark : .light)
        .sheet(item: $configAccount) { a in
            ConfigView(account: a).environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showMerge) {
            MergeGroupView(existing: nil).environmentObject(store)
        }
        .confirmationDialog(
            deleteTarget.map { store.l.t("删除 \($0.name) 的隔离环境？\n该账号的登录数据将被清除。",
                                         "Delete \($0.name)'s isolated environment?\nIts login data will be cleared.") } ?? "",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible) {
            Button(store.l.t("删除", "Delete"), role: .destructive) {
                if let a = deleteTarget { store.deleteAccount(a) }
                deleteTarget = nil
            }
            Button(store.l.t("取消", "Cancel"), role: .cancel) { deleteTarget = nil }
        }
        .onOpenURL { url in
            // muselauncher://account/<uuid>  (home-screen shortcut via Shortcuts app)
            if url.host == "account", let id = UUID(uuidString: url.lastPathComponent),
               let a = store.accounts.first(where: { $0.id == id }) {
                store.select(a)
                store.fullscreen = true
            }
        }
    }

    // MARK: Rail
    private var rail: some View {
        VStack(spacing: 14) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { store.drawerOpen = true }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(store.palette.iconPrimary)
                        .frame(width: 44, height: 44)
                    Circle().fill(store.palette.blue).frame(width: 8, height: 8)
                        .offset(x: -2, y: 4)
                }
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    ForEach(store.accounts) { a in
                        Button {
                            store.currentGroupID = nil
                            store.select(a)
                        } label: {
                            AvatarView(account: a, size: 46)
                                .overlay(RoundedRectangle(cornerRadius: 13)
                                    .stroke(store.currentID == a.id && store.currentGroupID == nil
                                            ? store.palette.blue : Color.clear, lineWidth: 2))
                        }
                        .contextMenu {
                            Button(store.l.t("账号配置", "Configure")) { configAccount = a }
                            Button(store.l.t("全屏显示", "Fullscreen")) {
                                store.select(a); store.fullscreen = true
                            }
                        }
                    }
                    ForEach(store.groups) { g in
                        Button {
                            store.currentGroupID = g.id
                            if let first = g.memberIDs.first,
                               let a = store.accounts.first(where: { $0.id == first }) {
                                store.select(a)
                            }
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 13).fill(store.palette.rowActive)
                                Image(systemName: "person.2.fill")
                                    .foregroundColor(store.palette.blue)
                            }
                            .frame(width: 46, height: 46)
                            .overlay(RoundedRectangle(cornerRadius: 13)
                                .stroke(store.currentGroupID == g.id ? store.palette.blue : Color.clear, lineWidth: 2))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            Spacer()
            if let g = store.currentGroup {
                groupBar(g)
            }
            Button {
                store.dark.toggle(); store.save()
                store.controllers.values.forEach { $0.applyTheme(dark: store.dark) }
                store.showToast(store.dark ? store.l.t("已切换为夜间模式", "Dark mode")
                                           : store.l.t("已切换为日间模式", "Light mode"))
            } label: {
                Image(systemName: store.dark ? "sun.max" : "moon")
                    .font(.system(size: 20)).foregroundColor(store.palette.iconGray)
                    .frame(width: 44, height: 40)
            }
            Button { store.fullscreen = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 19)).foregroundColor(store.palette.iconGray)
                    .frame(width: 44, height: 40)
            }
            Button { _ = store.addAccount() } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 13)
                        .stroke(store.palette.railAddStroke, style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                        .foregroundColor(store.palette.blue)
                }
                .frame(width: 46, height: 46)
            }
            .padding(.bottom, 10)
        }
        .frame(width: 64)
        .background(store.palette.railBg.ignoresSafeArea())
    }

    private func groupBar(_ g: MergedGroup) -> some View {
        VStack(spacing: 6) {
            Text(g.name).font(.system(size: 10)).foregroundColor(store.palette.textMuted)
                .lineLimit(2).multilineTextAlignment(.center)
            Button(store.l.t("换号续聊", "Handoff")) { handoff(g) }
                .font(.system(size: 11))
                .padding(.horizontal, 6).padding(.vertical, 5)
                .background(store.palette.btnGray)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .foregroundColor(store.palette.textPrimary)
        }
        .frame(width: 60)
    }

    private func handoff(_ g: MergedGroup) {
        let members = g.memberIDs.compactMap { id in store.accounts.first { $0.id == id } }
        guard members.count > 1, let cur = store.currentID,
              let idx = members.firstIndex(where: { $0.id == cur }) else { return }
        let next = members[(idx + 1) % members.count]
        let from = members[idx]
        UIPasteboard.general.string = store.l.t(
            "接续上一个账号「\(from.name)」的对话继续：请先阅读我粘贴的前序上下文，再继续完成任务，不要重复已完成的部分。",
            "Continue the conversation from account \"\(from.name)\": read the prior context I paste, then continue without redoing finished work.")
        store.select(next)
        store.showToast(store.l.t("已切换至「\(next.name)」，接力词已复制",
                                  "Switched to \"\(next.name)\", handoff prompt copied"))
    }

    // MARK: Web area
    @ViewBuilder
    private var webArea: some View {
        if let a = store.current {
            AccountWebView(account: a, controller: store.controller(for: a))
                .environmentObject(store)
        } else {
            VStack(spacing: 14) {
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.system(size: 48)).foregroundColor(store.palette.textDim)
                Text(store.l.t("还没有 Muse 账号", "No Muse accounts yet"))
                    .font(.system(size: 19, weight: .semibold)).foregroundColor(store.palette.textPrimary)
                Text(store.l.t("每个账号都是一个完全隔离的无痕环境",
                               "Each account is a fully isolated environment"))
                    .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                Button(store.l.t("添加第一个 Muse 账号", "Add your first Muse account")) {
                    _ = store.addAccount()
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                .background(store.palette.blue).foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(store.palette.chatBg)
        }
    }


    // MARK: Drawer
    private var drawer: some View {
        DrawerView(tab: $drawerTab,
                   onConfig: { a in configAccount = a },
                   onDelete: { a in deleteTarget = a },
                   onSettings: { showSettings = true },
                   onMerge: { showMerge = true })
            .environmentObject(store)
    }
}

struct AccountWebView: View {
    @EnvironmentObject var store: AppStore
    let account: Account
    @ObservedObject var controller: WebController
    var body: some View {
        ZStack {
            WebViewHost(controller: controller)
                .id(account.id)
                .ignoresSafeArea(.container, edges: .bottom)
            if controller.isLoading && !controller.hasLoaded {
                VStack(spacing: 14) {
                    AvatarView(account: account, size: 72)
                    Text(account.name).font(.system(size: 20, weight: .semibold))
                        .foregroundColor(store.palette.textPrimary)
                    Text(store.l.t("正在加载独立环境 · 数据互不相通",
                                   "Loading isolated environment"))
                        .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                    ProgressView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(store.palette.chatBg)
            }
            if controller.loadFailed {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 40)).foregroundColor(store.palette.textDim)
                    Text(store.l.t("页面加载失败", "Page failed to load"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(store.palette.textPrimary)
                    Text(store.l.t("请检查网络连接，或到账号配置里确认该账号的代理可用",
                                   "Check your network, or verify this account's proxy in its config"))
                        .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                        .multilineTextAlignment(.center).padding(.horizontal, 32)
                    if !controller.loadErrorDetail.isEmpty {
                        Text(controller.loadErrorDetail)
                            .font(.system(size: 11, design: .monospaced)).foregroundColor(store.palette.textDim)
                            .multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                    if !controller.degradedNotice.isEmpty {
                        Text(controller.degradedNotice)
                            .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                            .multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                    Button(store.l.t("重试", "Retry")) { controller.retry() }
                        .padding(.horizontal, 28).padding(.vertical, 10)
                        .background(store.palette.blue).foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(store.palette.chatBg)
            }
            if controller.isExternal {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            controller.goBackToMuse()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward")
                                Text(store.l.t("返回 Muse", "Back to Muse"))
                            }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(store.palette.textPrimary)
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .background(store.palette.cardBg.opacity(0.96))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(store.palette.blue, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .shadow(radius: 6)
                        }
                        .padding(.trailing, 16).padding(.bottom, 28)
                    }
                }
            }
            if store.fullscreen {
                VStack {
                    HStack {
                        Button {
                            store.fullscreen = false
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(store.palette.textMuted)
                                .frame(width: 26, height: 54)
                                .background(store.palette.cardBg.opacity(0.75))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        Spacer()
                    }
                    .padding(.top, 90)
                    Spacer()
                }
            }
        }
        .background(store.palette.chatBg)
    }
}
