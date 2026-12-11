#if os(macOS)
    /// 任务计数读取的代际守卫。
    ///
    /// 每次读取先领一个 token；只有仍是最新 token 的读取才允许写入结论。
    /// 完成事件通过 `invalidate()` 作废所有在途读取，避免旧数据覆盖「已完成」。
    struct CopyTaskCountRefreshGuard: Equatable {
        private(set) var generation = 0

        /// 开始一次读取，返回本次读取的 token。
        mutating func begin() -> Int {
            generation += 1
            return generation
        }

        /// 作废所有在途读取（如任务完成）。
        mutating func invalidate() {
            generation += 1
        }

        /// 本次读取的结论是否仍可写入。
        func accepts(_ token: Int) -> Bool {
            token == generation
        }
    }
#endif
