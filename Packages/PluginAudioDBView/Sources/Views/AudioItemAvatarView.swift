import Combine
import MagicKit
import OSLog
import SwiftUI

/// 行封面的布局常量。
enum AudioItemCoverLayout {
    /// 行内方形封面的边长。
    static let side: CGFloat = 48
    /// 封面圆角。
    static let cornerRadius: CGFloat = 12
    /// 行卡片圆角。
    static let rowCornerRadius: CGFloat = 14
}

/// 头像重建标识：URL + 缩略图重载次数。
///
/// iCloud 文件下载完成后内容才真正落到本地，此时必须让封面视图重建并重新
/// 加载。把它作为 `.id(...)` 的值，下载完成一次即换新 id。
struct AudioItemAvatarIdentity: Hashable {
    let id: URL
    let reloadToken: Int
}

/// 列表项封面：下载中显示进度环，其余时候显示「内嵌封面 / 生成式封面」。
///
/// ## 为什么独立成视图
///
/// `AudioList` 对每一行套了 `.equatable()`，而 `AudioItemView` 的相等判断不包含
/// 下载进度，因此**整行**不会因为进度变化而重算。进度环与封面重建都必须绕过
/// 这层短路，所以本视图直接观察 `CloudDownloadProgressStore`。
///
/// ## 为什么下载中用进度环「取代」封面，而不是叠在封面之上
///
/// iCloud 文件在下载完成前本地并不存在，底下的封面层要么是占位要么是错误态，
/// 与进度环叠在一起自相矛盾。改成**取代**之后：下载中只画进度环；下载完成、
/// 重载标记变化后再换新 id 让封面就位。
struct AudioItemAvatarView: View {
    private let store: CloudDownloadProgressStore

    let url: URL
    let size: CGSize
    let backgroundColor: Color
    let verbose: Bool

    init(
        store: CloudDownloadProgressStore,
        url: URL,
        size: CGSize = CGSize(width: AudioItemCoverLayout.side, height: AudioItemCoverLayout.side),
        backgroundColor: Color = .blue.opacity(0.1),
        verbose: Bool = false
    ) {
        self.store = store
        self.url = url
        self.size = size
        self.backgroundColor = backgroundColor
        self.verbose = verbose
    }

    var body: some View {
        // 只观察该文件自己的进度模型：别的文件下载不会让这一行失效重绘。
        AudioItemAvatarContent(
            progress: store.model(for: url),
            url: url,
            size: size,
            backgroundColor: backgroundColor,
            verbose: verbose
        )
    }
}

private struct AudioItemAvatarContent: View {
    @ObservedObject var progress: FileDownloadProgress

    let url: URL
    let size: CGSize
    let backgroundColor: Color
    let verbose: Bool

    /// 当前下载进度；`nil` 表示没有进行中的下载（此时显示封面）。
    private var activeProgress: Double? {
        AudioItemAvatarPolicy.activeProgress(progress.progress)
    }

    /// 缩略图重载次数；下载完成一次即换新 id，强制重建封面视图重载内容。
    private var reloadToken: Int {
        progress.completionToken
    }

    var body: some View {
        if let activeProgress {
            AudioDownloadProgressRing(
                progress: activeProgress,
                size: size,
                backgroundColor: backgroundColor
            )
        } else {
            AudioItemCoverView(url: url, size: size, verbose: verbose)
                .id(AudioItemAvatarIdentity(id: url, reloadToken: reloadToken))
        }
    }
}

/// 行内封面：优先内嵌元数据封面；没有就回退生成式封面。
///
/// 直接调用 `URL.thumbnail`（与 `AvatarView` 同一条带磁盘缓存的加载链路），
/// 但 `useDefaultIcon` 关闭——「无封面」不再画通用文件图标，而是让
/// `AudioGeneratedCover` 兜底，列表主视觉保持方块封面的一致观感。
/// iCloud 未下载的文件仍会拿到系统的 iCloud 下载图标（生成器层面返回）。
private struct AudioItemCoverView: View {
    let url: URL
    let size: CGSize
    let verbose: Bool

    @State private var embeddedImage: Image?

    /// 请求缩略图的边长：两倍于显示尺寸以覆盖 Retina，上限 256。
    private var requestEdge: CGFloat {
        min(max(size.width, size.height) * 2, 256)
    }

    var body: some View {
        ZStack {
            if let embeddedImage {
                embeddedImage
                    .resizable()
                    .scaledToFill()
            } else {
                // 生成式封面兼任占位与兜底：任务先画它，元数据封面就绪后无缝替换。
                AudioGeneratedCover(title: url.deletingPathExtension().lastPathComponent)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: AudioItemCoverLayout.cornerRadius, style: .continuous))
        .task(id: url) { await loadEmbeddedCover() }
    }

    private func loadEmbeddedCover() async {
        let capturedURL = url
        let edge = requestEdge

        do {
            let result = try await capturedURL.thumbnail(
                size: CGSize(width: edge, height: edge),
                useDefaultIcon: false,
                verbose: verbose,
                reason: "AudioItemCoverView"
            )
            guard !Task.isCancelled else { return }
            embeddedImage = result?.toSwiftUIImage()
        } catch {
            // 失败（含「本地不存在」）不置错误态：生成式封面就是最终兜底。
            if verbose {
                os_log(.error, "AudioItemCoverView load failed for \(capturedURL.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }
}

/// 头像呈现策略：哪些进度值算「进行中的下载」。
enum AudioItemAvatarPolicy {
    /// 只有 `0 < progress < 1` 才是进行中的下载。
    ///
    /// `0` 表示没有下载记录，`1` 表示已经完成——两者都要把位置让给封面。
    static func activeProgress(_ value: Double) -> Double? {
        guard value > 0, value < 1 else { return nil }
        return value
    }
}
