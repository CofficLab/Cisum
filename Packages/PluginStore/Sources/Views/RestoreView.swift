import MagicKit
import LumiUI
import OSLog
import StoreKit
import SwiftUI

struct RestoreView: View, SuperEvent, SuperLog, SuperThread {
    @LumiTheme private var appTheme
    @Environment(\.colorScheme) var colorScheme: ColorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var subscriptions: [Product] = []
    @State private var refreshing = false
    @State private var error: Error? = nil
    @State private var restoreState: RestoreState = .idle

    nonisolated static let emoji = "🖥️"
    nonisolated static let verbose = false

    init() {}

    var body: some View {
        SheetContainer {
            VStack(spacing: 16) {
                // Description text.
                AppCard(style: .subtle, cornerRadius: 8, showShadow: false) {
                    VStack(spacing: 16) {
                        AppSheetIconHeader(systemImage: "icloud.and.arrow.down.fill", title: localized("Restore Purchase"), tint: appTheme.primary)
                        VStack(alignment: .leading, spacing: 12) {
                            AppInfoRow(
                                icon: "iphone.and.arrow.forward",
                                title: localized("Cross-Device Restore"),
                                description: localized("Restore purchases made on other devices"),
                                tint: appTheme.primary
                            )

                            AppInfoRow(
                                icon: "person.circle",
                                title: localized("Apple ID Verification"),
                                description: localized("Use the same Apple ID used for purchase"),
                                tint: appTheme.primary
                            )

                            AppInfoRow(
                                icon: "checkmark.circle",
                                title: localized("Feature Restore"),
                                description: localized("Get all purchased features after successful restore"),
                                tint: appTheme.primary
                            )
                        }
                        .padding(.vertical, 8)
                    }
                }

                // Status banner area
                if restoreState != .idle {
                    statusBanner
                }

                // Button area
                successButtons
                    .appIf(self.restoreState == .success)

                restoreButton
                    .appIf(self.restoreState == .failed || self.restoreState == .idle || self.restoreState == .nothingToRestore)
            }.appVStackCenter()
        }
    }

    // MARK: - View

    @ViewBuilder
    private var statusBanner: some View {
        switch restoreState {
        case .idle:
            EmptyView()
        case .restoring:
            AppStatusBanner(kind: .loading, title: localized("Restoring Purchase"), message: localized("Please wait, verifying your purchase records..."))
        case .success:
            AppStatusBanner(kind: .success, title: localized("Restore Successful"), message: localized("Successfully restored your purchase records, all features unlocked"))
        case .failed:
            AppStatusBanner(kind: .error, title: localized("Restore Failed"), message: error?.localizedDescription ?? localized("An error occurred while restoring, please try again later"))
        case .nothingToRestore:
            AppStatusBanner(kind: .info, title: localized("No Purchases Found"), message: localized("No previous purchases were found for this Apple ID."))
        }
    }

    @ViewBuilder
    private var restoreButton: some View {
        AppButton(
            restoreState == .failed ? localized("Retry Restore") : localized("Restore Purchase"),
            systemImage: "arrow.clockwise",
            style: .primary,
            fillsWidth: true
        ) {
            restorePurchase()
        }
        .disabled(restoreState == .restoring)
    }

    @ViewBuilder
    private var successButtons: some View {
        HStack(spacing: 12) {
            AppButton(localized("Done"), systemImage: "checkmark.circle.fill", style: .primary, fillsWidth: true) {
                dismiss()
            }

            AppButton(localized("Try Again"), systemImage: "arrow.clockwise", style: .primary, fillsWidth: true) {
                restoreState = .idle
                restorePurchase()
            }
        }
    }

    // MARK: - Actions

    private func restorePurchase() {
        restoreState = .restoring
        error = nil // Clear the previous error.
        Task {
            do {
                if Self.verbose {
                    os_log("\(self.t)🚀 Starting purchase restore")
                }
                try await AppStore.sync()
                // Sync 成功只代表回执刷新完成：真的持有有效权益才算恢复成功，
                // 否则「没买过任何东西」也会被报成「全部功能已解锁」。
                let restored = await Self.hasActiveEntitlement()
                if Self.verbose {
                    os_log("\(self.t)✅ Purchase restore completed, entitlement restored: \(restored)")
                }
                await MainActor.run {
                    if restored {
                        restoreState = .success
                        error = nil // Clear error information.
                        postRestore()
                    } else {
                        restoreState = .nothingToRestore
                        error = nil
                    }
                }
            } catch {
                await MainActor.run {
                    restoreState = .failed
                    self.error = error
                    if Self.verbose {
                        os_log("\(self.t)❌ Purchase restore failed: \(error.localizedDescription)")
                    }
                }
            }
        }
    }
}

private extension RestoreView {
    func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module)
    }

    /// 当前 Apple ID 是否真的持有有效权益。
    ///
    /// `Transaction.currentEntitlements` 只包含仍然有效的权益，被撤销或过期的
    /// 不会出现；未验证的交易一律不认，避免伪造回执骗过恢复流程。
    nonisolated static func hasActiveEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard RestoreEntitlementPolicy.isRestored([
                RestoreEntitlementPolicy.Entitlement(
                    isVerified: true,
                    revocationDate: transaction.revocationDate
                )
            ]) else { continue }
            return true
        }
        return false
    }
}

/// 恢复成功的唯一判据：同步完成后确实存在「已验证且未撤销」的权益。
///
/// `AppStore.sync()` 在用户什么都没买过时同样正常返回——把「没抛错」当作成功
/// 就是 #124 的假成功来源。
enum RestoreEntitlementPolicy {
    struct Entitlement {
        let isVerified: Bool
        let revocationDate: Date?
    }

    static func isRestored(_ entitlements: [Entitlement]) -> Bool {
        entitlements.contains { $0.isVerified && $0.revocationDate == nil }
    }
}

// MARK: - Types

/// Purchase restore state.
private enum RestoreState {
    case idle // Before restore.
    case restoring // Restore in progress.
    case success // A real entitlement was restored.
    /// Sync 完成但该 Apple ID 没有任何有效权益：不是失败，也不该报成功。
    case nothingToRestore
    case failed // Restore failed.
}

// MARK: - Supporting Views

// MARK: - Event Emitter

extension RestoreView {
    func postRestore() {
        NotificationCenter.default.post(name: .Restored, object: nil)
    }
}
