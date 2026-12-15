import SwiftUI

struct DrawerView: View {
    @EnvironmentObject var store: AppStore
    @Binding var tab: Int
    var onConfig: (Account) -> Void
    var onDelete: (Account) -> Void
    var onSettings: () -> Void
    var onMerge: () -> Void
    @State private var query = ""

    private var filtered: [Account] {
        if query.isEmpty { return store.accounts }
        let q = query.lowercased()
        return store.accounts.filter {
            $0.name.lowercased().contains(q) || $0.tags.contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.l.t("Muse 账号", "Muse Accounts"))
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(store.palette.textPrimary)
                    Text(store.l.t("\(store.accounts.count) 个账号 · 相互隔离",
                                   "\(store.accounts.count) accounts · isolated"))
                        .font(.system(size: 13)).foregroundColor(store.palette.textMuted)
                }
                Spacer()
                Button { withAnimation { store.drawerOpen = false } } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(store.palette.iconGray)
                        .frame(width: 38, height: 38)
                }
            }
            .padding(.horizontal, 20).padding(.top, 18)

            if store.taskBoardOn || store.sharedSpaceOn {
                HStack(spacing: 8) {
                    tabButton(0, store.l.t("账号", "Accounts"))
                    if store.taskBoardOn { tabButton(1, store.l.t("任务", "Tasks")) }
                    if store.sharedSpaceOn { tabButton(2, store.l.t("共享区", "Shared")) }
                }
                .padding(.horizontal, 20).padding(.top, 12)
            }

            if tab == 1 && store.taskBoardOn {
                TaskBoardView().environmentObject(store)
            } else if tab == 2 && store.sharedSpaceOn {
                SharedSpaceView().environmentObject(store)
            } else {
                accountList
            }
        }
        .frame(maxHeight: .infinity)
        .background(store.palette.drawerBg.ignoresSafeArea())
    }

    private func tabButton(_ i: Int, _ title: String) -> some View {
        Button { tab = i } label: {
            Text(title).font(.system(size: 13, weight: tab == i ? .semibold : .regular))
                .foregroundColor(tab == i ? .white : store.palette.textMuted)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(tab == i ? store.palette.blue : store.palette.btnGray)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private var accountList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(store.palette.textDim)
                TextField(store.l.t("搜索名称或标签", "Search name or tag"), text: $query)
                    .foregroundColor(store.palette.textPrimary)
                    .autocapitalization(.none).disableAutocorrection(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(store.palette.line, lineWidth: 1))
            .padding(.horizontal, 20).padding(.top, 16)

            ScrollView {
                VStack(spacing: 6) {
                    if filtered.isEmpty {
                        Text(store.l.t("没有匹配的账号", "No matching accounts"))
                            .font(.system(size: 14)).foregroundColor(store.palette.textMuted)
                            .padding(.top, 36)
                    }
                    ForEach(filtered) { a in row(a) }
                    ForEach(store.groups) { g in groupRow(g) }
                }
                .padding(.horizontal, 12).padding(.top, 14)
            }

            Button {
                _ = store.addAccount()
                withAnimation { store.drawerOpen = false }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(store.palette.rowActive)
                        Image(systemName: "plus").foregroundColor(store.palette.blue)
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.l.t("添加 Muse 账号", "Add Muse account"))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(store.palette.textPrimary)
                        Text(store.l.t("新开一个独立无痕的 muse.ai 页面",
                                       "Open a new isolated muse.ai page"))
                            .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                    }
                    Spacer()
                }
                .padding(16)
                .overlay(RoundedRectangle(cornerRadius: 18)
                    .stroke(store.palette.addStroke, style: StrokeStyle(lineWidth: 1.3, dash: [6, 5])))
            }
            .padding(.horizontal, 20).padding(.top, 10)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "shield.fill").font(.system(size: 13))
                    .foregroundColor(store.palette.textDim)
                Text(store.l.t("每个账号使用完全隔离的存储环境，登录后状态持久保留，账号之间互不串数据。",
                               "Each account uses a fully isolated storage environment; logins persist and never mix."))
                    .font(.system(size: 12)).foregroundColor(store.palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.top, 14)

            HStack(spacing: 10) {
                drawerBottomButton(icon: "gearshape", title: store.l.t("全局设置", "Settings")) { onSettings() }
                drawerBottomButton(icon: "person.2", title: store.l.t("合并账号", "Merge")) { onMerge() }
                drawerBottomButton(icon: store.dark ? "sun.max" : "moon",
                                   title: store.dark ? store.l.t("日间", "Light") : store.l.t("夜间", "Dark")) {
                    store.dark.toggle(); store.save()
                    store.controllers.values.forEach { $0.applyTheme(dark: store.dark) }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
        }
    }

    private func drawerBottomButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14))
                Text(title).font(.system(size: 13))
            }
            .foregroundColor(store.palette.textPrimary)
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .background(store.palette.btnGray)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func row(_ a: Account) -> some View {
        let active = store.currentID == a.id && store.currentGroupID == nil
        return HStack(spacing: 12) {
            AvatarView(account: a, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.name).font(.system(size: 17, weight: .medium))
                    .foregroundColor(store.palette.textPrimary).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(store.loggedIn[a.id] == true ? store.palette.green : store.palette.dotOff)
                        .frame(width: 8, height: 8)
                    Text(store.loggedIn[a.id] == true
                         ? store.l.t("已登录 · 独立环境", "Logged in · isolated")
                         : store.l.t("未登录 · 无痕环境", "Not logged in · isolated"))
                        .font(.system(size: 12)).foregroundColor(store.palette.textMuted).lineLimit(1)
                }
                if !a.tags.isEmpty {
                    Text(a.tags.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundColor(store.palette.textDim).lineLimit(1)
                }
            }
            Spacer()
            iconButton("gearshape") { onConfig(a) }
            iconButton("pencil") { onConfig(a) }
            iconButton("trash") { onDelete(a) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(active ? store.palette.rowActive : Color.clear)
        .overlay(alignment: .leading) {
            if active {
                RoundedRectangle(cornerRadius: 2).fill(store.palette.blue)
                    .frame(width: 4).padding(.vertical, 8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
        .onTapGesture {
            store.currentGroupID = nil
            store.select(a)
            withAnimation { store.drawerOpen = false }
        }
        .contextMenu {
            Button(store.l.t("账号配置", "Configure")) { onConfig(a) }
            Menu(store.l.t("调整位置", "Reorder")) {
                Button(store.l.t("上移", "Move up")) { store.move(a, "up") }
                Button(store.l.t("下移", "Move down")) { store.move(a, "down") }
                Button(store.l.t("移到最前面", "Move to top")) { store.move(a, "top") }
                Button(store.l.t("移到最后面", "Move to bottom")) { store.move(a, "bottom") }
            }
            Button(store.l.t("删除账号", "Delete account"), role: .destructive) { onDelete(a) }
        }
    }

    private func groupRow(_ g: MergedGroup) -> some View {
        let members = g.memberIDs.compactMap { id in store.accounts.first { $0.id == id } }
        let logged = members.filter { store.loggedIn[$0.id] == true }.count
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(store.palette.rowActive)
                Image(systemName: "person.2.fill").foregroundColor(store.palette.blue)
                    .font(.system(size: 20))
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(g.name).font(.system(size: 17, weight: .medium))
                    .foregroundColor(store.palette.textPrimary).lineLimit(1)
                Text(store.l.t("当前：\(store.current?.name ?? "-") · 🟢 \(logged)/\(members.count)",
                               "Current: \(store.current?.name ?? "-") · 🟢 \(logged)/\(members.count)"))
                    .font(.system(size: 12)).foregroundColor(store.palette.textMuted).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundColor(store.palette.textDim)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(store.currentGroupID == g.id ? store.palette.rowActive : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
        .onTapGesture {
            store.currentGroupID = g.id
            if let first = members.first { store.select(first) }
            withAnimation { store.drawerOpen = false }
        }
        .contextMenu {
            Button(store.l.t("解散合并", "Dissolve group"), role: .destructive) {
                store.groups.removeAll { $0.id == g.id }
                if store.currentGroupID == g.id { store.currentGroupID = nil }
                store.save()
                store.showToast(store.l.t("已解散合并组「\(g.name)」", "Dissolved group \"\(g.name)\""))
            }
        }
    }

    private func iconButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 17))
                .foregroundColor(store.palette.iconGray)
                .frame(width: 34, height: 38)
        }
        .buttonStyle(.plain)
    }
}
