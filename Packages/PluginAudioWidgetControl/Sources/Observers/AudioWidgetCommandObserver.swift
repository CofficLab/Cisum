import CoreFoundation
import Foundation
import MagicKit

/// Widget 控制命令的集中观察者（迁移 Phase 4）。
///
/// 注册 Darwin 通知中心监听器（Widget → App 跨进程通信），并订阅
/// `.audioWidgetCommandReceived` 通知驱动 `AudioWidgetControlViewModel`
/// 处理命令；App 回到前台时补消费一次命令计数（挂起期间错过的 Darwin
/// 通知不会补发）。
@MainActor
final class AudioWidgetCommandObserver: SuperLog {
    nonisolated static let emoji = "📟"
    nonisolated static let verbose = false

    private static let darwinNotificationName = "com.yueyi.cisum.widgetCommand" as CFString

    private weak var viewModel: AudioWidgetControlViewModel?
    private var token: NSObjectProtocol?
    private var activationToken: NSObjectProtocol?
    private var darwinRegistered = false

    init(viewModel: AudioWidgetControlViewModel) {
        self.viewModel = viewModel
        setupDarwinListener()
        token = NotificationCenter.default.addObserver(
            forName: .audioWidgetCommandReceived,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.viewModel?.handleWidgetCommands()
            }
        }
        activationToken = NotificationCenter.default.addObserver(
            forName: AudioWidgetActivation.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.viewModel?.handleWidgetCommands()
            }
        }
    }

    func cancel() {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
        token = nil
        if let activationToken {
            NotificationCenter.default.removeObserver(activationToken)
        }
        activationToken = nil

        if darwinRegistered {
            CFNotificationCenterRemoveObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque(),
                CFNotificationName(Self.darwinNotificationName),
                nil
            )
            darwinRegistered = false
        }
    }

    private func setupDarwinListener() {
        guard !darwinRegistered else { return }
        darwinRegistered = true

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let callback: CFNotificationCallback = { _, _, _, _, _ in
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .audioWidgetCommandReceived, object: nil)
            }
        }

        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            callback,
            Self.darwinNotificationName,
            nil,
            .deliverImmediately
        )
    }
}
