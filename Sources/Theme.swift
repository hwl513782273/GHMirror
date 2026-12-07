import SwiftUI

// 全局配色表（深色主题，GitHub Dark + 紫色强调）。
// 调用时机：所有视图引用 Theme.xxx 取色，保证整体视觉统一，不分散写死颜色。
enum Theme {
    /// 窗口底色
    static let bg = Color(red: 0.055, green: 0.067, blue: 0.086)
    /// 面板/工具条底色
    static let panel = Color(red: 0.086, green: 0.098, blue: 0.125)
    /// 卡片底色
    static let card = Color(red: 0.122, green: 0.141, blue: 0.176)
    /// 卡片悬停/选中底色
    static let cardHover = Color(red: 0.164, green: 0.188, blue: 0.235)
    /// 分隔线/描边
    static let stroke = Color.white.opacity(0.08)
    /// 主文字
    static let text = Color(red: 0.918, green: 0.933, blue: 0.953)
    /// 次级文字
    static let textDim = Color(red: 0.545, green: 0.588, blue: 0.655)
    /// 弱文字
    static let textFaint = Color(red: 0.376, green: 0.416, blue: 0.478)
    /// 主强调色（紫）
    static let accent = Color(red: 0.486, green: 0.361, blue: 1.0)
    /// 次强调色（蓝）
    static let accent2 = Color(red: 0.286, green: 0.749, blue: 1.0)
    /// 成功/完成色
    static let green = Color(red: 0.239, green: 0.863, blue: 0.592)
    /// 警示色
    static let orange = Color(red: 1.0, green: 0.729, blue: 0.298)
    /// 失败色
    static let red = Color(red: 1.0, green: 0.412, blue: 0.412)
    /// 进度条底槽
    static let track = Color.white.opacity(0.10)
}
