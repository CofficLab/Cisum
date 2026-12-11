import LumiUI
import SwiftUI

/// Playback progress control shared by the playback kit and playback plugins.
///
/// 自绘纤细进度条：已播部分主题色、未播部分弱化，拇指默认隐藏、
/// 悬停/拖动时浮现并放大，拖动中拇指上方浮出玻璃时间预览气泡。
/// 取代系统 Slider——系统控件的大拇指与卡片化行、生成式封面的自绘
/// 语言不一致，也无法在封面取色背景上继续定制配色。
public struct MagicProgressBar: View {
    @Binding private var currentTime: TimeInterval
    private let duration: TimeInterval
    private let onSeek: (TimeInterval) -> Void

    @LumiTheme private var appTheme

    @State private var scrubbing = MagicProgressBarScrubbing()
    @State private var isHovering = false
    @State private var isDragging = false

    public init(
        currentTime: Binding<TimeInterval>,
        duration: TimeInterval,
        onSeek: @escaping (TimeInterval) -> Void
    ) {
        self._currentTime = currentTime
        self.duration = duration
        self.onSeek = onSeek
    }

    public var body: some View {
        VStack(spacing: MagicProgressBarPolicy.timeLabelsSpacing) {
            track

            // 已播 / 剩余时长：裸进度条让人无从得知曲目有多长、还剩多久
            // （有声书尤其需要）。剩余带负号，与主流播放器的读法一致。
            // 时长未知（无当前曲目）时不显示，避免出现无意义的 0:00 / 0:00。
            if MagicProgressBarPolicy.normalizedDuration(duration) > 0 {
                HStack {
                    Text(MagicProgressBarPolicy.formattedTime(displayedTime))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(MagicProgressBarPolicy.remainingTimeLabel(remainingTime))
                        .foregroundStyle(.secondary)
                }
                .font(.caption2.monospacedDigit())
            }
        }
        // 整条折叠成单个可调节元素：VoiceOver 用户用上下扫动 ±15s，
        // 值朗读「已播 / 总时长」（时间格式语言无关，无需本地化键）。
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(verbatim: MagicProgressBarPolicy.accessibilityValue(
            displayedTime: displayedTime,
            duration: duration
        )))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                seekTo(MagicProgressBarPolicy.accessibilitySeekTime(
                    from: displayedTime,
                    forward: true,
                    duration: duration
                ))
            case .decrement:
                seekTo(MagicProgressBarPolicy.accessibilitySeekTime(
                    from: displayedTime,
                    forward: false,
                    duration: duration
                ))
            @unknown default:
                break
            }
        }
    }

    // MARK: - Track

    private var track: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let ratio = MagicProgressBarPolicy.normalizedProgress(
                currentTime: displayedTime,
                duration: duration
            )
            let thumbX = width * ratio

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.14))

                Capsule()
                    .fill(appTheme.primary)
                    .frame(width: max(0, min(width, thumbX)))

                if let previewTime = scrubbing.previewTime(isDragging: isDragging) {
                    Text(MagicProgressBarPolicy.formattedTime(previewTime))
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(MagicProgressBarPolicy.bubbleMaterial, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.30), radius: 8, y: 2)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.7)))
                        .position(
                            x: MagicProgressBarPolicy.bubbleCenter(thumbX: thumbX, trackWidth: width),
                            y: MagicProgressBarPolicy.bubbleOffsetY
                        )
                }

                Capsule()
                    .fill(Color.primary)
                    .frame(
                        width: MagicProgressBarPolicy.thumbSize,
                        height: MagicProgressBarPolicy.thumbSize
                    )
                    .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                    .scaleEffect(thumbScale)
                    .position(x: thumbX, y: MagicProgressBarPolicy.trackHeight / 2)
            }
            .animation(.easeOut(duration: 0.16), value: isHovering || isDragging)
            // 轨道只有 6pt 高：先钉住轨道粗细，再放进标准控件高度的热区里
            // 垂直居中。两层 frame 顺序不能反——反了 Capsule 会撑满整个热区，
            // 变成一根粗圆棍。小于 dragActivationDistance 的位移按点按（跳转）
            // 处理，纵向滚动也由此先于拖动接管。
            .frame(height: MagicProgressBarPolicy.trackHeight)
            .frame(height: MagicProgressBarPolicy.hitAreaHeight)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .gesture(
                DragGesture(minimumDistance: MagicProgressBarPolicy.dragActivationDistance)
                    .onChanged { value in
                        if !scrubbing.isScrubbing {
                            scrubbing.begin(at: currentTime, duration: duration)
                            isDragging = true
                        }
                        scrubbing.drag(
                            to: MagicProgressBarPolicy.seekTime(
                                locationX: value.location.x,
                                trackWidth: width,
                                duration: duration
                            ),
                            duration: duration
                        )
                    }
                    .onEnded { _ in
                        let releasedTime = scrubbing.end()
                        isDragging = false
                        currentTime = releasedTime
                        onSeek(releasedTime)
                    }
            )
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        seekTo(MagicProgressBarPolicy.seekTime(
                            locationX: value.location.x,
                            trackWidth: width,
                            duration: duration
                        ))
                    }
            )
        }
    }

    private var thumbScale: CGFloat {
        if isDragging { return MagicProgressBarPolicy.thumbScrubScale }
        return isHovering ? 1 : 0
    }

    private var displayedTime: TimeInterval {
        scrubbing.displayedTime(engineTime: currentTime, duration: duration)
    }

    /// 距播放结束的剩余时长；时长未知时退化为 0。
    private var remainingTime: TimeInterval {
        max(0, duration - displayedTime)
    }

    // MARK: - Actions

    /// 点按与无障碍增减共用的跳转入口。
    private func seekTo(_ time: TimeInterval) {
        let clampedTime = MagicProgressBarPolicy.normalizedTime(time, duration: duration)
        currentTime = clampedTime
        onSeek(clampedTime)
    }
}

/// 拖动期间的位置仲裁。
///
/// 拖动中引擎的周期时间观察者仍会改写 `currentTime`；若进度条直接读它，滑块
/// 会每秒被拉回实时播放位置两次，松手时的定位也会落在最后一次观察者写入
/// 的值上。拖动期间一律以用户拖到的值为准，松手才把结果交还给引擎。
struct MagicProgressBarScrubbing: Equatable {
    private(set) var isScrubbing = false
    private(set) var scrubbedTime: TimeInterval = 0

    mutating func begin(at engineTime: TimeInterval, duration: TimeInterval) {
        scrubbedTime = MagicProgressBarPolicy.normalizedTime(engineTime, duration: duration)
        isScrubbing = true
    }

    mutating func drag(to time: TimeInterval, duration: TimeInterval) {
        scrubbedTime = MagicProgressBarPolicy.normalizedTime(time, duration: duration)
    }

    /// 结束拖动并返回用户松手时的位置。
    mutating func end() -> TimeInterval {
        isScrubbing = false
        return scrubbedTime
    }

    func displayedTime(engineTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        isScrubbing
            ? scrubbedTime
            : MagicProgressBarPolicy.normalizedTime(engineTime, duration: duration)
    }

    /// 拖动中显示的目标时间（供预览气泡）；未拖动时为 nil。
    func previewTime(isDragging: Bool) -> TimeInterval? {
        isDragging ? scrubbedTime : nil
    }
}

public enum MagicProgressBarPolicy {
    /// 时间标签行与进度条的间距。
    public static let timeLabelsSpacing: CGFloat = 4

    /// 轨道粗细。
    public static let trackHeight: CGFloat = 6
    /// 可点按热区高度：轨道很细，热区放宽到标准控件尺寸才好点按。
    public static let hitAreaHeight: CGFloat = 44
    /// 拇指直径（静止时缩放为 0 隐藏）。
    public static let thumbSize: CGFloat = 14
    /// 拖动中拇指的放大倍数。
    public static let thumbScrubScale: CGFloat = 1.35
    /// 触发拖动的最小位移。
    public static let dragActivationDistance: CGFloat = 6
    /// 预览气泡相对轨道中心的垂直偏移（负值向上）。
    public static let bubbleOffsetY: CGFloat = -16
    /// 气泡水平方向的边缘安全距离：贴边时夹紧，避免被窗口裁掉。
    public static let bubbleEdgeInset: CGFloat = 36
    /// 无障碍增减调步长（秒）。
    public static let accessibilitySeekStep: TimeInterval = 15

    /// 气泡底衬：与 AppSurface 的 regular 玻璃同一材质。
    public static let bubbleMaterial: SwiftUI.Material = DesignTokens.Material.glass

    public static func normalizedDuration(_ duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        return duration
    }

    public static func normalizedTime(_ time: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard time.isFinite else { return 0 }

        let lowerBoundedTime = max(time, 0)
        let duration = normalizedDuration(duration)
        guard duration > 0 else { return 0 }
        return min(lowerBoundedTime, duration)
    }

    public static func normalizedProgress(currentTime: TimeInterval, duration: TimeInterval) -> Double {
        let duration = normalizedDuration(duration)
        guard duration > 0 else { return 0 }
        return normalizedTime(currentTime, duration: duration) / duration
    }

    public static func seekTime(locationX: CGFloat, trackWidth: CGFloat, duration: TimeInterval) -> TimeInterval {
        let duration = normalizedDuration(duration)
        guard duration > 0, locationX.isFinite, trackWidth.isFinite, trackWidth > 0 else { return 0 }

        let ratio = min(max(Double(locationX / trackWidth), 0), 1)
        return ratio * duration
    }

    /// 预览气泡的水平中心：跟随拇指，贴边时夹进安全区。
    public static func bubbleCenter(thumbX: CGFloat, trackWidth: CGFloat) -> CGFloat {
        guard thumbX.isFinite, trackWidth.isFinite, trackWidth > 0 else { return 0 }

        let lowerBound = bubbleEdgeInset
        let upperBound = max(lowerBound, trackWidth - bubbleEdgeInset)
        return min(max(thumbX, lowerBound), upperBound)
    }

    /// 无障碍增减调的目标时间：±15s 并夹在 [0, duration]。
    public static func accessibilitySeekTime(
        from time: TimeInterval,
        forward: Bool,
        duration: TimeInterval
    ) -> TimeInterval {
        let baseTime = normalizedTime(time, duration: duration)
        let steppedTime = baseTime + (forward ? accessibilitySeekStep : -accessibilitySeekStep)
        return normalizedTime(steppedTime, duration: duration)
    }

    /// 「-3:45」——剩余时长的主流读法。
    public static func remainingTimeLabel(_ remaining: TimeInterval) -> String {
        "-" + formattedTime(max(0, remaining))
    }

    /// 无障碍值：「已播 / 总时长」。
    public static func accessibilityValue(displayedTime: TimeInterval, duration: TimeInterval) -> String {
        "\(formattedTime(displayedTime)) / \(formattedTime(duration))"
    }

    /// 「分:秒」；超过一小时用「时:分:秒」——有声书动辄数小时，
    /// 分钟数破百（「75:33」）远不如「1:15:33」可读。
    public static func formattedTime(_ time: TimeInterval) -> String {
        let normalizedTime = time.isFinite ? max(time, 0) : 0
        let maximumDisplaySeconds = Int.max / 2
        let totalSeconds = Int(min(normalizedTime, TimeInterval(maximumDisplaySeconds)))
        let hours = totalSeconds / 3600
        guard hours > 0 else {
            return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
        }
        return String(format: "%d:%02d:%02d", hours, totalSeconds % 3600 / 60, totalSeconds % 60)
    }
}
