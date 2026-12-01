import LumiUI
import SwiftUI

/// 播放器控制区封面/标题视图。
///
/// 复刻原 ControlView 默认 HeroView 的行为：右侧封面栏可见（宽度 > 768）或
/// 高度不足时只显示标题，否则显示主封面与标题。
struct PlaybackHeroView: View {
    @ObservedObject private var viewModel: PlaybackHeroViewModel
    @LumiTheme private var appTheme

    private let titleViewHeight: CGFloat = 60
    private let failureRowHeight: CGFloat = 30
    private let isDemoMode: Bool

    init(viewModel: PlaybackHeroViewModel, isDemoMode: Bool) {
        self.viewModel = viewModel
        self.isDemoMode = isDemoMode
    }

    private var title: String {
        viewModel.currentURL?.deletingPathExtension().lastPathComponent ?? ""
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if viewModel.isHeroVisible, shouldShowAlbum(in: geometry) {
                    if isDemoMode {
                        demoAlbumView
                            .frame(maxWidth: .infinity)
                            .frame(height: albumHeight(in: geometry))
                    } else {
                        viewModel.makeMediaView()
                            .frame(maxWidth: .infinity)
                            .frame(height: albumHeight(in: geometry))
                    }
                } else if viewModel.showsIdlePlaceholder, shouldShowAlbum(in: geometry) {
                    // 「无当前曲目」占位：仓库里有歌但用户还没选。
                    // 真实封面缺席时这块区域本会整片空白，占位接手它。
                    idlePlaceholderAlbumView
                        .frame(maxWidth: .infinity)
                        .frame(height: albumHeight(in: geometry))
                }

                if viewModel.isHeroVisible {
                    Text(title)
                        .font(.system(size: 24))
                        .accessibilityIdentifier("cisum.player.title")
                        .lineLimit(2)
                        .minimumScaleFactor(0.3)
                        .multilineTextAlignment(.center)
                        .frame(width: max(0, geometry.size.width - 32))
                        .frame(height: titleViewHeight)
                        .foregroundStyle(appTheme.textPrimary)
                        .shadow(color: appTheme.background.opacity(0.18), radius: 8, y: 2)

                    // 标题下方**不再**渲染下载状态行：载入态由控制区插槽
                    // 内的载入横幅统一呈现（名称、百分比、取消/重试）。
                    // 封面区保持正常封面，不再用大圆环重复同一进度。

                    // 失败就地呈现：不弹模态（模态遮罩会挡住整个播放器，
                    // 体验上等同 App 卡死），在这里给出原因与重试入口。
                    if let failureText = viewModel.failureText {
                        failureCaption(failureText)
                            .frame(width: max(0, geometry.size.width - 32))
                            .frame(height: failureRowHeight)
                    }
                } else if viewModel.showsIdlePlaceholder {
                    // 占位态的提示文案：占据真实播放器里「曲目标题」的位置，
                    // 让这一屏看起来仍像一个播放器，而不是一块说明卡片。
                    Text(Self.idlePlaceholderText)
                        .font(.system(size: 24))
                        .accessibilityIdentifier("cisum.player.idle.placeholder")
                        .lineLimit(2)
                        .minimumScaleFactor(0.3)
                        .multilineTextAlignment(.center)
                        .frame(width: max(0, geometry.size.width - 32))
                        .frame(height: titleViewHeight)
                        .foregroundStyle(appTheme.textPrimary)
                        .shadow(color: appTheme.background.opacity(0.18), radius: 8, y: 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 占位态的提示文案。
    ///
    /// 与空仓库引导的「开始使用 Cisum」区分开：那是**仓库空**时的引导，
    /// 这里说的是**仓库有歌但还没选**——用户该去仓库挑一首。
    private static let idlePlaceholderText = String(
        localized: "Pick a track to start playing",
        bundle: .module
    )

    private func shouldShowAlbum(in geometry: GeometryProxy) -> Bool {
        !AppResponsivePlayerLayoutMetrics.shared.shouldShowSecondaryColumn(width: geometry.size.width)
            && geometry.size.height > AppResponsivePlayerLayoutMetrics.shared.secondaryColumnMinimumHeight
    }

    private func albumHeight(in geometry: GeometryProxy) -> CGFloat {
        let showsFailureRow = viewModel.isHeroVisible && viewModel.failureText != nil
        let reserved = titleViewHeight + (showsFailureRow ? failureRowHeight : 0)
        return max(0, geometry.size.height - reserved)
    }

    /// 失败条：原因 + 重试，窄到单行，绝不遮挡封面与控件。
    private func failureCaption(_ message: String) -> some View {
        HStack(spacing: 8) {
            ErrorIconView(size: 12, weight: .semibold)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(appTheme.error)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("cisum.player.hero.error")

            Button {
                Task { await viewModel.retry() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    Text(viewModel.retryLabel)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(appTheme.error)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(appTheme.error.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("cisum.player.hero.retry")
        }
    }

    private var demoAlbumView: some View {
        Image.coffeeReelIcon(useDefaultBackground: false, handleRotation: 0)
            .shadowXxxl()
    }

    /// 占位态的封面：品牌图（咖啡滤杯）。
    ///
    /// 用 `useDefaultBackground: true` 让品牌渐变底色一并显示——这是本插件
    /// 自己的品牌资产（`CoffeeReelIcon`），纯代码绘制、任意尺寸都清晰，
    /// 与空仓库引导用宿主 app 图标不同：占位态表达的是「播放器还没东西可放」，
    /// 用品牌图形比用 app 图标更贴近「这是一个播放器」这件事。
    private var idlePlaceholderAlbumView: some View {
        Image.coffeeReelIcon(useDefaultBackground: true, handleRotation: 0)
            .shadowXxxl()
    }
}
