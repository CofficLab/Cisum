import LumiUI
import SwiftUI

struct BookDBUnavailableView: View {
    let errorDescription: String
    var onRetry: (() -> Void)?

    var body: some View {
        VStack(spacing: 20) {
            AppEmptyState(
                icon: "exclamationmark.triangle",
                title: String(localized: "Book repository is unavailable", bundle: .module),
                description: String(localized: "Database location could not be opened: \(errorDescription)", bundle: .module)
            )
            .accessibilityIdentifier("cisum.scene.audiobooks.unavailable")

            if let onRetry {
                AppButton(
                    String(localized: "Reload", bundle: .module),
                    systemImage: "arrow.clockwise",
                    style: .secondary,
                    size: .small
                ) {
                    onRetry()
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cisum.scene.audiobooks")
    }
}
