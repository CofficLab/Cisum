import LumiUI
import ProviderBook
import SwiftUI

/// 有声书仓库加载态（BookDBTips · `.loading`）。
///
/// 替代「裸 spinner + 一行格式串」的旧加载页：
/// - **玻璃徽章 + 扩散光环**：glassUltra 徽章（book.closed 图标）加两层
///   错峰扩散光环与轻微浮动，表达「正在扫描仓库」；
/// - **格式徽章**：支持格式逐个成 chip，聚合朗读为一句「支持的格式」；
/// - **不确定进度条**：细条 shimmer 扫掠，只表达「在工作」，不承诺进度；
/// - **骨架书架**：与 `BookGrid` 正式网格同尺寸（adaptive 150 / 间距 12/16），
///   读取完成后骨架原位换成真实封面，内容不跳动。
///
/// 动效全部经 `LumiMotion` 尊重「减弱动态效果」偏好：光环静帧隐藏、
/// 进度段静帧停在条中、shimmer 静帧显示基础底色。
struct BookDBLoadingView: View {
    @LumiTheme private var appTheme
    @LumiMotionPreferenceReader private var motionPreference
    @State private var isBadgeFloating = false

    var body: some View {
        VStack(spacing: 0) {
            hero
                .padding(.top, 18)
            shelf
                .padding(.top, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
    }

    // MARK: - 中心区

    private var hero: some View {
        VStack(spacing: 0) {
            ZStack {
                PulseRing(startDelay: 0)
                PulseRing(startDelay: 1.4)
                badge
                    .offset(y: isBadgeFloating ? -3 : 0)
                    .animation(
                        LumiMotion.enabled(
                            .easeInOut(duration: 3.2).repeatForever(autoreverses: true),
                            preference: motionPreference
                        ),
                        value: isBadgeFloating
                    )
            }
            .frame(width: 76, height: 76)
            .task { isBadgeFloating = true }

            Text("Reading book repository", bundle: .module)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(appTheme.textPrimary)
                .padding(.top, 16)

            chips
                .padding(.top, 10)

            IndeterminateBar()
                .padding(.top, 14)
        }
    }

    private var badge: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(DesignTokens.Material.glassUltra)
            .frame(width: 64, height: 64)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(appTheme.textSecondary.opacity(0.12), lineWidth: 1)
            )
            .overlay(
                Image(systemName: "book.closed")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(appTheme.primary)
            )
            .shadow(color: DesignTokens.Shadow.subtle, radius: 10, y: 3)
    }

    private var chips: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 52), spacing: 5)],
            alignment: .center,
            spacing: 5
        ) {
            ForEach(BookPluginInfo.supportedExtensions, id: \.self) { format in
                Text(format.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(appTheme.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(
                        appTheme.primary.opacity(0.11),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
        }
        .frame(maxWidth: 300)
        // 徽章组聚合为一句「支持的格式」，避免逐 chip 朗读；
        // 与空仓库态共用同一字符串键，UI 测试口径不变。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "Supported formats: \(BookPluginInfo.supportedExtensions.joined(separator: ", "))",
                bundle: .module
            )
        )
    }

    // MARK: - 骨架书架

    private var shelf: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
            alignment: .center,
            spacing: 16
        ) {
            ForEach(0..<4, id: \.self) { _ in
                SkeletonBookTile()
            }
        }
        .padding(.horizontal, 16)
    }
}

/// 扩散光环：描边圆自徽章边缘向外放大并渐隐；两层错峰形成连续的扫描波。
private struct PulseRing: View {
    let startDelay: TimeInterval

    @LumiTheme private var appTheme
    @LumiMotionPreferenceReader private var motionPreference
    @State private var isAnimating = false

    var body: some View {
        Circle()
            .strokeBorder(appTheme.primary.opacity(0.55), lineWidth: 1.5)
            .frame(width: 64, height: 64)
            .scaleEffect(isAnimating ? 1.62 : 0.78)
            .opacity(isAnimating ? 0 : 0.5)
            .animation(
                LumiMotion.enabled(
                    .easeOut(duration: 2.8).repeatForever(autoreverses: false),
                    preference: motionPreference
                ),
                value: isAnimating
            )
            .task {
                if startDelay > 0 {
                    try? await Task.sleep(for: .seconds(startDelay))
                }
                isAnimating = true
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 不确定进度条：细条上的 shimmer 段往复扫掠。
/// 减弱动态时光段静帧停在条中间，仍表达「读取未结束」。
private struct IndeterminateBar: View {
    @LumiTheme private var appTheme
    @LumiMotionPreferenceReader private var motionPreference
    @State private var isAnimating = false

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(appTheme.textSecondary.opacity(0.14))
            Capsule()
                .frame(width: 78)
                .foregroundStyle(
                    LinearGradient(
                        colors: [.clear, appTheme.primary, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .offset(x: segmentOffset)
        }
        .frame(width: 170, height: 4)
        .clipShape(Capsule())
        .animation(
            LumiMotion.enabled(
                .easeInOut(duration: 1.7).repeatForever(autoreverses: false),
                preference: motionPreference
            ),
            value: isAnimating
        )
        .task { isAnimating = true }
        .accessibilityHidden(true)
    }

    private var segmentOffset: CGFloat {
        guard motionPreference.allowsMotion else { return 46 }
        return isAnimating ? 170 : -78
    }
}

/// 骨架书卡：主题色玻璃底 + 底部两条文字占位，整卡 shimmer 扫过。
/// 尺寸与 `BookGrid` 正式网格对齐（adaptive 150，卡高 200，圆角 8）。
private struct SkeletonBookTile: View {
    @LumiTheme private var appTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [appTheme.primary.opacity(0.12), appTheme.primary.opacity(0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(height: 200)
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    AppSkeletonBlock(height: 9, shape: .capsule, color: appTheme.textPrimary.opacity(0.18))
                    AppSkeletonBlock(height: 7, shape: .capsule, color: appTheme.textPrimary.opacity(0.10))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shimmer(isActive: true)
    }
}
