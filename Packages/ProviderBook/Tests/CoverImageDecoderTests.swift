import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
@testable import ProviderBook

/// 封面解码器的关键契约：
/// 1. 解码结果按长边上限降采样，绝不整张位图；
/// 2. 小图不放大；
/// 3. 无效 / 空数据安全返回 `nil`；
/// 4. 解码离开调用方 actor（本测试在非 main actor 上调用即可正常完成）。
struct CoverImageDecoderTests {
    @Test("大尺寸封面按目标像素降采样")
    func downsamplesLargeCoverToTargetPixelSize() throws {
        let data = try pngData(width: 1600, height: 1200)

        let thumbnail = try #require(CoverImageDecoder.thumbnail(from: data, maxPixelSize: 200))

        #expect(max(thumbnail.width, thumbnail.height) == 200)
        // 纵横比保持 4:3。
        #expect(thumbnail.width == 200)
        #expect(thumbnail.height == 150)
    }

    @Test("小尺寸封面不会被放大")
    func smallCoverIsNotUpscaled() throws {
        let data = try pngData(width: 120, height: 90)

        let thumbnail = try #require(CoverImageDecoder.thumbnail(from: data, maxPixelSize: 600))

        #expect(thumbnail.width == 120)
        #expect(thumbnail.height == 90)
    }

    @Test("无效数据安全返回 nil")
    func invalidDataYieldsNil() async {
        let garbage = Data("definitely not an image".utf8)

        #expect(CoverImageDecoder.thumbnail(from: garbage, maxPixelSize: 100) == nil)
        #expect(await CoverImageDecoder.image(from: garbage, maxPixelSize: 100) == nil)
    }

    @Test("空数据安全返回 nil")
    func emptyDataYieldsNil() async {
        #expect(await CoverImageDecoder.image(from: nil, maxPixelSize: 100) == nil)
        #expect(await CoverImageDecoder.image(from: Data(), maxPixelSize: 100) == nil)
    }

    @Test("合法封面解码为可显示图片")
    func validCoverDecodesToImage() async throws {
        let data = try pngData(width: 300, height: 200)

        let image = await CoverImageDecoder.image(from: data, maxPixelSize: 150)

        #expect(image != nil)
    }

    @Test("同一份数据重复请求仍返回图片（命中缓存）")
    func repeatedRequestsStayUsable() async throws {
        let data = try pngData(width: 320, height: 240)

        let first = await CoverImageDecoder.image(from: data, maxPixelSize: 160)
        let second = await CoverImageDecoder.image(from: data, maxPixelSize: 160)

        #expect(first != nil)
        #expect(second != nil)
    }

    private func pngData(width: Int, height: Int) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
