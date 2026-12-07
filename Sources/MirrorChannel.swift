import Foundation

// 下载通道模型：一条通道 = 一个前缀（拼在 GitHub 原始下载地址前面）。
// prefix 为空字符串表示「GitHub 直连」（不加任何前缀）。
// 列表顺序即优先级：排在前面的先试，失败/卡住才轮到下一个。
struct MirrorChannel: Identifiable, Codable, Equatable {
    var id: UUID
    /// 显示名称（如 ghfast.top、我的镜像）
    var name: String
    /// 前缀，必须以 / 结尾；空字符串代表直连
    var prefix: String
    /// 是否启用
    var enabled: Bool
    /// 是否为内置通道（内置不可删除，只能停用）
    var builtin: Bool

    init(name: String,
         prefix: String,
         enabled: Bool = true,
         builtin: Bool = false,
         id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.prefix = prefix
        self.enabled = enabled
        self.builtin = builtin
    }

    /// 是否直连
    var isDirect: Bool { prefix.isEmpty }

    /// 把 GitHub 原始地址拼成实际请求地址
    func wrap(_ raw: String) -> String {
        isDirect ? raw : prefix + raw
    }

    /// 展示用的地址（直连时显示说明文字）
    var displayPrefix: String {
        isDirect ? "不加前缀，直接访问 github.com" : prefix
    }
}
