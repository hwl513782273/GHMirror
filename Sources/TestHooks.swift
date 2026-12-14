import Foundation

// 自动化验收通道：从 UserDefaults（读一次即清）或环境变量取测试指令。
// 调用时机：ContentView 启动、DetailPane 加载完成时各读一次；正常使用时不设置任何键即完全不生效。
enum TestHooks {
    /// 自动搜索的输入（owner/repo 或关键词）
    static func autoSearch() -> String? {
        if let v = ProcessInfo.processInfo.environment["AUTOSEARCH"], !v.isEmpty { return v }
        let d = UserDefaults.standard
        guard let v = d.string(forKey: "testAutoSearch"), !v.isEmpty else { return nil }
        d.removeObject(forKey: "testAutoSearch")
        return v
    }

    /// 是否自动开始下载首个 DMG
    static func autoDownload() -> Bool {
        if ProcessInfo.processInfo.environment["AUTODOWNLOAD"] == "1" { return true }
        let d = UserDefaults.standard
        guard d.bool(forKey: "testAutoDownload") else { return false }
        d.removeObject(forKey: "testAutoDownload")
        return true
    }

    /// 通道管理验收：testMirrorOps=setup 做增/排序/停用，=cleanup 做删除与内置保护
    static func mirrorOpsAtLaunch() -> String? {
        let d = UserDefaults.standard
        guard let mode = d.string(forKey: "testMirrorOps"), !mode.isEmpty else { return nil }
        d.removeObject(forKey: "testMirrorOps")
        return mode
    }

    /// 启动即执行一次「清除缓存」并把前后数值写到状态条（仅验收用）
    static func clearCacheAtLaunch() -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "testClearCache") else { return false }
        d.removeObject(forKey: "testClearCache")
        return true
    }

    /// 启动即打开设置面板（仅验收用）
    static func openSettingsAtLaunch() -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "testOpenSettings") else { return false }
        d.removeObject(forKey: "testOpenSettings")
        return true
    }

    /// 启动即打开某个用户的公开项目列表（仅验收用）：环境变量 OPEN_USER 或 defaults testOpenUser
    static func openUserAtLaunch() -> String? {
        if let v = ProcessInfo.processInfo.environment["OPEN_USER"], !v.isEmpty { return v }
        let d = UserDefaults.standard
        guard let v = d.string(forKey: "testOpenUser"), !v.isEmpty else { return nil }
        d.removeObject(forKey: "testOpenUser")
        return v
    }

    /// 启动即弹「关于」（仅验收用）
    static func openAboutAtLaunch() -> Bool {
        if ProcessInfo.processInfo.environment["OPEN_ABOUT"] == "1" { return true }
        let d = UserDefaults.standard
        guard d.bool(forKey: "testOpenAbout") else { return false }
        d.removeObject(forKey: "testOpenAbout")
        return true
    }
}
