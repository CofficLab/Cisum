import LumiUI
import ProviderScene
import SwiftUI

/// 场景切换器：工具栏入口，弹出应用自绘的场景面板，点击场景行即切换——
/// 两场景的切换一步完成。
///
/// 刻意不用系统 `Menu`：macOS 上它渲染成原生菜单（系统边框、系统字体与
/// 高亮），混在自定义玻璃语言的工具栏里观感突兀。按钮也保持「图标 + 展开
/// 提示」的极简形态，与工具栏其他入口的密度一致。
///
/// 由 `ScenePlugin` 通过 `addToolBarButtons()` 贡献到工具栏（迁移自
/// `ProviderToolbar` 的 `DefaultToolbarProviding`）。
struct SceneSwitcher: View {
    @ObservedObject var viewModel: SceneSelectionViewModel

    private var scenes: [AppScene] { viewModel.scenes }
    private var current: AppScene? { viewModel.currentScene }

    @State private var isPresented = false

    var body: some View {
        if scenes.count > 1, let current {
            Button {
                isPresented.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: current.iconName)
                    // 展开提示：只显示当前场景图标时，用户猜不出这是切换入口。
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("cisum.scene.switcher")
            .accessibilityLabel(Text("Switch Scene", bundle: .module))
            .accessibilityValue(Text(Self.sceneTitle(current)))
            .popover(isPresented: $isPresented) {
                SceneListPanel(viewModel: viewModel, dismissAction: { isPresented = false })
            }
        }
    }

    private static func sceneTitle(_ scene: AppScene) -> String {
        String(localized: String.LocalizationValue(scene.displayName), bundle: .module)
    }
}

/// 场景面板：玻璃底、两行式圆角行（名称 + 一句话介绍）；当前场景染主题色
/// 并带对勾，点击行立即切换。
private struct SceneListPanel: View {
    @ObservedObject var viewModel: SceneSelectionViewModel
    let dismissAction: () -> Void

    @LumiTheme private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(viewModel.scenes) { scene in
                SceneRow(
                    scene: scene,
                    description: Self.sceneDescription(scene),
                    isCurrent: scene == viewModel.currentScene,
                    action: {
                        viewModel.select(scene)
                        dismissAction()
                    }
                )
            }
        }
        .padding(6)
        .frame(width: 250)
        .background(panelBackground)
    }

    private static func sceneDescription(_ scene: AppScene) -> String {
        switch scene {
        case .music:
            String(localized: "Browse and play the music library", bundle: .module)
        case .audiobooks:
            String(localized: "Browse and play the audiobooks", bundle: .module)
        }
    }

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(DesignTokens.Material.glassUltra)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.textSecondary.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: DesignTokens.Shadow.subtle, radius: 12, y: 4)
    }
}

/// 面板里的一行场景：图标 + 名称 + 介绍，悬停亮起、当前项高亮。
private struct SceneRow: View {
    let scene: AppScene
    let description: String
    let isCurrent: Bool
    let action: () -> Void

    @LumiTheme private var theme
    @LumiMotionPreferenceReader private var motionPreference
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: scene.iconName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(textColor)
                    Text(description)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? theme.primary.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
            .animation(
                LumiMotion.enabled(.easeOut(duration: 0.12), preference: motionPreference),
                value: isHovered
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cisum.scene.option.\(scene.accessibilityID)")
        // 行内加入介绍后，把朗读文案收敛为场景名，避免标签被介绍串接。
        .accessibilityLabel(title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .onHover { hovering in
            LumiMotion.animate(
                LumiMotion.enabled(LumiMotion.hover, preference: motionPreference)
            ) {
                isHovered = hovering
            }
        }
    }

    private var iconColor: Color {
        if isCurrent { return theme.primary }
        return isHovered ? theme.textPrimary : theme.textSecondary
    }

    private var textColor: Color {
        if isCurrent { return theme.textPrimary }
        return isHovered ? theme.textPrimary : theme.textSecondary
    }

    private var title: String {
        String(localized: String.LocalizationValue(scene.displayName), bundle: .module)
    }
}
