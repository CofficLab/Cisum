import LumiUI
import SwiftUI

/// 生成式书封：无内嵌封面时按书名确定性生成。
///
/// 构成：深色双色调渐变（沿用 `BookTileColorPolicy` 的标题哈希色相）
/// + 声波环纹理 + 首字大字 + CJK 竖排书脊题名 + 耳机角标。作为「封面
/// 画作」在深浅色模式下保持同一外观，避免跟随主题闪烁。
struct BookGeneratedCover: View {
    let title: String
    /// 缩略图形态（继续收听卡）：缩小主字并省略书脊与角标。
    var compact: Bool = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: Self.gradientColors(for: title),
                startPoint: UnitPoint(x: 0.12, y: 0.0),
                endPoint: UnitPoint(x: 0.88, y: 1.0)
            )

            rings
            monogram
            if !compact {
                spine
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(9)
                glyph
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
            }
            sheen
        }
    }

    private var rings: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.58)
            let maxRadius = hypot(size.width, size.height) * 0.55
            let step: CGFloat = compact ? 14 : 22
            var radius: CGFloat = compact ? 8 : 14

            while radius < maxRadius {
                let rect = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(.white.opacity(0.10)),
                    lineWidth: 1.1
                )
                radius += step
            }
        }
        .mask(
            RadialGradient(
                colors: [.black.opacity(0.9), .clear],
                center: UnitPoint(x: 0.5, y: 0.58),
                startRadius: 8,
                endRadius: compact ? 90 : 170
            )
        )
    }

    private var monogram: some View {
        Text(firstCharacter)
            .font(.system(size: compact ? 24 : 52, weight: .bold))
            .foregroundStyle(.white.opacity(0.92))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, compact ? 0 : 10)
    }

    /// 竖排书脊题名：仅对 CJK 为主的标题展示，拉丁字母逐字竖排观感差。
    private var spine: some View {
        Group {
            if BookTrackDisplayPolicy.isCJKDominant(title) {
                VStack(spacing: 2.5) {
                    ForEach(Array(title.prefix(8).enumerated()), id: \.offset) { _, character in
                        Text(String(character))
                            .font(.system(size: 9, weight: .semibold))
                    }
                }
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var glyph: some View {
        Image(systemName: "headphones")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.5))
    }

    private var sheen: some View {
        LinearGradient(
            colors: [.white.opacity(0.16), .clear],
            startPoint: UnitPoint(x: 0.7, y: 0.0),
            endPoint: UnitPoint(x: 0.3, y: 0.6)
        )
    }

    private var firstCharacter: String {
        String(title.prefix(1))
    }

    /// 由标题哈希色相派生的三段渐变：暗部 → 中间调 → 亮部，略带色相偏移。
    private static func gradientColors(for title: String) -> [Color] {
        let hue = BookTileColorPolicy.hue(for: title)
        return [
            Color(hue: hue, saturation: 0.52, brightness: 0.20),
            Color(hue: hue, saturation: 0.55, brightness: 0.33),
            Color(hue: (hue + 0.045).truncatingRemainder(dividingBy: 1.0), saturation: 0.50, brightness: 0.47),
        ]
    }
}
