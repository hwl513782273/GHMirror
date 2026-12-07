import SwiftUI
import AppKit

// 底部下载条：下载目录展示/选择/打开 + 进度条（速度写在进度条上方）。
// 调用时机：主窗口底部常驻；订阅 DownloadManager 实时刷新。
struct DownloadBar: View {
    @ObservedObject var dl: DownloadManager
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            // ── 目录行
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .appFont(11)
                    .foregroundStyle(Theme.textDim)
                Text("下载目录")
                    .appFont(11)
                    .foregroundStyle(Theme.textDim)
                Text(settings.downloadDir)
                    .appFont(10.5)
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(settings.downloadDir)
                Spacer()

                capsuleButton("选择目录", "folder.badge.gearshape") { chooseDir() }
                capsuleButton("打开目录", "arrow.up.forward.app") { openDir() }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, dl.phase == .idle ? 10 : 8)

            // ── 进度区（有任务时出现）
            if dl.phase != .idle {
                progressArea
            }
        }
        .background(Theme.panel)
    }

    // MARK: - 进度区

    private var progressArea: some View {
        VStack(spacing: 7) {
            // 第一行：文件名 + 速度（速度在进度条上方）
            HStack(spacing: 8) {
                Image(systemName: phaseIcon)
                    .appFont(11)
                    .foregroundStyle(phaseTint)
                Text(dl.fileName)
                    .appFont(11, .semibold)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(speedText)
                    .appFont(12, .bold)
                    .foregroundStyle(phaseTint)
                    .monospacedDigit()
            }

            // 进度条
            ProgressBar(value: barValue, tint: phaseTint)

            // 第三行：字节进度 / 剩余时间 / 通道 / 操作
            HStack(spacing: 12) {
                Text(byteText)
                    .appFont(10)
                    .foregroundStyle(Theme.textDim)
                    .monospacedDigit()

                if dl.phase == .downloading {
                    Text("剩余 \(Fmt.eta(remain: dl.total - dl.received, speed: dl.speed))")
                        .appFont(10)
                        .foregroundStyle(Theme.textDim)
                        .monospacedDigit()
                }

                if !dl.mirrorName.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "bolt.horizontal.fill").appFont(8)
                        Text(dl.mirrorName).appFont(9.5)
                    }
                    .foregroundStyle(Theme.textFaint)
                    .help(dl.triedLog.isEmpty ? "当前下载通道" : "已尝试：\n" + dl.triedLog.joined(separator: "\n"))
                }

                Spacer()

                switch dl.phase {
                case .downloading:
                    capsuleButton("取消", "xmark.circle") { dl.cancel() }
                case .finished:
                    capsuleButton("在访达中显示", "magnifyingglass") { dl.revealSavedFile() }
                    capsuleButton("打开文件", "arrow.up.forward.app") {
                        if let u = dl.savedURL { NSWorkspace.shared.open(u) }
                    }
                    capsuleButton("关闭", "xmark") { dl.reset() }
                case .failed:
                    capsuleButton("重试", "arrow.clockwise") { dl.retry() }
                    capsuleButton("关闭", "xmark") { dl.reset() }
                case .idle:
                    EmptyView()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 11)
        .transition(.opacity)
    }

    // MARK: - 文案

    private var phaseIcon: String {
        switch dl.phase {
        case .downloading: return "arrow.down.circle.fill"
        case .finished: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .idle: return "circle"
        }
    }

    private var phaseTint: Color {
        switch dl.phase {
        case .downloading: return Theme.accent2
        case .finished: return Theme.green
        case .failed: return Theme.red
        case .idle: return Theme.textDim
        }
    }

    private var barValue: Double {
        switch dl.phase {
        case .finished: return 1
        case .failed: return dl.progress
        default: return dl.progress
        }
    }

    private var speedText: String {
        switch dl.phase {
        case .downloading:
            return dl.speed > 1024 ? Fmt.speed(dl.speed) : "连接中…"
        case .finished:
            return "已完成"
        case .failed(let msg):
            return msg
        case .idle:
            return ""
        }
    }

    private var byteText: String {
        switch dl.phase {
        case .downloading:
            return "\(Fmt.bytes(dl.received)) / \(dl.total > 0 ? Fmt.bytes(dl.total) : "未知大小")"
        case .finished:
            return dl.savedURL?.lastPathComponent ?? Fmt.bytes(dl.received)
        case .failed:
            return dl.received > 0 ? "已下载 \(Fmt.bytes(dl.received))，已中断" : "未写入任何数据"
        case .idle:
            return ""
        }
    }

    // MARK: - 操作

    private func chooseDir() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择此目录"
        panel.message = "选择 GitHub 文件保存位置"
        if panel.runModal() == .OK, let u = panel.url {
            settings.downloadDir = u.path
        }
    }

    private func openDir() {
        settings.ensureDir()
        NSWorkspace.shared.open(settings.downloadURL)
    }

    private func capsuleButton(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).appFont(9)
                Text(title).appFont(10.5)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
            .foregroundStyle(Theme.text.opacity(0.9))
        }
        .buttonStyle(.plain)
    }
}

// 自定义进度条（细胶囊，带流光渐变）
struct ProgressBar: View {
    var value: Double
    var tint: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule()
                    .fill(
                        LinearGradient(colors: [tint.opacity(0.85), Theme.accent],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: max(value > 0 ? 6 : 0, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 8)
    }
}
