import SwiftUI
import AppKit

// 设置面板（sheet）：下载目录、镜像加速开关、GitHub Token、下载后行为。
// 调用时机：点顶部齿轮按钮时以 sheet 形式弹出，修改即时写入 UserDefaults。
struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.presentationMode) private var presentation
    @State private var cacheStats = CacheManager.Stats()
    @State private var clearMessage: String?
    @State private var newMirrorName = ""
    @State private var newMirrorPrefix = ""
    @State private var mirrorError: String?

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var body: some View {
        VStack(spacing: 0) {
            // 头部
            HStack(spacing: 8) {
                Image(systemName: "gearshape.fill")
                    .appFont(12)
                    .foregroundStyle(Theme.accent)
                Text("设置")
                    .appFont(14, .bold)
                    .foregroundStyle(Theme.text)
                Text("v\(version)")
                    .appFont(10)
                    .foregroundStyle(Theme.textFaint)
                Spacer()
                Button {
                    presentation.wrappedValue.dismiss()
                } label: {
                    Text("完成")
                        .appFont(11, .semibold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.panel)

            Divider().opacity(0.3)

            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    // ── 界面字体大小
                    group("界面字体大小") {
                        HStack(spacing: 8) {
                            Picker("", selection: fontBinding) {
                                ForEach(AppSettings.fontTiers, id: \.scale) { tier in
                                    Text(tier.name).tag(tier.scale)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            Text("×\(String(format: "%.2f", settings.fontScale))")
                                .appFont(9.5, mono: true)
                                .foregroundStyle(Theme.textFaint)
                        }

                        // 实时预览（跟随当前档位缩放）
                        VStack(alignment: .leading, spacing: 5) {
                            Text("owner/repo · 示例仓库")
                                .appFont(12.5, .semibold)
                                .foregroundStyle(Theme.text)
                            Text("共 7161 个结果，已按 Star 降序显示前 50 个")
                                .appFont(10)
                                .foregroundStyle(Theme.textDim)
                            HStack(spacing: 8) {
                                Text("12.4 MB/s")
                                    .appFont(12, .bold)
                                    .foregroundStyle(Theme.accent2)
                                Text("34.5 MB / 107.2 MB · 剩余 00:08")
                                    .appFont(9.5)
                                    .foregroundStyle(Theme.textFaint)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.22)))

                        Text("全部界面文字（含搜索栏、列表、进度条、本面板）等比例缩放，选完即生效并记住；「标准」为设计原尺寸。")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // ── 下载目录
                    group("下载目录") {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .appFont(10)
                                .foregroundStyle(Theme.textDim)
                            Text(settings.downloadDir)
                                .appFont(10.5)
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            Spacer()
                            smallButton("更改…") { chooseDir() }
                            smallButton("打开") {
                                settings.ensureDir()
                                NSWorkspace.shared.open(settings.downloadURL)
                            }
                        }
                        Text("下载时若目录不存在会自动创建；同名文件自动追加 (1)、(2)…")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                    }

                    // ── 下载通道（顺序即优先级，可开关 / 排序 / 增删）
                    group("下载通道（顺序即优先级）") {
                        VStack(spacing: 5) {
                            ForEach(Array(settings.mirrors.enumerated()), id: \.element.id) { idx, ch in
                                channelRow(ch, index: idx, total: settings.mirrors.count)
                            }
                        }

                        // 新增自定义镜像
                        HStack(spacing: 6) {
                            TextField("名称（可留空）", text: $newMirrorName)
                                .textFieldStyle(.plain)
                                .appFont(10.5)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .frame(width: 118)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.stroke, lineWidth: 1))

                            TextField("前缀，如 https://ghproxy.net/", text: $newMirrorPrefix)
                                .textFieldStyle(.plain)
                                .appFont(10.5, mono: true)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.stroke, lineWidth: 1))
                                .onSubmit { addMirror() }

                            smallButton("添加") { addMirror() }
                        }

                        if let e = mirrorError {
                            Text(e).appFont(9.5).foregroundStyle(Theme.red)
                        }

                        Text("按从上到下的顺序尝试：某个通道报错、卡住超过 12 秒或文件不完整就自动换下一个。内置通道只能停用、不能删除；自定义镜像可删除。至少保留一个启用的通道。")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // ── GitHub Token
                    group("GitHub Token（可选）") {
                        HStack(spacing: 8) {
                            SecureField("ghp_… 或 github_pat_…", text: $settings.token)
                                .textFieldStyle(.plain)
                                .appFont(11, mono: true)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.stroke, lineWidth: 1))
                            smallButton("清空") { settings.token = "" }
                        }
                        Text("不填也能用，但未登录时 GitHub API 限制为 60 次/小时、搜索 10 次/分钟；填了可提升到 5000 次/小时。Token 只保存在本机 Preferences，仅用于 api.github.com 请求，不会上传到任何镜像。")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // ── 其他
                    group("其他") {
                        Toggle(isOn: $settings.revealAfterDownload) {
                            Text("下载完成后在访达中显示文件")
                                .appFont(11)
                                .foregroundStyle(Theme.text)
                        }
                        .toggleStyle(SwitchToggleStyle(tint: Theme.accent))
                    }

                    // ── 缓存
                    group("缓存") {
                        HStack(spacing: 8) {
                            Text("当前占用")
                                .appFont(10.5)
                                .foregroundStyle(Theme.textDim)
                            Text(Fmt.bytes(cacheStats.total))
                                .appFont(11, .semibold, mono: true)
                                .foregroundStyle(Theme.text)
                            Spacer()
                            smallButton("刷新") { cacheStats = CacheManager.stats() }
                            smallButton("清除缓存") { doClear() }
                        }

                        Text("HTTP／头像缓存 \(Fmt.bytes(cacheStats.http)) · 应用缓存 \(Fmt.bytes(cacheStats.cachesDir)) · 未完成下载残留 \(Fmt.bytes(cacheStats.parts))\(cacheStats.partCount > 0 ? "（\(cacheStats.partCount) 个）" : "")")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("只清理本 App 的浏览器缓存与未完成的分片文件，**不会**删除你已下载完成的文件。")
                            .appFont(9.5)
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)

                        if let m = clearMessage {
                            Text(m)
                                .appFont(9.5, .semibold)
                                .foregroundStyle(Theme.green)
                        }
                    }
                }
                .padding(20)
            }
        }
        .environment(\.appFontScale, CGFloat(settings.fontScale))
        .onAppear { cacheStats = CacheManager.stats() }
        .frame(width: 560, height: 700)
        .background(Theme.bg)
    }

    /// 档位选择器用的绑定（写回 UserDefaults 并触发全局重绘）
    private var fontBinding: Binding<Double> {
        Binding(get: { settings.fontScale }, set: { settings.fontScale = $0 })
    }

    // MARK: - 组件

    private func group<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .appFont(10, .semibold)
                .foregroundStyle(Theme.textDim)
                .textCase(.uppercase)
            VStack(alignment: .leading, spacing: 9) {
                content()
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.card.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        }
    }

    /// 单条下载通道：上下排序、序号、名称、内置/自定义标记、开关、删除（仅自定义）
    private func channelRow(_ ch: MirrorChannel, index: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                // 排序：上移 / 下移
                Button {
                    settings.moveChannel(id: ch.id, by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .appFont(8, .bold)
                        .frame(width: 16, height: 15)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(index == 0 ? 0.03 : 0.09)))
                        .foregroundStyle(index == 0 ? Theme.textFaint.opacity(0.4) : Theme.textDim)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .help("上移（提高优先级）")

                Button {
                    settings.moveChannel(id: ch.id, by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .appFont(8, .bold)
                        .frame(width: 16, height: 15)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(index == total - 1 ? 0.03 : 0.09)))
                        .foregroundStyle(index == total - 1 ? Theme.textFaint.opacity(0.4) : Theme.textDim)
                }
                .buttonStyle(.plain)
                .disabled(index == total - 1)
                .help("下移（降低优先级）")

                Text("\(index + 1)")
                    .appFont(8.5, .bold, mono: true)
                    .foregroundStyle(Theme.textFaint)
                    .frame(width: 12)

                Text(ch.name)
                    .appFont(10.5, ch.builtin ? .regular : .semibold, mono: ch.builtin)
                    .foregroundStyle(ch.enabled ? Theme.text : Theme.textFaint)
                    .lineLimit(1)

                Text(ch.builtin ? "内置" : "自定义")
                    .appFont(7.5, .bold)
                    .foregroundStyle(ch.builtin ? Theme.textFaint : Theme.accent2)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(ch.builtin ? Color.white.opacity(0.05) : Theme.accent2.opacity(0.15))
                    )

                Spacer()

                if !ch.builtin {
                    Button {
                        settings.removeChannel(id: ch.id)
                    } label: {
                        Image(systemName: "trash")
                            .appFont(9)
                            .foregroundStyle(Theme.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help("删除这个自定义镜像")
                }

                Toggle("", isOn: Binding(
                    get: { ch.enabled },
                    set: { v in
                        if let i = settings.mirrors.firstIndex(where: { $0.id == ch.id }) {
                            settings.mirrors[i].enabled = v
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle(tint: Theme.accent))
                .controlSize(.mini)
                .help(ch.isDirect ? "停用后下载将不再回落到直连" : "停用后不再尝试这个镜像")
            }

            // 自定义通道显示前缀原文，便于核对
            if !ch.builtin {
                Text(ch.displayPrefix)
                    .appFont(9, mono: true)
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, 55)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.white.opacity(ch.enabled ? 0.03 : 0.015))
        )
    }

    /// 添加自定义镜像
    private func addMirror() {
        mirrorError = nil
        if let err = settings.addChannel(name: newMirrorName, prefix: newMirrorPrefix) {
            mirrorError = err
            return
        }
        newMirrorName = ""
        newMirrorPrefix = ""
    }

    private func smallButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .appFont(10)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.08)))
                .foregroundStyle(Theme.text.opacity(0.9))
        }
        .buttonStyle(.plain)
    }

    /// 清除缓存：先重置界面会话数据（列表/详情属于内存缓存），再删磁盘缓存与残留分片
    private func doClear() {
        NotificationCenter.default.post(name: .ghClearSession, object: nil)
        let freed = CacheManager.clear()
        cacheStats = CacheManager.stats()
        clearMessage = freed > 0 ? "已清除 \(Fmt.bytes(freed))" : "缓存已经是空的"
    }

    private func chooseDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择此目录"
        if panel.runModal() == .OK, let u = panel.url {
            settings.downloadDir = u.path
        }
    }
}
