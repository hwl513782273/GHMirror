import SwiftUI
import AppKit

// 主界面：品牌头 + 搜索栏 + 左列表 / 右详情 + 底部下载条。
// 调用时机：App 主窗口唯一入口视图；负责搜索请求分发与选中态管理。
struct ContentView: View {
    @ObservedObject private var api = GitHubAPI.shared
    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var dl = DownloadManager()

    @State private var query = ""
    @State private var repos: [GHRepo] = []
    @State private var selectedID: Int?
    @State private var searching = false
    @State private var statusText = ""
    @State private var showSettings = false
    /// 非空 = 当前列表是「某用户的公开项目」（列表头显示 @用户名 + 返回按钮）
    @State private var userMode: String?
    /// 进用户页之前的搜索现场（仓库列表 / 选中项 / 状态文字），返回时原样恢复，不重复请求
    @State private var savedSearch: (repos: [GHRepo], selected: Int?, status: String)?

    private var selectedRepo: GHRepo? {
        repos.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(spacing: 0) {
            BrandHeader(onSettings: { showSettings = true },
                        onAbout: { AppDelegate.showAbout() })
            Divider().opacity(0.4)

            searchBar

            if !statusText.isEmpty {
                statusStrip
            }
            Divider().opacity(0.4)

            HStack(spacing: 0) {
                RepoListPane(repos: repos,
                             selectedID: $selectedID,
                             searching: searching,
                             statusText: "输入 owner/repo、GitHub 链接\n或仓库关键词后回车",
                             onOpen: { r in
                                 if let u = URL(string: r.htmlURL) { NSWorkspace.shared.open(u) }
                             },
                             userLogin: userMode,
                             onOpenUser: { login in openUser(login) },
                             onBackToSearch: { backToSearch() })
                    .frame(width: 398)

                Divider().opacity(0.4)

                if let r = selectedRepo {
                    DetailPane(repo: r, dl: dl, onOpenUser: { login in openUser(login) }).id(r.id)
                } else {
                    emptyDetail
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)

            Divider().opacity(0.4)
            DownloadBar(dl: dl)
        }
        .background(Theme.bg)
        .environment(\.appFontScale, CGFloat(settings.fontScale))
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear(perform: runLaunchHooks)
        .onReceive(NotificationCenter.default.publisher(for: .ghClearSession)) { _ in
            // 「清除缓存」顺带重置界面：搜索列表、选中项、状态条都算会话缓存
            repos = []
            selectedID = nil
            statusText = "已清除缓存，列表已重置"
        }
        .onChange(of: settings.includeForks) { _ in
            // 切换「含 Fork」后若已有结果，直接按新口径重搜一次
            if !repos.isEmpty && !query.isEmpty { doSearch() }
        }
    }

    /// 自动化验收通道：AUTOSEARCH=owner/repo 时启动即自动搜索（不影响正常使用）
    /// 通道管理自检：把关键结果写到 /tmp，便于在无 UI 注入的环境下验证
    private func runMirrorOps(_ mode: String) {
        let st = AppSettings.shared
        let path = "/tmp/gh_mirror_test.txt"
        var log = ""
        func dump(_ tag: String) {
            log += tag + "：" + st.mirrors.map { "\($0.name)[\($0.builtin ? "内置" : "自定义")\($0.enabled ? "" : "·停用")]" }.joined(separator: " → ") + "\n"
        }
        if mode == "setup" {
            log += "=== SETUP ===\n"
            dump("初始")
            if let err = st.addChannel(name: "我的镜像", prefix: "https://ghproxy.example.com") {
                log += "添加失败：\(err)\n"
            } else {
                log += "添加成功\n"
            }
            if let c = st.mirrors.first(where: { $0.name == "我的镜像" }) {
                var guardCount = 0
                while let i = st.mirrors.firstIndex(where: { $0.id == c.id }), i > 0, guardCount < 10 {
                    st.moveChannel(id: c.id, by: -1)
                    guardCount += 1
                }
            }
            if let i = st.mirrors.firstIndex(where: { $0.name == "gh-proxy.com" }) {
                st.mirrors[i].enabled = false
            }
            dump("调整后")
            let cand = DownloadManager.mirrorCandidates(for: "https://github.com/a/b/releases/download/v1/x.dmg")
            log += "下载候选顺序：\n"
            for (i, c) in cand.enumerated() { log += "  \(i + 1). \(c.name)  \(c.url)\n" }
        } else {
            log += "=== CLEANUP ===\n"
            dump("清理前")
            let countBefore = st.mirrors.count
            if let b = st.mirrors.first(where: { $0.builtin }) {
                st.removeChannel(id: b.id)
                log += "尝试删除内置「\(b.name)」→ 数量 \(countBefore) → \(st.mirrors.count)（应不变）\n"
            }
            if let c = st.mirrors.first(where: { $0.name == "我的镜像" }) {
                st.removeChannel(id: c.id)
                log += "删除自定义「我的镜像」→ 数量 \(countBefore) → \(st.mirrors.count)\n"
            }
            if let i = st.mirrors.firstIndex(where: { $0.name == "gh-proxy.com" }) {
                st.mirrors[i].enabled = true
            }
            dump("清理后")
        }
        var old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        if !old.isEmpty { old += "\n" }
        try? (old + log).write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func runLaunchHooks() {
        if let mode = TestHooks.mirrorOpsAtLaunch() { runMirrorOps(mode) }
        if TestHooks.clearCacheAtLaunch() {
            let before = CacheManager.stats()
            let freed = CacheManager.clear()
            let after = CacheManager.stats()
            let detail = "清理前 total=\(before.total) http=\(before.http) caches=\(before.cachesDir) parts=\(before.parts)(\(before.partCount)个)\n释放=\(freed)\n清理后 total=\(after.total) http=\(after.http) caches=\(after.cachesDir) parts=\(after.parts)\n"
            try? detail.write(toFile: "/tmp/gh_cache_test.txt", atomically: true, encoding: .utf8)
            statusText = "缓存已清理：释放 \(Fmt.bytes(freed))，剩余 \(Fmt.bytes(after.total))"
        }
        if TestHooks.openSettingsAtLaunch() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showSettings = true }
        }
        if let u = TestHooks.openUserAtLaunch() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { openUser(u) }
            return
        }
        guard let s = TestHooks.autoSearch() else { return }
        query = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { doSearch() }
    }

    // MARK: - 搜索栏

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .appFont(11.5)
                    .foregroundStyle(Theme.textDim)
                // 自绘占位文字：原生 prompt 会被输入光标压掉第一个字符
                ZStack(alignment: .leading) {
                    if query.isEmpty {
                        Text("owner/repo、GitHub 链接或关键词")
                            .appFont(12)
                            .foregroundStyle(Theme.textFaint)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $query)
                        .textFieldStyle(.plain)
                        .appFont(12)
                        .foregroundStyle(Theme.text)
                        .onSubmit { doSearch() }
                }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .appFont(10)
                            .foregroundStyle(Theme.textFaint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.stroke, lineWidth: 1))

            Button {
                doSearch()
            } label: {
                HStack(spacing: 5) {
                    if searching {
                        ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: "arrow.right").appFont(10, .bold)
                    }
                    Text("搜索").appFont(11.5, .semibold)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent))
                .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)
            .disabled(searching || query.trimmingCharacters(in: .whitespaces).isEmpty)

            // 含 Fork 开关：GitHub 搜索默认不返回 fork，勾上才能搜到自己 fork 的仓库
            Toggle(isOn: $settings.includeForks) {
                Text("含 Fork")
                    .appFont(10.5)
                    .foregroundStyle(Theme.textDim)
            }
            .toggleStyle(.checkbox)
            .fixedSize()
            .help("GitHub 仓库搜索默认排除 fork。勾选后请求带上 fork:true，适合找自己 fork 来的项目。")

            // API 配额提示
            if api.remaining >= 0 {
                Text("API \(api.remaining)/\(api.limit > 0 ? api.limit : 60)")
                    .appFont(9.5)
                    .foregroundStyle(api.remaining < 5 ? Theme.orange : Theme.textFaint)
                    .monospacedDigit()
                    .help("GitHub API 剩余调用次数（未登录每小时 60 次）")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Theme.panel)
    }

    // MARK: - 状态条

    private var statusStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: statusText.contains("失败") || statusText.contains("错误") || statusText.contains("上限") || statusText.contains("不存在")
                  ? "exclamationmark.circle.fill" : "info.circle")
                .appFont(9.5)
                .foregroundStyle(Theme.textFaint)
            Text(statusText)
                .appFont(10)
                .foregroundStyle(Theme.textDim)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(statusText)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .background(Theme.bg)
    }

    // MARK: - 右侧空态

    private var emptyDetail: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.and.arrow.backward")
                .appFont(40, .ultraLight)
                .foregroundStyle(Theme.textFaint.opacity(0.7))
            Text("选择一个仓库，查看它的版本与 DMG 文件")
                .appFont(12)
                .foregroundStyle(Theme.textDim)
            VStack(alignment: .leading, spacing: 5) {
                hintLine("owner/repo", "直接定位仓库，如 jordanbaird/Ice")
                hintLine("github.com/owner/repo", "粘贴完整链接也可以")
                hintLine("关键词", "按 Star 降序搜索，如 screenshot macos")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }

    private func hintLine(_ key: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .appFont(9.5, mono: true)
                .foregroundStyle(Theme.accent2.opacity(0.9))
                .frame(width: 150, alignment: .leading)
            Text(desc)
                .appFont(9.5)
                .foregroundStyle(Theme.textFaint)
        }
    }

    // MARK: - 用户公开项目

    /// 点用户名：拉该用户最近更新的公开项目（前 100 个），列表整体切过去
    /// 调用时机：列表行的用户名、详情标题的用户名、启动验收钩子
    private func openUser(_ login: String) {
        guard !login.isEmpty, login != "-", !searching else { return }
        if userMode == nil {                        // 只在首次进入时存现场，用户页里再点别的用户名不覆盖
            savedSearch = (repos, selectedID, statusText)
        }
        searching = true
        repos = []
        selectedID = nil
        statusText = "正在获取 @\(login) 的公开项目（最近更新 100 个）…"

        GitHubAPI.shared.userRepos(login: login) { result in
            searching = false
            switch result {
            case .success(let list):
                userMode = login
                repos = list
                selectedID = list.first?.id
                statusText = list.isEmpty
                    ? "@\(login) 没有公开项目"
                    : "@\(login) 的公开项目 \(list.count) 个（按最近更新排序）"
            case .failure(let e):
                statusText = "获取 @\(login) 的项目失败：\(e.localizedDescription)"
            }
        }
    }

    /// 从用户项目列表回到之前的搜索结果（有现场就恢复，没有就清空）
    private func backToSearch() {
        guard let snap = savedSearch else {
            userMode = nil
            repos = []
            selectedID = nil
            statusText = ""
            return
        }
        userMode = nil
        repos = snap.repos
        selectedID = snap.selected
        statusText = snap.status
        savedSearch = nil
    }

    // MARK: - 搜索逻辑

    private func doSearch() {
        guard !searching else { return }
        guard let parsed = GitHubAPI.parse(query) else { return }

        repos = []
        selectedID = nil
        userMode = nil          // 新搜索一律退出「用户项目」视图
        savedSearch = nil
        searching = true

        switch parsed {
        case .query(let kw):
            statusText = "正在搜索「\(kw)」，按 Star 降序…"
            GitHubAPI.shared.searchRepos(kw) { result in
                searching = false
                switch result {
                case .success(let payload):
                    repos = payload.repos
                    selectedID = payload.repos.first?.id
                    if payload.repos.isEmpty {
                        statusText = "没有找到与「\(kw)」匹配的仓库"
                    } else if payload.total > payload.repos.count {
                        statusText = "共 \(payload.total) 个结果，已按 Star 降序显示前 \(payload.repos.count) 个"
                    } else {
                        statusText = "共 \(payload.repos.count) 个结果，已按 Star 降序排列"
                    }
                    if AppSettings.shared.includeForks {
                        statusText += "（已包含 Fork）"
                    }
                case .failure(let e):
                    statusText = "搜索失败：\(e.localizedDescription)"
                }
            }

        case .repo(let owner, let name):
            statusText = "正在获取 \(owner)/\(name)…"
            GitHubAPI.shared.repo(owner: owner, name: name) { result in
                searching = false
                switch result {
                case .success(let r):
                    repos = [r]
                    selectedID = r.id
                    statusText = "已定位仓库 \(r.fullName)"
                case .failure(let e):
                    // 精确坐标取不到时，退回关键词搜索，避免直接报死
                    statusText = "精确匹配失败，改为关键词搜索：\(e.localizedDescription)"
                    GitHubAPI.shared.searchRepos("\(owner)/\(name)") { r2 in
                        switch r2 {
                        case .success(let p):
                            repos = p.repos
                            selectedID = p.repos.first?.id
                            if p.repos.isEmpty { statusText = "未找到仓库 \(owner)/\(name)" }
                            else { statusText = "共 \(p.repos.count) 个相近结果，按 Star 降序" }
                        case .failure(let e2):
                            statusText = "失败：\(e2.localizedDescription)"
                        }
                    }
                }
            }
        }
    }
}
