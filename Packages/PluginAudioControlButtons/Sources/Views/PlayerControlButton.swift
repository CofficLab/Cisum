import LumiUI
import SwiftUI

/// 播放器控制行的圆形图标按钮。
///
/// 与 LumiUI · AppCircularIconButton 同一视觉语言（glassUltra 玻璃底、
/// 描边、悬停描边增亮），在其上补两件事：
/// - **实心填充**（`fill: .solid`）：五键等大节奏不变，播放/暂停靠主题色
///   填充而非尺寸成为焦点。白色前景沿用 AppButton · primary 的约定。
/// - **按压回缩**：全部按钮按下缩至 0.94×，触屏上也有「回手」感。
/// 玻璃形态的静止外观与 AppCircularIconButton 保持一致，两颗组件可混排。
struct PlayerControlButton: View {
    /// 填充形态：玻璃（次要操作）或实心主题色（唯一主操作）。
    enum Fill {
        case glass
        case solid
    }

    let systemImage: String
    let accessibilityLabel: String?
    let size: CGFloat
    var fill: Fill = .glass
    var isActive: Bool = false
    /// 模式指示点：激活时图标染主题色、圆内底部留一枚小圆点。
    var showsModeDot: Bool = false
    let action: () -> Void

    @LumiTheme private var theme
    @LumiMotionPreferenceReader private var motionPreference
    @State private var isHovered = false

    /// 按压回缩幅度：比 LumiUI 的 pressScale（0.985）更可感——触屏没有
    /// hover，按压是唯一的「回手」反馈。
    private static let pressScale: CGFloat = 0.94
    /// 实心主按钮的悬停放大；玻璃按钮维持 AppCircularIconButton 的 1.006 不变。
    private static let solidHoverScale: CGFloat = 1.03

    var body: some View {
        Button(action: action) {
            content
                .frame(width: size, height: size)
                .background(backgroundShape)
                .overlay(alignment: .bottom) { modeDot }
                .overlay(borderOverlay)
                .shadow(color: shadowColor, radius: shadowRadius, y: shadowY)
                .contentShape(Circle())
                .scaleEffect(hoverScale)
                .animation(
                    LumiMotion.enabled(.easeOut(duration: 0.16), preference: motionPreference),
                    value: isHovered
                )
                .animation(
                    LumiMotion.enabled(.easeOut(duration: 0.16), preference: motionPreference),
                    value: isActive
                )
        }
        .buttonStyle(PressFeedbackButtonStyle(pressScale: Self.pressScale))
        .accessibilityLabel(accessibilityLabel ?? systemImage)
        .onHover { hovering in
            LumiMotion.animate(
                LumiMotion.enabled(LumiMotion.hover, preference: motionPreference)
            ) {
                isHovered = hovering
            }
        }
    }

    // MARK: - 内容

    /// 图标始终在圆心：模式圆点绝对定位在圆内底部，不占布局空间——
    /// 否则圆点隐藏时（顺序播放）图标会被预留空间顶得偏上。
    private var content: some View {
        icon
    }

    private var icon: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(iconColor)
    }

    @ViewBuilder private var modeDot: some View {
        if showsModeDot {
            Circle()
                .frame(width: dotSize, height: dotSize)
                .opacity(isActive ? 1 : 0)
                .padding(.bottom, dotBottomInset)
        }
    }

    private var iconColor: Color {
        if fill == .solid { return .white }
        // 模式激活的状态语言是「染图标 + 圆点」，描边保持安静。
        if showsModeDot && isActive { return theme.primary }
        return isActive ? theme.textPrimary : theme.textSecondary
    }

    // MARK: - 形状

    @ViewBuilder private var backgroundShape: some View {
        if fill == .solid {
            Circle().fill(theme.primary)
        } else {
            Circle().fill(DesignTokens.Material.glassUltra)
        }
    }

    @ViewBuilder private var borderOverlay: some View {
        if fill == .solid {
            // 实心圆上的一圈白色高光，替代玻璃圆的描边语义。
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
        } else {
            Circle().strokeBorder(borderColor, lineWidth: 1)
        }
    }

    private var borderColor: Color {
        if showsModeDot && isActive {
            return isHovered ? theme.primary.opacity(0.40) : theme.textSecondary.opacity(0.12)
        }
        if isActive { return theme.primary.opacity(0.55) }
        if isHovered { return theme.textSecondary.opacity(0.28) }
        return theme.textSecondary.opacity(0.12)
    }

    // MARK: - 动效

    private var hoverScale: CGFloat {
        guard motionPreference.allowsMotion else { return 1 }
        if fill == .solid { return isHovered ? Self.solidHoverScale : 1 }
        return isHovered ? LumiMotion.hoverScale : 1
    }

    private var shadowColor: Color {
        fill == .solid ? theme.primary.opacity(0.35) : DesignTokens.Shadow.subtle
    }

    private var shadowRadius: CGFloat { fill == .solid ? 10 : 4 }
    private var shadowY: CGFloat { fill == .solid ? 3 : 1 }

    // MARK: - 模式圆点度量

    private var dotSize: CGFloat { max(3, size * 0.055) }
    /// 圆点距圆内底边的留白：落在图标下方与描边之间。
    private var dotBottomInset: CGFloat { size * 0.105 }
}

/// 按压回缩按钮样式：按住缩到 pressScale，松开回弹。
private struct PressFeedbackButtonStyle: ButtonStyle {
    let pressScale: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressScale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
