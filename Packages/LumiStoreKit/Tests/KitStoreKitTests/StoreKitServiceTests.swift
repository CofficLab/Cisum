import Foundation
import Testing
@testable import KitStoreKit

/// 权益推导的编排测试：交易应用与校准如何组合成最终的持有结论。
///
/// 这里锁定的都是「编排」层面的规则；单笔交易的判定规则在
/// `StoreKitSubscriptionAggregatorTests` 里逐条覆盖。
@Suite("StoreKitService entitlement derivation")
struct StoreKitServiceTests {

    /// 服务内部用真实当前时间判定过期，因此这里的基准取真实时间。
    private let now = Date()

    // MARK: - Test doubles

    private final class InMemoryStorage: StoreKitEntitlementStoring, @unchecked Sendable {
        private(set) var expiration: Date?
        private(set) var lastCheckedAt: Date?

        func loadExpiration() -> Date? { expiration }
        func saveExpiration(_ date: Date) { expiration = date }
        func clearExpiration() { expiration = nil }
        func loadLastCheckedAt() -> Date? { lastCheckedAt }
        func saveLastCheckedAt(_ date: Date) { lastCheckedAt = date }
    }

    @MainActor
    private final class HoldingRecorder {
        private(set) var holdings: [StoreKitSubscriptionHolding] = []
        func record(_ holding: StoreKitSubscriptionHolding) { holdings.append(holding) }
    }

    private actor CallCounter {
        private var count = 0
        func next() -> Int {
            count += 1
            return count
        }
    }

    private func summary(
        _ productID: String,
        type: StoreKitProductType = .autoRenewable,
        expiration: Date? = nil,
        purchaseDate: Date? = nil,
        revocationDate: Date? = nil
    ) -> StoreKitTransactionSummary {
        StoreKitTransactionSummary(
            productID: productID,
            productType: type,
            expirationDate: expiration ?? now.addingTimeInterval(3600),
            purchaseDate: purchaseDate ?? now.addingTimeInterval(-3600),
            revocationDate: revocationDate
        )
    }

    private func makeService(
        storage: InMemoryStorage = InMemoryStorage(),
        recorder: HoldingRecorder = HoldingRecorder()
    ) -> StoreKitService {
        StoreKitService(
            configuration: StoreKitConfiguration(
                productIDs: [],
                entitlementStorage: storage
            )
        ) { holding in
            recorder.record(holding)
        }
    }

    // MARK: - 一笔更新不得抹掉其它有效订阅

    /// 新交易到达时，已经有效的订阅必须仍然在持有结论里。
    @Test func transactionUpdateKeepsOtherValidSubscriptions() async {
        let service = makeService()
        let existing = summary("com.example.pro.yearly", expiration: now.addingTimeInterval(3600))
        await service.setCurrentEntitlementReader { [existing] }

        await service.applyTransaction(summary("com.example.pro.monthly", expiration: now.addingTimeInterval(7200)))

        let holding = await service.holding
        #expect(holding.activeSubscriptionProductIDs == ["com.example.pro.yearly", "com.example.pro.monthly"])
        #expect(holding.latestExpiration == now.addingTimeInterval(7200))
    }

    /// 一笔已过期的更新不得清空其它仍然有效的订阅。
    @Test func expiredUpdateDoesNotClearOtherValidSubscriptions() async {
        let service = makeService()
        let existing = summary("com.example.pro.yearly", expiration: now.addingTimeInterval(3600))
        await service.setCurrentEntitlementReader { [existing] }

        await service.applyTransaction(summary("com.example.pro.monthly", expiration: now.addingTimeInterval(-3600)))

        let holding = await service.holding
        #expect(holding.activeSubscriptionProductIDs == ["com.example.pro.yearly"])
        #expect(holding.latestExpiration == now.addingTimeInterval(3600))
    }

    // MARK: - 撤销

    /// 撤销的更新立即收回权益：商店不再把它列进当前权益，聚合结果为空。
    @Test func revokedUpdateRemovesEntitlement() async {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage)
        await service.setCurrentEntitlementReader { [] }

        await service.applyTransaction(
            summary("com.example.pro.yearly", revocationDate: now.addingTimeInterval(-60))
        )

        let holding = await service.holding
        #expect(!holding.hasActiveSubscription)
        #expect(holding.latestExpiration == nil)
        #expect(storage.expiration == nil)
    }

    // MARK: - 新旧结论的先后

    /// 迟到的旧校准不得覆盖刚落地的新购买。
    ///
    /// 校准在读取商店权益时挂起，期间一笔新交易落地并已提交；校准随后拿到
    /// 的旧快照必须被丢弃并重读，而不是把刚买到的权益抹掉。
    @Test func staleCalibrationDoesNotOverwriteNewerTransaction() async {
        let recorder = HoldingRecorder()
        let service = makeService(recorder: recorder)
        let counter = CallCounter()
        let purchase = summary("com.example.pro.monthly", expiration: now.addingTimeInterval(7200))

        await service.setCurrentEntitlementReader {
            let call = await counter.next()
            if call == 1 {
                // 校准开始时读到的旧快照：此时还没有任何权益。
                // 读取挂起期间新交易落地，旧快照已经过时。
                await service.applyTransaction(purchase)
                return []
            }
            return [purchase]
        }

        await service.calibrateFromCurrentEntitlements()

        let holding = await service.holding
        #expect(holding.activeSubscriptionProductIDs == ["com.example.pro.monthly"])
        #expect(holding.latestExpiration == now.addingTimeInterval(7200))

        let delivered = await recorder.holdings
        #expect(delivered.last?.activeSubscriptionProductIDs == ["com.example.pro.monthly"])
    }

    /// 校准把商店当前权益整体写进缓存与持久化。
    @Test func calibrationPersistsDerivedHolding() async {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage)
        let active = summary("com.example.pro.yearly", expiration: now.addingTimeInterval(3600))
        await service.setCurrentEntitlementReader { [active] }

        await service.calibrateFromCurrentEntitlements()

        #expect(storage.expiration == now.addingTimeInterval(3600))
        #expect(storage.lastCheckedAt != nil)
    }

    /// 非续订订阅按配置的商品期限推导到期时间。
    @Test func calibrationUsesConfiguredNonRenewingDuration() async {
        let storage = InMemoryStorage()
        let service = StoreKitService(
            configuration: StoreKitConfiguration(
                productIDs: [],
                entitlementStorage: storage,
                nonRenewingDurations: ["com.example.pro.day.7": 7 * 24 * 60 * 60]
            )
        ) { _ in }

        let eightDaysAgo = now.addingTimeInterval(-8 * 24 * 60 * 60)
        let pass = StoreKitTransactionSummary(
            productID: "com.example.pro.day.7",
            productType: .nonRenewable,
            expirationDate: nil,
            purchaseDate: eightDaysAgo
        )
        await service.setCurrentEntitlementReader { [pass] }

        await service.calibrateFromCurrentEntitlements()

        let holding = await service.holding
        #expect(!holding.hasActiveSubscription)
        #expect(storage.expiration == nil)
    }
}
