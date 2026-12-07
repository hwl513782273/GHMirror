import Foundation

// 缓存统计与清理：HTTP/头像缓存（URLCache）、应用 Caches 目录、未完成的下载残留分片（.ghpart）。
// 调用时机：设置面板打开/点「清除缓存」时调用；只触碰本 App 自己产生的数据，不涉及用户下载完成的文件。
extension Notification.Name {
    /// 清除缓存后通知主界面重置列表与会话状态
    static let ghClearSession = Notification.Name("ghClearSession")
}

enum CacheManager {

    struct Stats {
        var http: Int64 = 0        // URLCache 内存 + 磁盘
        var cachesDir: Int64 = 0   // ~/Library/Caches/com.banqiu.ghmirror
        var parts: Int64 = 0       // 下载目录里遗留的 .xxx.ghpart
        var partCount: Int = 0

        var total: Int64 { http + cachesDir + parts }
    }

    /// 本 App 的 Caches 目录
    static func cachesDirURL() -> URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.banqiu.ghmirror")
    }

    /// 递归统计目录占用（不跟随软链）
    private static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles], errorHandler: nil) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in en {
            let v = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if v?.isRegularFile == true, let s = v?.fileSize { total += Int64(s) }
        }
        return total
    }

    /// 扫描下载目录里的未完成分片
    private static func scanParts() -> (bytes: Int64, count: Int) {
        let dir = AppSettings.shared.downloadURL
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir,
                                                                       includingPropertiesForKeys: [.fileSizeKey],
                                                                       options: []) else { return (0, 0) }
        var bytes: Int64 = 0
        var count = 0
        for u in items where u.lastPathComponent.hasPrefix(".") && u.pathExtension == "ghpart" {
            let s = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            bytes += Int64(s)
            count += 1
        }
        return (bytes, count)
    }

    /// 当前占用
    static func stats() -> Stats {
        var s = Stats()
        s.http = Int64(URLCache.shared.currentDiskUsage) + Int64(URLCache.shared.currentMemoryUsage)
        if let d = cachesDirURL() { s.cachesDir = size(of: d) }
        let p = scanParts()
        s.parts = p.bytes
        s.partCount = p.count
        return s
    }

    /// 清理：返回释放的字节数
    @discardableResult
    static func clear() -> Int64 {
        let before = stats().total

        // 1) HTTP / 头像缓存
        URLCache.shared.removeAllCachedResponses()

        // 2) 应用 Caches 目录内的内容（仅本 App 自己的目录）
        if let d = cachesDirURL(), let items = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) {
            for u in items { try? FileManager.default.removeItem(at: u) }
        }

        // 3) 未完成下载的临时分片（本 App 自己写的隐藏文件，非用户下载成果）
        let dir = AppSettings.shared.downloadURL
        if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for u in items where u.lastPathComponent.hasPrefix(".") && u.pathExtension == "ghpart" {
                try? FileManager.default.removeItem(at: u)
            }
        }

        let after = stats().total
        return max(0, before - after)
    }
}
