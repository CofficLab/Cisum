import SwiftUI

/// 生成式书封：无内嵌封面时按书名确定性生成（继续收听卡缩略图使用）。
struct BookGeneratedCover: View {
    let title: String
    var compact: Bool = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: Self.gradientColors(for: title),
                startPoint: UnitPoint(x: 0.12, y: 0.0),
                endPoint: UnitPoint(x: 0.88, y: 1.0)
            )

            rings
            monogram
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
            .font(.system(size: compact ? 20 : 52, weight: .bold))
            .foregroundStyle(.white.opacity(0.92))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private static func gradientColors(for title: String) -> [Color] {
        let hue = hue(for: title)
        return [
            Color(hue: hue, saturation: 0.52, brightness: 0.20),
            Color(hue: hue, saturation: 0.55, brightness: 0.33),
            Color(hue: (hue + 0.045).truncatingRemainder(dividingBy: 1.0), saturation: 0.50, brightness: 0.47),
        ]
    }

    /// 与书库网格书块一致的标题哈希色相。
    private static func hue(for title: String) -> Double {
        let offsetBasis: UInt64 = 14_695_981_039_346_656_037
        let prime: UInt64 = 1_099_511_628_211
        let hash = title.unicodeScalars.reduce(offsetBasis) { partialResult, scalar in
            (partialResult ^ UInt64(scalar.value)) &* prime
        }
        return Double(hash % 360) / 360
    }
}
