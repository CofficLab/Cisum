import MagicKit
import LumiUI
import Foundation
import OSLog
import SwiftUI
import ProviderToast

enum AudioItemFileActionPolicy {
    static func canRevealInFinder(_ url: URL) -> Bool {
        pathExistsIncludingSymlink(url)
    }

    static func pathExistsIncludingSymlink(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) {
            return true
        }

        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }
}

/// 音频列表项视图组件
/// 用于在 AudioList 中展示单个音频文件
struct AudioItemView: View, Equatable, SuperLog {
    nonisolated static let emoji = "🎵"
    nonisolated static let verbose = false

    @ObservedObject var listViewModel: AudioListViewModel
    @Environment(\.toastProviding) private var toastProvider
    @LumiTheme private var appTheme

    let url: URL

    /// 该行是否代表当前选中项。
    ///
    /// 纳入相等判断：选中变化时只有新旧两行重算，其余行仍被 `.equatable()` 短路。
    /// 不读 `listViewModel.selection`，是为了让相等判断完全由构造参数决定。
    let isSelected: Bool

    /// 删除确认对话框
    @State private var showDeleteConfirmation = false

    /// 移除下载确认对话框
    @State private var showRemoveDownloadConfirmation = false

    /// 指针悬停状态（仅桌面端有实际效果）
    @State private var isHovered = false

    nonisolated static func == (lhs: AudioItemView, rhs: AudioItemView) -> Bool {
        lhs.url == rhs.url && lhs.isSelected == rhs.isSelected
    }

    init(_ url: URL, listViewModel: AudioListViewModel, isSelected: Bool = false) {
        self.url = url
        self.isSelected = isSelected
        self._listViewModel = ObservedObject(wrappedValue: listViewModel)
    }
}

// MARK: - View

extension AudioItemView {
    var body: some View {
        row
        // visionOS 的 List 行不会作为 button 进入可访问性树（见
        // CisumVisionOSUITests 的记录），Voice Control / 切换控制用户无法
        // 激活行。显式合并子元素并声明按钮特征，让行始终可被辅助功能激活。
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cisum.audio-library.item.title")
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button(action: playAudio) {
                Label {
                    Text("Play", bundle: .module)
                } icon: {
                    Image(systemName: "play.fill")
                }
            }

            #if os(macOS)
            if AudioItemFileActionPolicy.canRevealInFinder(url) {
                Button {
                    showInFinder()
                } label: {
                    Label {
                        Text("Show in Finder", bundle: .module)
                    } icon: {
                        Image(systemName: "finder")
                    }
                }
            }

            Button {
                exportToDownloads()
            } label: {
                Label {
                    Text("Export to Downloads", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.down.doc")
                }
            }
            #endif

            Divider()

            if url.checkIsICloud(verbose: false) && url.isDownloaded {
                Button {
                    showRemoveDownloadConfirmation = true
                } label: {
                    Label {
                        Text("Remove Download", bundle: .module)
                    } icon: {
                        Image(systemName: "arrow.down.circle")
                    }
                }
            }

            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                Label {
                    Text("Delete", bundle: .module)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
            .confirmationDialog(
                Text("Delete this file?", bundle: .module),
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button(role: .destructive) {
                    deleteFile()
                } label: {
                    Text("Delete", bundle: .module)
                }
            } message: {
                Text(url.lastPathComponent)
            }
            .confirmationDialog(
                Text("Remove the downloaded copy? The file will remain in iCloud.", bundle: .module),
                isPresented: $showRemoveDownloadConfirmation,
                titleVisibility: .visible
            ) {
                Button {
                    removeDownload()
                } label: {
                    Text("Remove Download", bundle: .module)
                }
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
            } message: {
                Text(url.lastPathComponent)
            }
    }

    /// 卡片行：圆角表面 + 方形封面 + 文件信息 + 选中指示。
    ///
    /// 从 `AppListRow`（贴边、直角）改为圆角卡片：封面替代小圆图标成为行的
    /// 主视觉，选中态由选中底色 + 主题色描边 + 尾部声波指示共同表达。
    private var row: some View {
        Button(action: playAudio) {
            HStack(alignment: .center, spacing: 12) {
                // 头像部分：kit 内部下载监控已关闭（进度由插件状态源驱动），
                // 进度环与封面重建统一交给 `AudioItemAvatarView`——
                // 它直接观察进度容器，因此不受 `AudioList` 对整行的 `.equatable()` 短路影响。
                AudioItemAvatarView(
                    store: listViewModel.downloadStore,
                    url: url,
                    size: CGSize(width: AudioItemCoverLayout.side, height: AudioItemCoverLayout.side),
                    backgroundColor: appTheme.primary.opacity(0.1),
                    verbose: Self.verbose
                )

                // 文件信息部分
                VStack(alignment: .leading, spacing: 4) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)

                    AudioItemFileSizeLabel(
                        url: url,
                        downloadStore: listViewModel.downloadStore
                    )
                }

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(appTheme.primary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .appSurface(
            style: surfaceStyle,
            cornerRadius: AudioItemCoverLayout.rowCornerRadius,
            borderColor: surfaceBorderColor
        )
        .appHover { isHovered = $0 }
        .padding(.horizontal, 10)
    }

    private var surfaceStyle: AppSurfaceStyle {
        if isSelected { return .listRowSelected }
        if isHovered { return .listRowHover }
        return .listRow
    }

    private var surfaceBorderColor: Color? {
        if isSelected { return appTheme.primary.opacity(0.3) }
        if isHovered { return appTheme.appHoverBorder }
        return nil
    }
}

// MARK: - Action

extension AudioItemView {
    /// 导出到下载目录
    private func exportToDownloads() {
        let sourceURL = url
        Task {
            do {
                let finalDestinationURL = try await Task.detached(priority: .userInitiated) {
                    try await Self.copyToDownloads(sourceURL)
                }.value

                if Self.verbose {
                    os_log("\(Self.t)✅ File exported to: \(finalDestinationURL.path)")
                }
                toastProvider?.info(String(localized: "File copied to Downloads", bundle: .module))
            } catch {
                if Self.verbose {
                    os_log("\(Self.t)❌ Failed to export file: \(error.localizedDescription)")
                }
                toastProvider?.error(String(localized: "Export failed: \(error.localizedDescription)", bundle: .module))
            }
        }
    }

    nonisolated static func copyToDownloads(_ sourceURL: URL, downloadsURL: URL? = nil) async throws -> URL {
        // 获取下载目录
        let downloadsURL = try downloadsURL ?? FileManager.default.url(
            for: .downloadsDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )

        try FileManager.default.createDirectory(at: downloadsURL, withIntermediateDirectories: true)

        let finalDestinationURL = uniqueDestination(for: sourceURL, in: downloadsURL)
        let sourceToCopy = copySourceURL(for: sourceURL)

        try await sourceToCopy.ensureLocalAvailability()

        try FileManager.default.copyItem(at: sourceToCopy, to: finalDestinationURL)
        return finalDestinationURL
    }

    nonisolated private static func copySourceURL(for sourceURL: URL) -> URL {
        let resolvedURL = sourceURL.resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.fileExists(atPath: resolvedURL.path) else {
            return sourceURL
        }

        return resolvedURL
    }

    nonisolated static func uniqueDestination(for sourceURL: URL, in directory: URL) -> URL {
        var destinationURL = directory.appendingPathComponent(sourceURL.lastPathComponent)
        var counter = 2

        while AudioItemFileActionPolicy.pathExistsIncludingSymlink(destinationURL) {
            let fileNameWithoutExtension = sourceURL.deletingPathExtension().lastPathComponent
            let fileExtension = sourceURL.pathExtension
            let newFileName = fileExtension.isEmpty
                ? "\(fileNameWithoutExtension) \(counter)"
                : "\(fileNameWithoutExtension) \(counter).\(fileExtension)"
            destinationURL = directory.appendingPathComponent(newFileName)
            counter += 1
        }

        return destinationURL
    }

    /// 播放音频
    private func playAudio() {
        if Self.verbose { os_log("\(Self.t)🖱️ Row action fired: \(url.lastPathComponent)") }
        Task {
            listViewModel.userSelected(url)
            if Self.verbose { os_log("\(Self.t)✅ Row action forwarded to AudioListViewModel: \(url.lastPathComponent)") }
        }
    }

    /// 在 Finder 中显示
    private func showInFinder() {
        #if os(macOS)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            if Self.verbose {
                os_log("\(Self.t)🔍 Showing in Finder: \(url.path)")
            }
        #endif
    }

    /// 删除文件（经 AudioListViewModel 委托，View 只发意图）。
    private func deleteFile() {
        listViewModel.deleteFile(url)
    }

    /// 移除 iCloud 文件的本地下载副本，释放磁盘空间。
    private func removeDownload() {
        let sourceURL = url
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try sourceURL.removeDownload()
                }.value

                if Self.verbose {
                    os_log("\(Self.t)✅ Removed download: \(sourceURL.lastPathComponent)")
                }
                toastProvider?.info(String(localized: "Download removed. File remains in iCloud.", bundle: .module))
            } catch {
                if Self.verbose {
                    os_log("\(Self.t)❌ Failed to remove download: \(error.localizedDescription)")
                }
                toastProvider?.error(String(localized: "Failed to remove download: \(error.localizedDescription)", bundle: .module))
            }
        }
    }
}
