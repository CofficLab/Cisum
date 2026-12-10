import CryptoKit
import Foundation
import ImageIO
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif

/// 封面解码器：把封面原始字节**在后台**解码、按显示尺寸降采样，并缓存解码结果。
///
/// 书库网格和有声书封面区原先各自在主 actor 上 `NSImage(data:)` /
/// `UIImage(data:)`：一张 2000px 的封面会整张解码后才缩到格子大小，而且
/// 单元格回收或播放状态变化时还会反复重解码，滚动与切章时直接卡主线程。
///
/// 这里用 `CGImageSource` 的缩略图 API 按目标像素直接生成位图，整个解码
/// 过程离开调用方 actor；结果按「数据指纹 + 目标尺寸」缓存，重复请求
/// 不再解码。
public enum CoverImageDecoder {
    /// 解码结果缓存；key 为 `数据指纹-目标像素尺寸`。
    ///
    /// `NSCache` 自身线程安全，可被任意线程的并发解码共享。
    private static let cache = NSCache<NSString, ImageBox>()

    /// 把封面数据解码为显示用图片。
    ///
    /// - Parameters:
    ///   - data: 封面原始字节；`nil` / 空数据返回 `nil`。
    ///   - maxPixelSize: 长边像素上限；小于该尺寸的图片不会被放大。
    public static func image(from data: Data?, maxPixelSize: Int) async -> Image? {
        guard let data, data.isEmpty == false, maxPixelSize > 0 else { return nil }

        let key = cacheKey(for: data, maxPixelSize: maxPixelSize)
        if let cached = cache.object(forKey: key) {
            return cached.image
        }

        // 解码必须离开调用方 actor：调用方是 @MainActor 的视图容器，
        // `NSImage(data:)` / `UIImage(data:)` 的完整解码会阻塞 UI。
        let decoded = await Task.detached(priority: .userInitiated) {
            makeImage(from: data, maxPixelSize: maxPixelSize)
        }.value

        if let decoded {
            cache.setObject(ImageBox(decoded), forKey: key)
        }
        return decoded
    }

    /// 按目标尺寸生成缩略位图；测试直接断言像素尺寸。
    static func thumbnail(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            // 让位图在后台线程完成解码，主 actor 拿到的是已就绪的图片。
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func makeImage(from data: Data, maxPixelSize: Int) -> Image? {
        guard let cgImage = thumbnail(from: data, maxPixelSize: maxPixelSize) else { return nil }
#if os(macOS)
        let size = NSSize(width: cgImage.width, height: cgImage.height)
        return Image(nsImage: NSImage(cgImage: cgImage, size: size))
#elseif os(iOS) || os(visionOS)
        return Image(uiImage: UIImage(cgImage: cgImage))
#else
        return nil
#endif
    }

    /// 缓存 key：数据指纹保证换封面后不会命中旧图，尺寸区分不同展示位。
    private static func cacheKey(for data: Data, maxPixelSize: Int) -> NSString {
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex)-\(maxPixelSize)" as NSString
    }
}

/// `NSCache` 只收引用类型，SwiftUI `Image` 是值类型，包一层。
private final class ImageBox {
    let image: Image

    init(_ image: Image) {
        self.image = image
    }
}
