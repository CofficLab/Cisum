import Foundation
import MagicKit
import SwiftUI

/// 当前有声书的章节列表弹层：列出全部可播放章节，点选任意一节直接播放。
///
/// 书有上百个文件时，上一章/下一章逐个切太慢；这里提供完整的跳跃入口，
/// 打开时自动滚到正在播放的章节，并高亮当前章节。
struct BookChapterListPopover: View {
    @ObservedObject var viewModel: BookControlViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var didAutoScroll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()

            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    content
                }
                .task {
                    await viewModel.loadChapters()
                    scrollToCurrentChapter(with: proxy)
                }
                .onChange(of: viewModel.chapters) { _, chapters in
                    guard !chapters.isEmpty else { return }
                    scrollToCurrentChapter(with: proxy)
                }
            }
        }
        .accessibilityIdentifier("cisum.book.chapters.list")
        #if os(iOS)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 320, maxHeight: 520)
        #else
        .frame(width: 320, height: 420)
        #endif
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Chapters", bundle: .module)
                    .font(.headline)
                if let root = viewModel.chapterListRoot {
                    Text(verbatim: root.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if !viewModel.chapters.isEmpty {
                Text(verbatim: "\(viewModel.chapters.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isChapterListLoading {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading chapters…", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.chapters.isEmpty {
            Text("No chapters found.", bundle: .module)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        } else {
            chapterList
        }
    }

    private var chapterList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(Array(viewModel.chapters.enumerated()), id: \.element) { index, chapter in
                    chapterRow(index: index, chapter: chapter)
                        .id(chapter)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private func chapterRow(index: Int, chapter: URL) -> some View {
        let isCurrent = isCurrentChapter(chapter)

        return Button {
            viewModel.playChapter(chapter)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: "\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(minWidth: 24, alignment: .trailing)

                Text(verbatim: displayName(for: chapter))
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)

                Spacer(minLength: 8)

                if isCurrent {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isCurrent ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("cisum.book.chapters.row.\(index)")
        .accessibilityValue(
            isCurrent
                ? String(localized: "Current chapter", bundle: .module)
                : ""
        )
    }

    private func isCurrentChapter(_ chapter: URL) -> Bool {
        guard let current = viewModel.currentChapterURL else { return false }
        return BookControlFileLocationIdentity.representsSameFile(chapter, current)
    }

    /// 章节展示名：书籍内相对路径去掉扩展名；单文件书回退为文件名。
    private func displayName(for chapter: URL) -> String {
        guard let root = viewModel.chapterListRoot else {
            return chapter.title
        }

        let relativePath = BookControlChapterLoader.relativePath(chapter, in: root)
        let name = (relativePath as NSString).deletingPathExtension
        return name.isEmpty ? chapter.title : name
    }

    /// 打开弹层后只自动滚动一次：用户在列表里浏览时不被播放切换拽走。
    private func scrollToCurrentChapter(with proxy: ScrollViewProxy) {
        guard !didAutoScroll else { return }
        guard let current = viewModel.chapters.first(where: isCurrentChapter) else { return }

        didAutoScroll = true
        withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo(current, anchor: .center)
        }
    }
}
