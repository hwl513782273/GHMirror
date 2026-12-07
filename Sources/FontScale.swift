import SwiftUI

// 全局字体缩放：所有界面文字统一走 appFont(_:)，尺寸 = 基准字号 × 当前档位系数。
// 调用时机：视图里凡是需要显示文字的地方都用 .appFont(12, .semibold) 代替 .font(.system(size:12,...))；
// 档位由「设置 → 界面字体大小」控制，通过 Environment 下发，改档后所有视图自动重绘。

/// 全局字体缩放系数（默认 1.0 = 标准档）
private struct AppFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var appFontScale: CGFloat {
        get { self[AppFontScaleKey.self] }
        set { self[AppFontScaleKey.self] = newValue }
    }
}

/// 按当前缩放系数渲染文字
private struct AppFontModifier: ViewModifier {
    @Environment(\.appFontScale) private var scale
    let base: CGFloat
    let weight: Font.Weight
    let mono: Bool

    func body(content: Content) -> some View {
        // 0.5pt 取整，避免不同档位出现半像素发虚
        let size = max(7, (base * scale * 2).rounded() / 2)
        return content.font(
            mono
                ? .system(size: size, weight: weight, design: .monospaced)
                : .system(size: size, weight: weight)
        )
    }
}

extension View {
    /// 缩放感知字号。base 是标准档（1.0）下的设计字号。
    func appFont(_ base: CGFloat,
                 _ weight: Font.Weight = .regular,
                 mono: Bool = false) -> some View {
        modifier(AppFontModifier(base: base, weight: weight, mono: mono))
    }
}
