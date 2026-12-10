import MagicKit
import LumiUI
import OSLog
import ProviderBook
import SwiftUI

struct BookList: View, SuperLog, SuperThread {
    nonisolated static let emoji = "📖"

    @LumiTheme private var appTheme

    private let dependencies: BookDBViewDependencies
    private let viewModel: BookGridViewModel

    @State private var books: [BookDTO] = []

    private var displayableBooks: [BookDTO] { books }

    var total: Int { displayableBooks.count }
    var showTips: Bool {
        false
    }

    init(dependencies: BookDBViewDependencies, viewModel: BookGridViewModel) {
        self.dependencies = dependencies
        self.viewModel = viewModel
    }

    var body: some View {
        return List(displayableBooks) { item in
            BookTile(
                url: item.url,
                title: item.bookTitle,
                childCount: item.childCount,
                accent: appTheme.primary,
                viewModel: viewModel,
                dependencies: dependencies
            )
        }
        .task {
            books = await dependencies.bookLibrary?.books(reason: "BookList") ?? []
        }
    }
}

// MARK: - Action

extension BookList {
}

// MARK: - Event Handler

extension BookList {
}

// MARK: - Preview

#if os(macOS)

#endif