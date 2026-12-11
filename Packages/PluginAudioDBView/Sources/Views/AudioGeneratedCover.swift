import SwiftUI

/// 生成式歌曲封面：无内嵌封面时按文件名确定性生成。
///
/// 与有声书的 `BookGeneratedCover` 同一设计语言（标题哈希色相的双色调
/// 渐变 + 声波环 + 首字大字 + 角标），按音乐行场景改为正方形构图。
/// 作为「封面画作」在深浅色模式下保持同一外观，避免跟随主题闪烁。
struct AudioGeneratedCover: View {
    let title: String

    var body: some View {
        ZStack {
            LinearGradient(
                colors: Self.gradientColors(for: title),
                startPoint: UnitPoint(x: 0.12, y: 0.0),
                endPoint: UnitPoint(x: 0.88, y: 1.0)
            )

            rings
            monogram
            glyph
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(7)
            sheen
        }
    }

    private var rings: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.58)
            let maxRadius = hypot(size.width, size.height) * 0.55
            let step: CGFloat = 10
            var radius: CGFloat = 6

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
                    lineWidth: 1
                )
                radius += step
            }
        }
        .mask(
            RadialGradient(
                colors: [.black.opacity(0.9), .clear],
                center: UnitPoint(x: 0.5, y: 0.58),
                startRadius: 6,
                endRadius: 70
            )
        )
    }

    private var monogram: some View {
        Text(firstCharacter)
            .font(.system(size: 21, weight: .bold))
            .foregroundStyle(.white.opacity(0.92))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 1.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var glyph: some View {
        Image(systemName: "music.note")
            .font(.system(size: 9, weight: .medium))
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
        let hue = AudioTileColorPolicy.hue(for: title)
        return [
            Color(hue: hue, saturation: 0.52, brightness: 0.20),
            Color(hue: hue, saturation: 0.55, brightness: 0.33),
            Color(hue: (hue + 0.045).truncatingRemainder(dividingBy: 1.0), saturation: 0.50, brightness: 0.47),
        ]
    }
}
