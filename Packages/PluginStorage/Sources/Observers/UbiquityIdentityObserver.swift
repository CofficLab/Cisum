import CloudKit
import Foundation

/// 观察运行时 iCloud 身份 / 账号变化。
///
/// 存储可用性是从**当前** iCloud 身份推导出来的：用户退出登录、换账号或重新
/// 登录时，`storageRoot` / `hasUsableStorageLocation` 会在没有任何显式存储调用的
/// 情况下改变。Provider 必须把这些变化广播出去，否则 UI 与仓库监控会停在上一
/// 个账号的状态上。
final class UbiquityIdentityObserver: @unchecked Sendable {
    /// 系统投递的身份 / 账号变化通知。
    static let notificationNames: [Notification.Name] = [
        .NSUbiquityIdentityDidChange,
        .CKAccountChanged,
    ]

    private let center: NotificationCenter
    private let names: [Notification.Name]
    private let onChange: @Sendable () -> Void
    private let lock = NSLock()
    private var tokens: [NSObjectProtocol] = []

    init(
        center: NotificationCenter = .default,
        names: [Notification.Name] = UbiquityIdentityObserver.notificationNames,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.center = center
        self.names = names
        self.onChange = onChange
    }

    /// 开始观察。回调在主线程上投递（通知队列固定为 `.main`）。
    func start() {
        let onChange = self.onChange
        let newTokens = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                onChange()
            }
        }
        lock.withLock { tokens.append(contentsOf: newTokens) }
    }

    func stop() {
        let removed: [NSObjectProtocol] = lock.withLock {
            let current = tokens
            tokens.removeAll()
            return current
        }
        removed.forEach(center.removeObserver)
    }
}
