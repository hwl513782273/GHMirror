import SwiftUI
import AppKit

// 顶部品牌头：应用图标 + 名称 + 版本号，右侧「设置」「关于」入口。
// 调用时机：主窗口内容区顶部固定显示；也用于设置窗口复用同一版式。
struct BrandHeader: View {
    var showsActions: Bool = true
    var onSettings: (() -> Void)? = nil
    var onAbout: (() -> Void)? = nil

    /// 版本号从 Info.plist 读取，随迭代自动更新
    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            Text("GitHub 镜像下载器")
                .appFont(16, .bold)
                .foregroundStyle(Theme.text)

            Text("v\(version)")
                .appFont(10, .medium)
                .foregroundStyle(Theme.textDim)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule().fill(Color.white.opacity(0.06))
                )

            Spacer()

            if showsActions {
                if let s = onSettings {
                    iconButton("gearshape", "设置（下载目录 / Token / 镜像）", s)
                }
                if let a = onAbout {
                    iconButton("info.circle", "关于", a)
                }
            }
        }
        .frame(height: 34)
        .padding(.leading, 78)   // 让开左上角红绿灯按钮
        .padding(.trailing, 16)
        .padding(.top, 22)
        .padding(.bottom, 8)
        .background(Theme.panel)
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .appFont(13, .medium)
                .foregroundStyle(Theme.textDim)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
    }
}
