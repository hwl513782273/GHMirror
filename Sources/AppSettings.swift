import Foundation
import Combine

// 全局设置单例：下载目录、GitHub Token、是否启用加速镜像。
// 调用时机：App 启动即初始化；设置面板修改后立即写回 UserDefaults；下载时读取目录与镜像开关。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// 下载目录（绝对路径）
    @Published var downloadDir: String {
        didSet { UserDefaults.standard.set(downloadDir, forKey: Keys.dir) }
    }

    /// GitHub 个人访问令牌（可选，填了可提升 API 速率上限）
    @Published var token: String {
        didSet { UserDefaults.standard.set(token, forKey: Keys.token) }
    }

    /// 下载通道列表（顺序即优先级：排前面的先试）
    @Published var mirrors: [MirrorChannel] {
        didSet { persistMirrors() }
    }

    /// 下载完成后自动在访达中显示文件
    @Published var revealAfterDownload: Bool {
        didSet { UserDefaults.standard.set(revealAfterDownload, forKey: Keys.reveal) }
    }

    /// 界面字体缩放系数（1.0 = 标准档）；通过 Environment 下发给所有视图
    @Published var fontScale: Double {
        didSet { UserDefaults.standard.set(fontScale, forKey: Keys.font) }
    }

    /// 五档预设（名称, 系数）
    static let fontTiers: [(name: String, scale: Double)] = [
        ("小", 0.90), ("标准", 1.00), ("大", 1.10), ("更大", 1.20), ("特大", 1.30)
    ]

    /// 搜索时是否包含 fork 仓库（GitHub 默认不返回 fork，勾上才能在关键词搜索里看到自己 fork 的项目）
    @Published var includeForks: Bool {
        didSet { UserDefaults.standard.set(includeForks, forKey: Keys.forks) }
    }

    private enum Keys {
        static let dir = "downloadDir"
        static let token = "ghToken"
        static let channels = "mirrorChannels"
        static let legacyMirrors = "useMirrors"
        static let reveal = "revealAfterDownload"
        static let forks = "includeForks"
        static let font = "fontScale"
    }

    private init() {
        let d = UserDefaults.standard
        let fallbackDir = (FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory()) + "/GitHub下载"
        downloadDir = d.string(forKey: Keys.dir) ?? fallbackDir
        token = d.string(forKey: Keys.token) ?? ""
        if let data = d.data(forKey: Keys.channels),
           let list = try? JSONDecoder().decode([MirrorChannel].self, from: data),
           !list.isEmpty {
            mirrors = list
        } else {
            let defaults = AppSettings.defaultChannels
            // 迁移：旧版关掉过「加速镜像」的用户，等价于只保留 GitHub 直连
            if d.object(forKey: Keys.legacyMirrors) != nil, d.bool(forKey: Keys.legacyMirrors) == false {
                mirrors = defaults.map { ch in
                    var c = ch
                    if !ch.isDirect { c.enabled = false }
                    return c
                }
            } else {
                mirrors = defaults
            }
        }
        if d.object(forKey: Keys.reveal) == nil { d.set(false, forKey: Keys.reveal) }
        revealAfterDownload = d.bool(forKey: Keys.reveal)
        if d.object(forKey: Keys.forks) == nil { d.set(false, forKey: Keys.forks) }
        includeForks = d.bool(forKey: Keys.forks)
        let fs = d.object(forKey: Keys.font) as? Double ?? 1.0
        fontScale = fs
    }

    /// 内置通道（三项加速镜像 + GitHub 直连）
    static let defaultChannels: [MirrorChannel] = [
        MirrorChannel(name: "ghfast.top", prefix: "https://ghfast.top/", builtin: true),
        MirrorChannel(name: "gh-proxy.com", prefix: "https://gh-proxy.com/", builtin: true),
        MirrorChannel(name: "ghproxy.net", prefix: "https://ghproxy.net/", builtin: true),
        MirrorChannel(name: "GitHub 直连", prefix: "", builtin: true)
    ]

    /// 实际参与下载的通道（已启用，且保持列表顺序）
    var activeChannels: [MirrorChannel] {
        mirrors.filter { $0.enabled }
    }

    private func persistMirrors() {
        if let data = try? JSONEncoder().encode(mirrors) {
            UserDefaults.standard.set(data, forKey: Keys.channels)
        }
    }

    /// 上移 / 下移（offset = -1 上移，+1 下移）
    func moveChannel(id: UUID, by offset: Int) {
        guard let i = mirrors.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard j >= 0, j < mirrors.count else { return }
        mirrors.swapAt(i, j)
    }

    /// 删除自定义通道（内置不允许删）
    func removeChannel(id: UUID) {
        guard let i = mirrors.firstIndex(where: { $0.id == id }) else { return }
        guard !mirrors[i].builtin else { return }
        mirrors.remove(at: i)
    }

    /// 新增自定义镜像；返回 nil 表示成功，否则返回错误提示
    func addChannel(name: String, prefix rawPrefix: String) -> String? {
        var p = rawPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return "前缀不能为空" }
        let lower = p.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else {
            return "前缀必须以 http:// 或 https:// 开头"
        }
        if !p.hasSuffix("/") { p += "/" }
        if mirrors.contains(where: { $0.prefix.lowercased() == p.lowercased() }) {
            return "这个镜像已经在列表里了"
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? (URL(string: p)?.host ?? p) : trimmedName
        mirrors.append(MirrorChannel(name: finalName, prefix: p, enabled: true, builtin: false))
        return nil
    }

    /// 下载目录 URL
    var downloadURL: URL { URL(fileURLWithPath: downloadDir) }

    /// 确保下载目录存在（下载前调用）
    func ensureDir() {
        try? FileManager.default.createDirectory(at: downloadURL, withIntermediateDirectories: true)
    }

    /// 是否填了 token
    var hasToken: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
