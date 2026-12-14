import SwiftUI

// 左侧仓库结果列表：按 Star 降序展示，单选高亮。
// 调用时机：搜索结果返回后渲染；点击某行即选中该仓库，右侧详情联动。
struct RepoListPane: View {
    let repos: [GHRepo]
    @Binding var selectedID: Int?
    let searching: Bool
    let statusText: String
    var onOpen: (GHRepo) -> Void
    /// 非空 = 正在看某用户的公开项目（列表头显示 @用户名 + 返回搜索结果）
    var userLogin: String? = nil
    /// 点用户名 → 拉该用户公开项目
    var onOpenUser: ((String) -> Void)? = nil
    /// 从用户项目列表返回之前的搜索结果
    var onBackToSearch: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            // 列表标题
            HStack(spacing: 6) {
                if let u = userLogin, let back = onBackToSearch {
                    Button(action: back) {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").appFont(9, .semibold)
                            Text("搜索结果").appFont(11)
                        }
                        .foregroundStyle(Theme.accent2)
                    }
                    .buttonStyle(.plain)
                    .help("回到刚才的搜索结果")
                    Text("·").appFont(11).foregroundStyle(Theme.textFaint)
                    Text("@\(u)").appFont(12, .semibold).foregroundStyle(Theme.text).lineLimit(1)
                } else {
                    Text("仓库结果")
                        .appFont(12, .semibold)
                        .foregroundStyle(Theme.text)
                }
                if !repos.isEmpty {
                    Text("\(repos.count)")
                        .appFont(10, .semibold)
                        .foregroundStyle(Theme.textDim)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                }
                Spacer()
                if searching {
                    ProgressView().controlSize(.small).scaleEffect(0.7)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.panel)

            Divider().opacity(0.3)

            if repos.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(repos) { repo in
                            RepoRow(repo: repo,
                                    selected: repo.id == selectedID,
                                    onOpen: { onOpen(repo) },
                                    onOpenUser: onOpenUser)
                                .contentShape(Rectangle())
                                .onTapGesture { selectedID = repo.id }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                }
            }
        }
        .background(Theme.bg)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: searching ? "hourglass" : "magnifyingglass")
                .appFont(26, .light)
                .foregroundStyle(Theme.textFaint)
            Text(statusText)
                .appFont(11)
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// 单个仓库行
struct RepoRow: View {
    let repo: GHRepo
    let selected: Bool
    var onOpen: () -> Void
    var onOpenUser: ((String) -> Void)? = nil
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            avatar

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Group {
                        if let openUser = onOpenUser {
                            // 用户名单独做成按钮（蓝青色、可悬停提示），点它看该用户全部公开项目
                            HStack(spacing: 1) {
                                Button { openUser(repo.ownerLogin) } label: {
                                    Text(repo.ownerLogin)
                                        .foregroundStyle(Theme.accent2)
                                }
                                .buttonStyle(.plain)
                                .help("查看 @\(repo.ownerLogin) 的公开项目")
                                Text("/" + repo.name).foregroundStyle(Theme.text)
                            }
                        } else {
                            Text(repo.fullName).foregroundStyle(Theme.text)
                        }
                    }
                    .appFont(12.5, .semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    if repo.fork {
                        // fork 标注：GitHub 默认不返回 fork，勾选「含 Fork」后出现的一律打标
                        Text("FORK")
                            .appFont(7.5, .bold)
                            .foregroundStyle(Theme.textDim)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Theme.textFaint.opacity(0.6), lineWidth: 1)
                            )
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .appFont(8)
                            .foregroundStyle(Theme.orange)
                        Text(Fmt.stars(repo.stars))
                            .appFont(10.5, .medium)
                            .foregroundStyle(Theme.textDim)
                    }
                }

                if let d = repo.summary, !d.isEmpty {
                    Text(d)
                        .appFont(10.5)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if let lang = repo.language, !lang.isEmpty {
                        HStack(spacing: 3) {
                            Circle().fill(Theme.accent2).frame(width: 5, height: 5)
                            Text(lang).appFont(9.5).foregroundStyle(Theme.textFaint)
                        }
                    }
                    Spacer()
                    Button(action: onOpen) {
                        Text("浏览器打开")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                    }
                    .buttonStyle(.plain)
                    .help("在默认浏览器打开该仓库主页")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Theme.cardHover : (hovering ? Theme.card.opacity(0.7) : Theme.card.opacity(0.35)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(selected ? Theme.accent.opacity(0.65) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering = $0 }
    }

    private var avatar: some View {
        AsyncImage(url: URL(string: repo.avatarURL ?? "")) { phase in
            if let img = phase.image {
                img.resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.cardHover)
                    Text(String(repo.ownerLogin.prefix(2)).uppercased())
                        .appFont(10, .bold)
                        .foregroundStyle(Theme.textDim)
                }
            }
        }
        .frame(width: 30, height: 30)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
