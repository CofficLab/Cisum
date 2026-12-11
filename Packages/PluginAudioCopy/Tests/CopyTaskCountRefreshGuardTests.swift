#if os(macOS)
    import Testing
    @testable import PluginAudioCopy

    /// 回归 #119：完成事件必须作废在途的计数读取。
    struct CopyTaskCountRefreshGuardTests {
        @Test
        func latestReadWins() {
            var guardState = CopyTaskCountRefreshGuard()
            let first = guardState.begin()
            let second = guardState.begin()

            #expect(!guardState.accepts(first))
            #expect(guardState.accepts(second))
        }

        @Test
        func completionInvalidatesEveryInFlightRead() {
            var guardState = CopyTaskCountRefreshGuard()
            let inFlight = guardState.begin()

            guardState.invalidate()

            #expect(!guardState.accepts(inFlight))
        }

        @Test
        func aReadStartedAfterCompletionIsAccepted() {
            var guardState = CopyTaskCountRefreshGuard()
            guardState.invalidate()

            let fresh = guardState.begin()

            #expect(guardState.accepts(fresh))
        }
    }
#endif
