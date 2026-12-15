import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) { }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var exportURL: URL? = nil
    @State private var includeCreds = false
    @State private var showExportWarn = false
    @State private var showImporter = false
    @State private var updateStatus = ""
    @State private var checkingUpdate = false
    @State private var pendingApproveLevel: Int? = nil

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    section(store.l.t("外观主题", "Appearance")) {
                        row(store.dark ? store.l.t("当前：夜间模式（实时同步网页）", "Current: Dark (synced to web)")
                                       : store.l.t("当前：日间模式（实时同步网页）", "Current: Light (synced to web)"),
                            button: store.dark ? store.l.t("切到日间", "Light") : store.l.t("切到夜间", "Dark")) {
                            store.dark.toggle(); store.save()
                            store.controllers.values.forEach { $0.applyTheme(dark: store.dark) }
                        }
                    }
                    section(store.l.t("界面语言", "Language")) {
                        HStack(spacing: 8) {
                            langButton(.system, store.l.t("跟随系统", "System"))
                            langButton(.zh, "简体中文")
                            langButton(.en, "English")
                        }
                    }
                    section(store.l.t("自动审批助手", "Auto-Approve Assistant")) {
                        Text(store.l.t("自动点击 muse.ai 网页「始终允许/允许/审核」弹窗（拒绝族与历史记录永不点击）：",
                                       "Auto-clicks Always allow / Allow / Review dialogs (never Deny or History):"))
                            .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                        ForEach(0...3, id: \.self) { level in
                            Button {
                                if level == 0 {
                                    store.autoApproveLevel = 0; store.save()
                                    store.controllers.values.forEach { $0.updateAutoApprove() }
                                    store.showToast(store.l.t("已关闭自动审批助手", "Auto-approve off"))
                                } else {
                                    pendingApproveLevel = level
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: store.autoApproveLevel == level
                                          ? "largecircle.fill.circle" : "circle")
                                        .foregroundColor(store.palette.blue)
                                    Text(approveText(level))
                                        .font(.system(size: 13))
                                        .foregroundColor(store.palette.textPrimary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                }
                                .padding(12)
                                .background(store.autoApproveLevel == level ? store.palette.rowActive : store.palette.inputBg)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    section(store.l.t("主任务面板（跨账号简报）", "Task Board")) {
                        toggleRow(store.taskBoardOn
                                  ? store.l.t("已开启 · 实时汇总各账号对话（抽屉「任务」页）", "On · see Tasks tab in drawer")
                                  : store.l.t("已关闭 · 侧边栏不显示入口", "Off · hidden in drawer"),
                                  isOn: Binding(get: { store.taskBoardOn }, set: {
                                      store.taskBoardOn = $0; store.save()
                                  }))
                    }
                    section(store.l.t("本地共享区（多号接力）", "Shared Space")) {
                        Text(store.l.t("零登录本地共享工作区：跨账号汇总下载产物与笔记（抽屉「共享区」页）。",
                                       "Local shared workspace for downloads and notes across accounts."))
                            .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                        toggleRow(store.l.t("开启共享区", "Enable shared space"),
                                  isOn: Binding(get: { store.sharedSpaceOn }, set: {
                                      store.sharedSpaceOn = $0; store.save()
                                  }))
                        toggleRow(store.l.t("自动收录下载文件", "Auto-archive downloads"),
                                  isOn: Binding(get: { store.sharedAutoArchive }, set: {
                                      store.sharedAutoArchive = $0; store.save()
                                  }))
                    }
                    section(store.l.t("账号备份", "Account Backup")) {
                        Text(store.l.t("把名称、代理、顺序、标签和头像导出为 JSON 文件。默认不导出代理密码；登录态不导出，恢复后需重新登录。",
                                       "Export name/proxy/order/tags/avatar as JSON. Proxy passwords excluded by default; logins are not exported."))
                            .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                        HStack(spacing: 10) {
                            Button(store.l.t("导出", "Export")) { showExportWarn = true }
                                .frame(maxWidth: .infinity).padding(.vertical, 11)
                                .background(store.palette.blue).foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            Button(store.l.t("导入", "Import")) { showImporter = true }
                                .frame(maxWidth: .infinity).padding(.vertical, 11)
                                .background(store.palette.btnGray)
                                .foregroundColor(store.palette.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    section(store.l.t("版本更新", "Updates")) {
                        row(store.l.t("当前版本 v1.6.1（iOS 版）", "Current version v1.6.1 (iOS)"),
                            button: checkingUpdate ? store.l.t("检查中…", "Checking…")
                                                   : store.l.t("检查更新", "Check")) {
                            checkUpdate()
                        }
                        if !updateStatus.isEmpty {
                            Text(updateStatus).font(.system(size: 13))
                                .foregroundColor(store.palette.textPrimary)
                        }
                    }
                    Text(store.l.t("无统计、无上报、无第三方 SDK。卸载即清除本机隔离数据。与 Meta / muse.ai 官方无关。",
                                   "No analytics, no telemetry, no third-party SDKs. Uninstalling removes all local data. Unofficial, not affiliated with Meta."))
                        .font(.system(size: 12)).foregroundColor(store.palette.textDim)
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .background(store.palette.bg.ignoresSafeArea())
            .navigationTitle(store.l.t("全局设置", "Global Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(content: {
                SwiftUI.ToolbarItem(placement: .navigationBarTrailing) {
                    Button(store.l.t("完成", "Done")) { dismiss() }
                }
            })
        }
        .navigationViewStyle(.stack)
        .alert(store.l.t("导出账号备份？", "Export backup?"), isPresented: $showExportWarn) {
            Button(store.l.t("不含凭据导出", "Export without credentials")) { doExport(false) }
            Button(store.l.t("包含代理用户名和密码", "Include proxy credentials"), role: .destructive) { doExport(true) }
            Button(store.l.t("取消", "Cancel"), role: .cancel) { }
        } message: {
            Text(store.l.t("默认导出的备份只含代理地址，不含用户名和密码。包含凭据的文件请妥善保管，不要分享或上传到别处。",
                           "Default export excludes proxy credentials. Keep credential files private."))
        }
        .alert(store.l.t("开启自动审批助手", "Enable auto-approve"),
               isPresented: Binding(get: { pendingApproveLevel != nil },
                                    set: { if !$0 { pendingApproveLevel = nil } })) {
            Button(store.l.t("开启", "Enable")) {
                if let lv = pendingApproveLevel {
                    store.autoApproveLevel = lv; store.save()
                    store.controllers.values.forEach { $0.updateAutoApprove() }
                    store.showToast(store.l.t("自动审批已设为 L\(lv)", "Auto-approve set to L\(lv)"))
                }
                pendingApproveLevel = nil
            }
            Button(store.l.t("取消", "Cancel"), role: .cancel) { pendingApproveLevel = nil }
        } message: {
            Text(store.l.t("应用会在 muse.ai 页面自动点击「始终允许 / 允许 / 审核」等审批按钮（拒绝族和历史记录不会被点击）。可随时在全局设置中降级或关闭。",
                           "The app will auto-click approval buttons on muse.ai (never Deny/History). You can turn it off anytime."))
        }
        .sheet(item: Binding(get: { exportURL.map { ShareItem(url: $0) } },
                             set: { exportURL = $0?.url })) { item in
            ShareSheet(items: [item.url])
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let n = store.importBackup(data) {
                    store.showToast(store.l.t("已导入 \(n) 个账号", "Imported \(n) accounts"))
                } else {
                    store.showToast(store.l.t("导入失败：文件不是有效的账号备份", "Import failed: invalid backup"))
                }
            case .failure:
                store.showToast(store.l.t("导入失败，请检查文件后重试", "Import failed"))
            }
        }
    }

    private func approveText(_ level: Int) -> String {
        switch level {
        case 0: return store.l.t("L0 · 关闭（默认）\n不自动点击，零额外耗电与内存开销",
                                 "L0 · Off (default)\nNo auto-clicking")
        case 1: return store.l.t("L1 · 仅当前页（省电推荐）\n仅对当前观看的账号自动审批；切号或退后台暂停",
                                 "L1 · Current page only\nOnly the account you are viewing")
        case 2: return store.l.t("L2 · 多账号同步（切号不中断）\nApp 在前台时，切去其他账号原号继续审批",
                                 "L2 · Multi-account\nKeeps approving other accounts in foreground")
        default: return store.l.t("L3 · 全后台保活（退后台不暂停）\n注：iOS 系统会冻结后台网页，退后台后审批会暂停，回前台自动恢复",
                                  "L3 · Background keep-alive\nNote: iOS freezes background web views; resumes in foreground")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 17, weight: .semibold))
                .foregroundColor(store.palette.textPrimary)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.palette.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    private func row(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(text).font(.system(size: 13)).foregroundColor(store.palette.textMuted)
            Spacer()
            Button(button, action: action)
                .font(.system(size: 14))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(store.palette.btnGray)
                .foregroundColor(store.palette.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
    private func toggleRow(_ text: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(text).font(.system(size: 13)).foregroundColor(store.palette.textPrimary)
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().tint(store.palette.blue)
        }
    }
    private func langButton(_ lang: AppLanguage, _ title: String) -> some View {
        Button {
            store.language = lang; store.save()
            store.showToast(store.l.t("界面语言已更新", "Language updated"))
        } label: {
            Text(title).font(.system(size: 13, weight: store.language == lang ? .semibold : .regular))
                .foregroundColor(store.language == lang ? .white : store.palette.textPrimary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(store.language == lang ? store.palette.blue : store.palette.btnGray)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func doExport(_ includeCreds: Bool) {
        guard let data = store.backupJSON(includeCredentials: includeCreds) else {
            store.showToast(store.l.t("导出失败，请检查存储空间后重试", "Export failed"))
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("muse-launcher-backup.json")
        try? data.write(to: url)
        exportURL = url
    }

    private func checkUpdate() {
        checkingUpdate = true
        updateStatus = store.l.t("检查中…", "Checking…")
        let url = URL(string: "https://api.github.com/repos/seekstars306/muse-launcher/releases/latest")!
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                checkingUpdate = false
                if error != nil || data == nil {
                    updateStatus = store.l.t("检查更新失败，请检查网络或代理后重试", "Update check failed")
                    return
                }
                if let obj = try? JSONSerialization.jsonObject(with: data!) as? [String: Any],
                   let tag = obj["tag_name"] as? String {
                    let latest = tag.replacingOccurrences(of: "v", with: "")
                    updateStatus = latest == "1.6.1"
                        ? store.l.t("已是最新版本（v1.6.1）", "Already up to date (v1.6.1)")
                        : store.l.t("发现新版本 v\(latest)（原项目 Android 版），iOS 版需重新打包",
                                    "New version v\(latest) found upstream; iOS build needs repackaging")
                } else {
                    updateStatus = store.l.t("检查更新失败，请检查网络或代理后重试", "Update check failed")
                }
            }
        }.resume()
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: Merge group
struct MergeGroupView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    var existing: MergedGroup?
    @State private var name = "联合工作组"
    @State private var selected: Set<UUID> = []
    @State private var autoHandoff = false
    @State private var sticky = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(store.l.t("勾选至少 2 个账号合并为 1 个侧栏统一入口。",
                                   "Select at least 2 accounts to merge into one entry."))
                        .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                    TextField(store.l.t("合并组名称", "Group name"), text: $name)
                        .padding(14).background(store.palette.cardBg)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    ForEach(store.accounts) { a in
                        Button {
                            if selected.contains(a.id) { selected.remove(a.id) } else { selected.insert(a.id) }
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(account: a, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.name).foregroundColor(store.palette.textPrimary)
                                    Text(store.loggedIn[a.id] == true
                                         ? store.l.t("已登录", "Logged in")
                                         : store.l.t("未登录", "Not logged in"))
                                        .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                                }
                                Spacer()
                                Image(systemName: selected.contains(a.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(store.palette.blue)
                            }
                            .padding(12).background(store.palette.cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    Toggle(store.l.t("自动接力（额度受限时提示换号续聊）", "Auto handoff prompt"),
                           isOn: $autoHandoff).tint(store.palette.blue)
                    Toggle(store.l.t("重度媒体防切", "Sticky for heavy media"), isOn: $sticky)
                        .tint(store.palette.blue)
                    Button {
                        guard selected.count >= 2 else {
                            store.showToast(store.l.t("请至少勾选 2 个账号才能合并",
                                                      "Select at least 2 accounts"))
                            return
                        }
                        var g = MergedGroup(name: name.isEmpty ? "联合工作组" : name,
                                            memberIDs: store.accounts.filter { selected.contains($0.id) }.map(\.id),
                                            autoHandoff: autoHandoff, stickyMedia: sticky)
                        if let existing { g.id = existing.id }
                        if let i = store.groups.firstIndex(where: { $0.id == g.id }) {
                            store.groups[i] = g
                        } else {
                            store.groups.append(g)
                        }
                        store.currentGroupID = g.id
                        store.save()
                        store.showToast(store.l.t("已合并为「\(g.name)」", "Merged into \"\(g.name)\""))
                        dismiss()
                    } label: {
                        Text(store.l.t("合并账号", "Merge accounts"))
                            .font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(store.palette.blue)
                            .clipShape(RoundedRectangle(cornerRadius: 26))
                    }
                }
                .padding(16)
            }
            .background(store.palette.bg.ignoresSafeArea())
            .navigationTitle(store.l.t("合并多个账号为统一对话窗", "Merge accounts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(content: {
                SwiftUI.ToolbarItem(placement: .navigationBarLeading) {
                    Button(store.l.t("取消", "Cancel")) { dismiss() }
                }
            })
        }
        .navigationViewStyle(.stack)
        .onAppear {
            if let existing {
                name = existing.name
                selected = Set(existing.memberIDs)
                autoHandoff = existing.autoHandoff
                sticky = existing.stickyMedia
            }
        }
    }
}

// MARK: Task board
struct TaskBoardView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(store.l.t("主任务面板", "Task Board"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(store.palette.textPrimary)
                Spacer()
                Button(store.l.t("全部清除", "Clear all")) {
                    store.history = []; store.save()
                }
                .font(.system(size: 13)).foregroundColor(store.palette.blue)
            }
            .padding(.horizontal, 20).padding(.top, 14)
            if store.history.isEmpty {
                Text(store.l.t("暂无任务\n在任意账号发起对话后，任务简报会出现在这里。\n点击任务可直达对应对话并自动移除。",
                               "No tasks yet.\nStart a conversation in any account and it will appear here."))
                    .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                    .padding(20)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.history) { h in
                            Button {
                                if let a = store.accounts.first(where: { $0.id == h.accountID }) {
                                    store.select(a)
                                    if let url = URL(string: h.url) {
                                        store.controller(for: a).loadURL(url)
                                    }
                                    store.history.removeAll { $0.id == h.id }
                                    store.save()
                                    withAnimation { store.drawerOpen = false }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(h.accountName).font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(store.palette.blue)
                                        Spacer()
                                        Text(h.date, style: .time).font(.system(size: 11))
                                            .foregroundColor(store.palette.textDim)
                                    }
                                    Text(h.title).font(.system(size: 14))
                                        .foregroundColor(store.palette.textPrimary)
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    Text(h.url).font(.system(size: 11))
                                        .foregroundColor(store.palette.textDim).lineLimit(1)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(store.palette.cardBg)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 12)
                }
            }
        }
    }
}

// MARK: Shared space
struct SharedSpaceView: View {
    @EnvironmentObject var store: AppStore
    @State private var files: [URL] = []
    @State private var showImporter = false
    @State private var shareURL: URL? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(store.l.t("本地共享区", "Shared Space"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(store.palette.textPrimary)
                Spacer()
                Text(store.l.t("\(files.count) 项", "\(files.count) items"))
                    .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
            }
            .padding(.horizontal, 20).padding(.top, 14)
            HStack(spacing: 8) {
                smallButton(store.l.t("添加文件", "Add files")) { showImporter = true }
                smallButton(store.l.t("存剪贴板", "Save clipboard")) { saveClipboard() }
                smallButton(store.l.t("清空", "Clear")) {
                    files.forEach { try? FileManager.default.removeItem(at: $0) }
                    reload()
                }
            }
            .padding(.horizontal, 16).padding(.top, 12)
            if files.isEmpty {
                Text(store.l.t("当前共享区为空\n可点「存剪贴板」存回答/JSON，或开启「自动收录下载」汇总各号产出",
                               "Shared space is empty.\nSave clipboard notes or enable auto-archive."))
                    .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                    .padding(20)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(files, id: \.path) { f in
                            HStack(spacing: 10) {
                                Image(systemName: "doc").foregroundColor(store.palette.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.lastPathComponent).font(.system(size: 13))
                                        .foregroundColor(store.palette.textPrimary).lineLimit(1)
                                    Text(fileSize(f)).font(.system(size: 11))
                                        .foregroundColor(store.palette.textDim)
                                }
                                Spacer()
                                Button { shareURL = f } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .foregroundColor(store.palette.iconGray)
                                }
                                Button {
                                    try? FileManager.default.removeItem(at: f); reload()
                                } label: {
                                    Image(systemName: "trash").foregroundColor(store.palette.iconGray)
                                }
                            }
                            .padding(12).background(store.palette.cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 12)
                }
            }
        }
        .onAppear { reload() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    let dest = SharedSpace.dir.appendingPathComponent(url.lastPathComponent)
                    try? FileManager.default.copyItem(at: url, to: dest)
                    if scoped { url.stopAccessingSecurityScopedResource() }
                }
                reload()
                store.showToast(store.l.t("已加入 \(urls.count) 个文件到共享区",
                                          "Added \(urls.count) files"))
            }
        }
        .sheet(item: Binding(get: { shareURL.map { ShareItem(url: $0) } },
                             set: { shareURL = $0?.url })) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13))
                .foregroundColor(store.palette.textPrimary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(store.palette.btnGray)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
    private func reload() { files = SharedSpace.files() }
    private func fileSize(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
    private func saveClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            store.showToast(store.l.t("剪贴板里没有可保存的文本", "Clipboard is empty"))
            return
        }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyyMMdd-HHmmss"
        let name = "note-\(fmt.string(from: Date())).txt"
        try? text.write(to: SharedSpace.dir.appendingPathComponent(name),
                        atomically: true, encoding: .utf8)
        reload()
        store.showToast(store.l.t("已存入共享区：\(name)", "Saved: \(name)"))
    }
}
