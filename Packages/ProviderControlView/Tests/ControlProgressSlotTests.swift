import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ProviderControlView

/// 进度行的预留高度必须容得下 `MagicProgressBar` 的真实内容。
///
/// `MagicProgressBar` 是 `VStack(spacing: 4) { Slider; caption2 时间标签 }`，
/// 约需 20 + 4 + 14pt。槽位一旦小于它，滑杆会被压缩到 0、标签被裁切
/// （#89）。
@MainActor
struct ControlProgressSlotTests {
    private let sliderHeight: CGFloat = 20
    private let labelsSpacing: CGFloat = 4
    private let labelsHeight: CGFloat = 14

    /// 与 `MagicProgressBar` 同形的替身：滑杆可压缩，标签行定高。
    private var progressContent: some View {
        VStack(spacing: labelsSpacing) {
            Color.blue.frame(maxHeight: .infinity)
            Color.green.frame(height: labelsHeight)
        }
    }

    private func countPixels(_ data: Data, isMatch: (Int, Int, Int) -> Bool) -> Int {
        var count = 0
        for index in stride(from: 0, to: data.count - 3, by: 4) {
            if isMatch(Int(data[index]), Int(data[index + 1]), Int(data[index + 2])) {
                count += 1
            }
        }
        return count
    }

    private func pixels(_ view: some View) throws -> Data {
        let renderer = ImageRenderer(content: view.frame(width: 200, height: 400).background(Color.white))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: try #require(context.data), count: image.width * image.height * 4)
    }

    private func withProgressVisible(_ body: () throws -> Void) rethrows {
        let previous = ControlHeroVisibility.shared.isProgressVisible
        ControlHeroVisibility.shared.isProgressVisible = true
        defer { ControlHeroVisibility.shared.isProgressVisible = previous }
        try body()
    }

    @Test
    func progressSlotFitsSliderAndTimeLabels() throws {
        try withProgressVisible {
            let control = ControlView(
                stateViews: { [] },
                stateMessage: { "" },
                isDemoMode: false,
                stateView: AnyView(Color.clear),
                progressView: AnyView(progressContent)
            )

            let rendered = try pixels(control)
            let sliderPixels = countPixels(rendered) { $0 < 80 && $1 < 160 && $2 > 180 }
            let labelPixels = countPixels(rendered) { $0 < 100 && $1 > 150 && $2 < 100 }

            #expect(labelPixels > 0, "时间标签行被裁掉了")
            #expect(
                sliderPixels >= Int(sliderHeight * 200 * 0.9),
                "滑杆被压缩了：只剩 \(sliderPixels) 像素（应约 \(Int(sliderHeight * 200))）"
            )
        }
    }
}
