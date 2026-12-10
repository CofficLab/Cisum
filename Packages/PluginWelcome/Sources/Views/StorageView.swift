import LumiUI
import SwiftUI

public struct StorageView: View {
    private let isICloudAvailable: Bool
    private let currentStorageSelection: WelcomeStorageSelection?
    private let updateStorageSelection: @MainActor (WelcomeStorageSelection) throws -> Void
    private let onRefreshAvailability: @MainActor () -> Void

    @State private var tempStorageSelection: WelcomeStorageSelection?
    /// 持久化失败的说明；非空时在 Continue 下方展示并允许重试。
    @State private var commitError: String?

    public init(
        isICloudAvailable: Bool,
        currentStorageSelection: WelcomeStorageSelection?,
        updateStorageSelection: @escaping @MainActor (WelcomeStorageSelection) throws -> Void,
        onRefreshAvailability: @escaping @MainActor () -> Void = {}
    ) {
        self.isICloudAvailable = isICloudAvailable
        self.currentStorageSelection = currentStorageSelection
        self.updateStorageSelection = updateStorageSelection
        self.onRefreshAvailability = onRefreshAvailability
        _tempStorageSelection = State(initialValue: WelcomeStorageSelectionPolicy.displayedSelection(
            currentStorageSelection: currentStorageSelection,
            isICloudAvailable: isICloudAvailable
        ))
    }

    public var body: some View {
        AppSettingSection(
            title: String(localized: "Media Storage Location", bundle: .module),
            titleAlignment: .center
        ) {
            VStack(spacing: 12) {
                AppSettingRow(
                    title: String(localized: "iCloud Drive", bundle: .module),
                    description: String(localized: "Files stored in iCloud\nAccessible on other devices\nEnsure sufficient iCloud storage", bundle: .module),
                    icon: AppSymbol.cloud,
                    action: {
                        // Selecting a row only updates the draft; nothing is
                        // persisted until the user taps Continue.
                        if isICloudAvailable {
                            selectDraft(.icloud)
                        }
                    }
                ) {
                    HStack {
                        if tempStorageSelection == .icloud {
                            Image(systemName: AppSymbol.checkmark)
                                .foregroundColor(.accentColor)
                        } else {
                            Text("Recommended", bundle: .module)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .opacity(isICloudAvailable ? 1 : 0.5)
                .disabled(!isICloudAvailable)
                .accessibilityIdentifier("cisum.welcome.storage.option.icloud")

                if !isICloudAvailable {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .imageScale(.small)
                        Text("iCloud Drive isn't available right now. Check your iCloud settings, then try again.", bundle: .module)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(String(localized: "Check Again", bundle: .module)) {
                            onRefreshAvailability()
                        }
                        #if os(macOS)
                        .buttonStyle(.link)
                        #else
                        .buttonStyle(.plain)
                        #endif
                        .font(.caption)
                        .accessibilityIdentifier("cisum.welcome.storage.recheck")
                    }
                    .padding(.leading, 32)
                    .padding(.bottom, 8)
                }

                Divider()

                AppSettingRow(
                    title: String(localized: "App Local Storage", bundle: .module),
                    description: String(localized: "Stored within the app, data will be lost if app is deleted", bundle: .module),
                    icon: AppSymbol.folder,
                    action: {
                        // Selecting a row only updates the draft; nothing is
                        // persisted until the user taps Continue.
                        selectDraft(.local)
                    }
                ) {
                    HStack {
                        if tempStorageSelection == .local {
                            Image(systemName: AppSymbol.checkmark)
                                .foregroundColor(.accentColor)
                        }
                    }
                }
                .accessibilityIdentifier("cisum.welcome.storage.option.local")

                Divider()

                // Explicit confirmation: without this button the overlay would
                // stay up forever for first-run users who only see the default
                // pre-selection checkmark.
                Button(action: confirmSelection) {
                    Text(String(localized: "Continue", bundle: .module))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(tempStorageSelection == nil)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("cisum.welcome.storage.continue")
                .padding(.top, 4)

                // 写入失败必须让用户看到原因并可重试；此前错误只进日志，
                // Continue 看起来「点了没反应」。
                if let commitError {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .imageScale(.small)
                        Text(String(localized: "Couldn't save storage location: \(commitError)", bundle: .module))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("cisum.welcome.storage.error")
                }
            }
            .onAppear(perform: onAppear)
            .onDisappear(perform: onDisappear)
            .onChange(of: isICloudAvailable) { _, available in
                // 可用性从不可用变为可用时，尚未落盘的选择回到新的默认值；
                // 已保存的选择（currentStorageSelection 非空）保持不动。
                guard currentStorageSelection == nil else { return }
                tempStorageSelection = WelcomeStorageSelectionPolicy.displayedSelection(
                    currentStorageSelection: nil,
                    isICloudAvailable: available
                )
            }
        }
    }

    private func onAppear() {
        let displayedSelection = WelcomeStorageSelectionPolicy.displayedSelection(
            currentStorageSelection: currentStorageSelection,
            isICloudAvailable: isICloudAvailable
        )
        tempStorageSelection = displayedSelection

        if let displayedSelection, WelcomeStorageSelectionPolicy.shouldPersistDisplayedSelectionOnAppear(
            currentStorageSelection: currentStorageSelection,
            displayedSelection: displayedSelection
        ) {
            // 预选值顺带落盘只是便利路径；失败留给 Continue 显式提交时报出。
            try? updateSelection(displayedSelection)
        }
    }

    private func onDisappear() {
        guard let tempStorageSelection else { return }
        guard WelcomeStorageSelectionPolicy.shouldPersistDisplayedSelectionOnDisappear(
            currentStorageSelection: currentStorageSelection,
            displayedSelection: tempStorageSelection
        ) else { return }

        try? updateSelection(tempStorageSelection)
    }

    /// Updates the draft only. Rows are selectable without committing, so the
    /// user can change their mind before tapping Continue.
    private func selectDraft(_ selection: WelcomeStorageSelection) {
        tempStorageSelection = WelcomeStorageSelectionPolicy.validatedSelection(
            selection,
            isICloudAvailable: isICloudAvailable
        )
    }

    /// Explicit confirmation: commits the draft, which opens the storage gate
    /// and dismisses the first-run overlay.
    ///
    /// 写入失败时保留引导层并在按钮下方显示原因；用户可再次点击重试。
    private func confirmSelection() {
        guard let tempStorageSelection else { return }
        commitError = nil
        do {
            try updateSelection(tempStorageSelection)
        } catch {
            commitError = error.localizedDescription
        }
    }

    private func updateSelection(_ selection: WelcomeStorageSelection) throws {
        let validatedSelection = WelcomeStorageSelectionPolicy.validatedSelection(
            selection,
            isICloudAvailable: isICloudAvailable
        )
        tempStorageSelection = validatedSelection
        try updateStorageSelection(validatedSelection)
    }
}

enum WelcomeStorageSelectionPolicy {
    static func validatedSelection(
        _ selection: WelcomeStorageSelection,
        isICloudAvailable: Bool
    ) -> WelcomeStorageSelection {
        if selection == .icloud && !isICloudAvailable {
            return .local
        }

        return selection
    }

    static func displayedSelection(
        currentStorageSelection: WelcomeStorageSelection?,
        isICloudAvailable: Bool
    ) -> WelcomeStorageSelection? {
        if let currentStorageSelection {
            if currentStorageSelection == .icloud && !isICloudAvailable {
                return .local
            }

            return currentStorageSelection
        }

        return isICloudAvailable ? .icloud : .local
    }

    static func defaultSelection(
        currentStorageSelection: WelcomeStorageSelection?,
        isICloudAvailable: Bool
    ) -> WelcomeStorageSelection {
        displayedSelection(
            currentStorageSelection: currentStorageSelection,
            isICloudAvailable: isICloudAvailable
        ) ?? (isICloudAvailable ? .icloud : .local)
    }

    static func shouldPersistDisplayedSelectionOnAppear(
        currentStorageSelection: WelcomeStorageSelection?,
        displayedSelection: WelcomeStorageSelection?
    ) -> Bool {
        currentStorageSelection != nil && displayedSelection != currentStorageSelection
    }

    static func shouldPersistDisplayedSelectionOnDisappear(
        currentStorageSelection: WelcomeStorageSelection?,
        displayedSelection: WelcomeStorageSelection?
    ) -> Bool {
        currentStorageSelection != nil && displayedSelection != currentStorageSelection
    }
}
