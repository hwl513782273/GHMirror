import SwiftUI
import AppKit

// 右侧详情面板：仓库信息 + 版本选择 + 附件文件单选 + 启动下载。
// 调用时机：左侧列表选中某个仓库后创建（父视图用 .id(repo.id) 保证切换时重置状态）。
struct DetailPane: View {
    let repo: GHRepo
    @ObservedObject var dl: DownloadManager
    /// 点用户名查看该用户公开项目（父视图注入；不注入则标题为纯文本）
    var onOpenUser: ((String) -> Void)? = nil

    @State private var releases: [GHRelease] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var releaseIdx = 0
    @State private var assetID: Int?

    // MARK: - 派生数据

    private var currentRelease: GHRelease? {
        guard releaseIdx >= 0, releaseIdx < releases.count else { return nil }
        return releases[releaseIdx]
    }

    /// 附件排序：按下载优先级（DMG 最先，校验文件最后）再按名称
    private var assets: [GHAsset] {
        (currentRelease?.assets ?? []).sorted { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private var selectedAsset: GHAsset? {
        assets.first { $0.id == assetID }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.3)

            if loading {
                centered {
                    ProgressView().controlSize(.small)
                    Text("正在读取发布版本…").appFont(11).foregroundStyle(Theme.textDim)
                }
            } else if let e = errorText {
                centered {
                    Image(systemName: "exclamationmark.triangle").appFont(24, .light).foregroundStyle(Theme.orange)
                    Text(e)
                        .appFont(11)
                        .foregroundStyle(Theme.textDim)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 30)
                    Button("重试") { load() }.controlSize(.small)
                }
            } else if releases.isEmpty {
                centered {
                    Image(systemName: "shippingbox").appFont(24, .light).foregroundStyle(Theme.textFaint)
                    Text("该仓库没有发布 Release，或只有源码包").appFont(11).foregroundStyle(Theme.textDim)
                }
            } else {
                content
            }

            footer
        }
        .background(Theme.bg)
        .onAppear { load() }
    }

    // 仓库标题区
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Group {
                    if let openUser = onOpenUser {
                        // 用户名可点：拉该用户全部公开项目（颜色只给用户名，保留「/仓库名」为正文色）
                        HStack(spacing: 1) {
                            Button { openUser(repo.ownerLogin) } label: {
                                Text(repo.ownerLogin).foregroundStyle(Theme.accent2)
                            }
                            .buttonStyle(.plain)
                            .help("查看 @\(repo.ownerLogin) 的公开项目")
                            Text("/" + repo.name).foregroundStyle(Theme.text)
                        }
                    } else {
                        Text(repo.fullName).foregroundStyle(Theme.text)
                    }
                }
                .appFont(15, .bold)
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer()
                HStack(spacing: 3) {
                    Image(systemName: "star.fill").appFont(9).foregroundStyle(Theme.orange)
                    Text(Fmt.stars(repo.stars)).appFont(11, .medium).foregroundStyle(Theme.textDim)
                }
                Button {
                    if let u = URL(string: repo.htmlURL) { NSWorkspace.shared.open(u) }
                } label: {
                    Label("打开仓库", systemImage: "arrow.up.forward.app")
                        .appFont(10)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.accent2)
                .help("在浏览器打开 GitHub 仓库主页")
            }

            if let d = repo.summary, !d.isEmpty {
                Text(d)
                    .appFont(11)
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.panel)
    }

    // 版本 + 文件列表
    private var content: some View {
        VStack(spacing: 0) {
            // 版本选择行
            HStack(spacing: 10) {
                Text("版本")
                    .appFont(11, .medium)
                    .foregroundStyle(Theme.textDim)
                Picker("", selection: $releaseIdx) {
                    ForEach(Array(releases.enumerated()), id: \.offset) { idx, r in
                        Text(r.displayName + (r.publishedDay.isEmpty ? "" : "   \(r.publishedDay)"))
                            .tag(idx)
                    }
                }
                .labelsHidden()
                .pickerStyle(MenuPickerStyle())
                .frame(maxWidth: 340)
                .onChange(of: releaseIdx) { _ in selectFirstAsset() }

                Spacer()

                Button {
                    load()
                } label: {
                    Image(systemName: "arrow.clockwise").appFont(11)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.textDim)
                .help("重新拉取发布版本")

                Text("共 \(releases.count) 个版本")
                    .appFont(10)
                    .foregroundStyle(Theme.textFaint)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            // 文件列表表头
            HStack(spacing: 6) {
                Text("附件文件（单选）")
                    .appFont(10, .semibold)
                    .foregroundStyle(Theme.textDim)
                Text("系统要求为推断（来自 Release 说明 / 文件名）")
                    .appFont(9)
                    .foregroundStyle(Theme.textFaint)
                Spacer()
                Text("\(assets.count) 个")
                    .appFont(10)
                    .foregroundStyle(Theme.textFaint)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 6)

            if assets.isEmpty {
                centered {
                    Text("该版本没有上传附件，只有源码包（不含 DMG）")
                        .appFont(11)
                        .foregroundStyle(Theme.textDim)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(assets) { a in
                            AssetRow(asset: a,
                                     meta: AssetMeta.inspect(asset: a, release: currentRelease),
                                     selected: a.id == assetID,
                                     downloading: dl.phase == .downloading && dl.fileName == a.name,
                                     progress: (dl.phase == .downloading && dl.fileName == a.name) ? dl.progress : 0)
                                .contentShape(Rectangle())
                                .onTapGesture { assetID = a.id }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }
            }
        }
    }

    // 底部操作条
    private var footer: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.3)
            HStack(spacing: 10) {
                if let a = selectedAsset {
                    Image(systemName: a.isDMG ? "externaldrive.fill.badge.checkmark" : "doc.fill")
                        .appFont(11)
                        .foregroundStyle(a.isDMG ? Theme.accent : Theme.textFaint)
                    Text("已选：\(a.name)  ·  \(Fmt.bytes(Int64(a.size)))")
                        .appFont(10.5)
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text("请在列表中选择一个文件")
                        .appFont(10.5)
                        .foregroundStyle(Theme.textFaint)
                }
                Spacer()

                Button {
                    if let a = selectedAsset {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(a.downloadURL, forType: .string)
                    }
                } label: {
                    Text("复制直链").appFont(10.5)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.textDim)
                .disabled(selectedAsset == nil)
                .help("复制 GitHub 原始下载地址（不带镜像前缀）")

                Button {
                    if let a = selectedAsset { dl.start(asset: a) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle.fill").appFont(11)
                        Text("下载所选文件").appFont(11.5, .semibold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(canDownload ? Theme.accent : Theme.cardHover)
                    )
                    .foregroundStyle(canDownload ? Color.white : Theme.textFaint)
                }
                .buttonStyle(.plain)
                .disabled(!canDownload)
                .help("通过加速镜像下载所选文件")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Theme.panel)
        }
    }

    private var canDownload: Bool {
        selectedAsset != nil && dl.phase != .downloading
    }

    private func centered<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 数据

    private func load() {
        loading = true
        errorText = nil
        GitHubAPI.shared.releases(owner: repo.ownerLogin, name: repo.name) { result in
            loading = false
            switch result {
            case .success(let list):
                releases = list
                releaseIdx = 0
                selectFirstAsset()
                // 自动化验收通道：AUTODOWNLOAD=1 时自动下载首个 DMG
                if TestHooks.autoDownload(),
                   let a = (list.first?.assets ?? []).first(where: { $0.isDMG }) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dl.start(asset: a) }
                }
            case .failure(let e):
                errorText = e.localizedDescription
            }
        }
    }

    /// 默认选中排序后的第一个（DMG 优先，校验文件排最后）
    private func selectFirstAsset() {
        guard !assets.isEmpty else { assetID = nil; return }
        assetID = assets.first?.id
    }
}

// 单个附件行（单选圆圈）
struct AssetRow: View {
    let asset: GHAsset
    let meta: AssetMeta
    let selected: Bool
    let downloading: Bool
    let progress: Double
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            // 单选圆圈
            ZStack {
                Circle()
                    .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.22), lineWidth: 1.4)
                    .frame(width: 12, height: 12)
                if selected {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                }
            }

            // 类型标签
            Text(asset.kindLabel)
                .appFont(8.5, .bold)
                .foregroundStyle(asset.isDMG ? Color.white : Theme.textDim)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(asset.isDMG ? Theme.accent.opacity(0.85) : Color.white.opacity(0.08))
                )
                .frame(width: 42)

            Text(asset.name)
                .appFont(11)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)   // 空间不够时优先保住文件名，徽标固定宽度不被压缩

            // 平台/版本徽标 + 架构徽标（推断结果，悬停可看来源）
            if let v = meta.versionChip {
                chip(v, primary: meta.hasVersion)
            }
            if let a = meta.archChip {
                chip(a, primary: false)
            }

            Spacer(minLength: 6)

            if downloading {
                Text("\(Int(progress * 100))%")
                    .appFont(10, .semibold)
                    .foregroundStyle(Theme.accent2)
                    .monospacedDigit()
            } else {
                Text(Fmt.bytes(Int64(asset.size)))
                    .appFont(9.5)
                    .foregroundStyle(Theme.textFaint)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.14)
                      : (hovering ? Theme.card.opacity(0.9) : Color.white.opacity(0.025)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(selected ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .help(meta.tooltip)
    }

    /// 小徽标：primary=true 表示这是真实推断出的版本号（用强调色），否则用弱色
    private func chip(_ text: String, primary: Bool) -> some View {
        Text(text)
            .appFont(8, .semibold)
            .foregroundStyle(primary ? Theme.accent2 : Theme.textDim)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(primary ? Theme.accent2.opacity(0.15) : Color.white.opacity(0.06))
            )
            .fixedSize()
    }
}
