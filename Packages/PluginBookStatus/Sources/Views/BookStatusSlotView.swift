import SwiftUI

/// 控制区插槽内容：载入横幅优先，其次「继续收听」卡，否则为空。
struct BookStatusSlotView: View {
    @ObservedObject var loadingViewModel: BookLoadingViewModel
    @ObservedObject var continueViewModel: BookContinueViewModel
    let library: (any BookLoadingLibraryCapability)?

    var body: some View {
        if loadingViewModel.mode != .hidden {
            BookLoadingBanner(viewModel: loadingViewModel)
        } else if continueViewModel.isVisible, let summary = continueViewModel.summary {
            BookContinueCard(
                summary: summary,
                library: library,
                resume: { continueViewModel.handleContinueTap() }
            )
        } else {
            EmptyView()
        }
    }
}
