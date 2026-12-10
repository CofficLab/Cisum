import LumiUI
import ProviderBook
import SwiftUI

/// 「继续收听」置顶卡：展示上次播放的书、净化后的章节名、进度与位置，
/// 一键从存档位置续播。
struct BookContinueCard: View {
    let summary: BookContinueSummary
    /// App 主题强调色（来自 `LumiTheme`），用于标签、进度与续播按钮。
    let accent: Color
    let dependencies: BookDBViewDependencies
    let resume: () -> Void

    @State private var cover: Image? = nil
    @State private var coverIdentity: URL? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Continue Listening", bundle: .module)
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(accent)

            HStack(spacing: 12) {
                thumb
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.bookTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(summary.chapterLabel)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 8) {
                        if let fraction = summary.fraction {
                            ProgressView(value: fraction)
                                .tint(accent)
                                .scaleEffect(y: 0.7)
                        }
                        if let time = BookTrackDisplayPolicy.timeLabel(summary.time) {
                            Text(time)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: resume) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 40, height: 40)
                        .background(accent.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Continue Listening", bundle: .module))
            }
        }
        .padding(12)
        .background(
            Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .task(id: summary.bookURL) {
            await loadCover()
        }
        .accessibilityIdentifier("cisum.book.continue.card")
        .accessibilityElement(children: .combine)
    }

    private var thumb: some View {
        ZStack {
            Color.clear
            if let cover {
                cover
                    .resizable()
                    .scaledToFill()
            } else {
                BookGeneratedCover(title: summary.bookTitle, compact: true)
            }
        }
        .frame(width: 56, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 封面长边像素上限：56×70pt 在 3x 屏约 210px，留余量。
    private static let coverMaxPixelSize = 300

    private func loadCover() async {
        let bookURL = summary.bookURL
        if coverIdentity != bookURL {
            cover = nil
            coverIdentity = bookURL
        }

        guard let bookLibrary = dependencies.bookLibrary else { return }
        let coverData = await bookLibrary.coverData(for: bookURL)
        let image = await CoverImageDecoder.image(
            from: coverData,
            maxPixelSize: Self.coverMaxPixelSize
        )
        guard coverIdentity == bookURL else { return }
        cover = image
    }
}
