import SwiftUI
import AppKit

// App 生命周期代理：启动置前、关闭窗口即退出、统一「关于」入口。
// 调用时机：由 @NSApplicationDelegateAdaptor 在 App 启动时自动实例化。
final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // 自动化验收通道：OPEN_ABOUT=1 启动即弹「关于」
        if TestHooks.openAboutAtLaunch() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                AppDelegate.showAbout()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 统一的「关于」窗口：品牌头按钮、App 菜单、OPEN_ABOUT 都走这里（版权只维护一处）
    static func showAbout() {
        let credits = NSMutableAttributedString(
            string: "GitHub 镜像下载器\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]
        )
        credits.append(NSAttributedString(
            string: "原生 SwiftUI 实现 · 支持 ghfast.top / gh-proxy.com / ghproxy.net 加速\n按 owner/repo 或关键词搜索仓库，选择单个文件下载，实时显示速度与进度。",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        ))
        // 版权行由 Info.plist 的 NSHumanReadableCopyright 自动展示，这里不重复写

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "GitHub 镜像下载器",
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct GHMirrorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("GitHub 镜像下载器") {
            ContentView()
                .frame(minWidth: 1000, idealWidth: 1120, minHeight: 660, idealHeight: 740)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            // 去掉「新建窗口」菜单项，避免多开
            CommandGroup(replacing: .newItem) { }
            // 「关于」统一路由到自定义面板
            CommandGroup(replacing: .appInfo) {
                Button("关于 GitHub 镜像下载器") {
                    AppDelegate.showAbout()
                }
            }
        }
    }
}
