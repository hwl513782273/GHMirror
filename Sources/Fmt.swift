import Foundation

// 数字/单位格式化工具。
// 调用时机：进度条、仓库列表、文件大小等处需要展示人类可读数值时调用。
enum Fmt {
    /// 字节数转 1.2 MB / 812 KB
    static func bytes(_ v: Int64) -> String {
        let kb = 1024.0
        let d = Double(max(0, v))
        if d < kb { return String(format: "%.0f B", d) }
        if d < kb * kb { return String(format: "%.1f KB", d / kb) }
        if d < kb * kb * kb { return String(format: "%.1f MB", d / (kb * kb)) }
        return String(format: "%.2f GB", d / (kb * kb * kb))
    }

    /// 下载速度（字节/秒）
    static func speed(_ bps: Double) -> String {
        bytes(Int64(max(0, bps))) + "/s"
    }

    /// Star 数：1234 -> 1.2k
    static func stars(_ n: Int) -> String {
        if n >= 10000 { return String(format: "%.1fk", Double(n) / 1000.0) }
        if n >= 1000 { return String(format: "%.2fk", Double(n) / 1000.0) }
        return "\(n)"
    }

    /// 剩余时间估算：mm:ss 或 h:mm:ss
    static func eta(remain: Int64, speed bps: Double) -> String {
        guard bps > 512 else { return "--:--" }
        let s = Int(Double(max(0, remain)) / bps)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
