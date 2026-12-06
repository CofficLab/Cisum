import Foundation

/// 按提交顺序串行执行异步副作用，保证「最后提交的意图」一定是最后落地的那个。
///
/// 快速连续触发（反复切换喜欢、播放模式）时，每个事件各起一个独立任务，完成
/// 顺序不受控：旧保存可能在新保存之后落地并覆盖它。这里一次只跑一个意图，
/// 队列顺序即提交顺序，因此最终状态永远对应最后一次提交；意图之间也不会并发
/// 穿插。
@MainActor
final class SerialIntentQueue<Intent> {
    private let perform: @MainActor (Intent) async -> Void
    private var pending: [Intent] = []
    private var isDraining = false

    init(perform: @escaping @MainActor (Intent) async -> Void) {
        self.perform = perform
    }

    /// 提交一个意图：排到队尾，按提交顺序依次执行，绝不并发。
    func submit(_ intent: Intent) {
        pending.append(intent)
        guard !isDraining else { return }
        isDraining = true
        Task { @MainActor [weak self] in
            await self?.drain()
        }
    }

    private func drain() async {
        while !pending.isEmpty {
            let intent = pending.removeFirst()
            await perform(intent)
        }
        isDraining = false
    }
}
