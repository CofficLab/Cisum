import Foundation

/// 尾沿去抖：把一串突发事件合并成安静期之后的一次交付。
///
/// ## 为什么不能用前沿过滤
///
/// 前沿过滤（「距上次处理不足 N 秒就丢弃」）会永久丢掉一串突发的**最终状态**：
/// 目录监控器只在内容变化时通知，丢掉的那一次之后没有任何东西会重放它。
/// 复制一个文件夹时，第一个事件（文件夹刚建好、里面还没有音频）被接受，
/// 后续所有事件都落在窗口内被丢弃——最终目录内容永远同步不进去。
///
/// 这里每次事件都重启计时，只有最后一代任务会真正执行，调用方因此总能
/// 拿到目录的最终快照。
final class TrailingDebounce: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var task: Task<Void, Never>?

    /// 记录一次事件并重启安静期；只有最后一代任务会执行 `action`。
    func schedule(after interval: TimeInterval, action: @escaping @Sendable () async -> Void) {
        lock.lock()
        generation &+= 1
        let scheduled = generation
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, interval) * 1_000_000_000))
            guard let self, self.isCurrent(scheduled) else { return }
            await action()
        }
        lock.unlock()
    }

    /// 丢弃尚未交付的事件。
    func cancel() {
        lock.lock()
        generation &+= 1
        task?.cancel()
        task = nil
        lock.unlock()
    }

    private func isCurrent(_ candidate: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == candidate
    }
}
