import LumiUI
import ProviderBook
import SwiftUI

/// 「继续收听」卡：展示上次播放的书、净化后的章节名、进度与位置，
/// 一键从存档位置续播。装在控制区载入插槽里（替代状态行与进度行），
/// 因此采用紧凑单行布局以适配插槽高度。
struct BookContinueCard: View {
    let summary: BookContinueSummary
    let library: (any BookLoadingLibraryCapability)?
    let resume: () -> Void

    @LumiTheme private var theme
    @State private var cover: Image? = nil
    @State private var coverIdentity: URL? = nil

    var body: some View {
        HStack(spacing: 10) {
            thumb
            VStack(alignment: .leading, spacing: 2) {
                Text("Continue Listening", bundle: .module)
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)

                Text(summary.bookTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(summary.chapterLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 6) {
                    if let fraction = summary.fraction {
                        ProgressView(value: fraction)
                            .tint(theme.primary)
                            .scaleEffect(y: 0.65)
                    }
                    if let time = BookTrackDisplayPolicy.timeLabel(summary.time) {
                        Text(time)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(theme.textTertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: resume) {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primary)
                    .frame(width: 32, height: 32)
                    .background(theme.primary.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Continue Listening", bundle: .module))
            .accessibilityIdentifier("cisum.player.continue.play")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .appSurface(style: .glass, cornerRadius: 12, borderColor: theme.divider, lineWidth: 1)
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        .padding(.vertical, 4)
        .padding(.horizontal, 16)
        .task(id: summary.bookURL) {
            await loadCover()
        }
        .accessibilityIdentifier("cisum.book.continue.card")
        .accessibilityElement(children: .contain)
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
        .frame(width: 42, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// 封面长边像素上限：42×52pt 在 3x 屏约 156px，留余量。
    private static let coverMaxPixelSize = 240

    private func loadCover() async {
        let bookURL = summary.bookURL
        if coverIdentity != bookURL {
            cover = nil
            coverIdentity = bookURL
        }

        guard let library else { return }
        let coverData = await library.coverData(for: bookURL)
        let image = await CoverImageDecoder.image(
            from: coverData,
            maxPixelSize: Self.coverMaxPixelSize
        )
        guard coverIdentity == bookURL else { return }
        cover = image
    }
}
