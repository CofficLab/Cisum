import Foundation
import ProviderStore

// MARK: - Cisum Store Catalog

/// Cisum 的商品表：商品 ID → 订阅档位。
///
/// ## 为什么商品表留在 App 侧
///
/// 商品 ID 是 Cisum 商店后台的配置，不属于共享层。共享层（`ProviderStore`
/// 契约 + `KitStoreKit` 机制）只定义**映射的形状**（`StoreProductCatalog`），
/// 由本类型提供具体取值。
///
/// ## 为什么这里是唯一真值源
///
/// 商品 ID 集合历史上散落两处（`StoreConfig` 与 `.storekit`），各自漂移。
/// 漂移的后果不是「配置不好看」，而是**付费链路静默断裂**：
///
/// - 商品在 `.storekit` 里但不在 `productTier` 里 → `tier(for:)` 返回 `.none`
///   → 权益判定直接跳过 → **用户付了钱，权益没到账**；
/// - 商品在 `productTier` 里但线上没有 → `Product.products(for:)` 请求失败
///   → 购买面板加载不出来。
///
/// 因此这里只保留**一份** ID 集合，并用测试守住它与 `.storekit` 配置一致。
public struct CisumStoreCatalog: StoreProductCatalog {
    /// 商品 ID → 订阅档位。
    ///
    /// - `.pro`：授予 Pro 权益（解除仓库容量限制等）。
    /// - `.none`：不授予任何等级。消耗品与非消耗品占位商品属于这一类——
    ///   它们不提供订阅权益，列出它们只是为了在配置里保留位置。
    public let productTiers: [String: StoreTier]

    /// 非续期商品 ID → 固定有效期（秒）。
    ///
    /// StoreKit 不保证给出非续期交易的 `expirationDate`，而期限是商品语义
    /// （7 天 / 1 个月 / 1 年各不相同）。不按商品登记，7 天的通行证就会按
    /// 默认期限放行成接近一年的 Pro。
    ///
    /// 目前为空：Cisum 在 App Store Connect 上没有任何非续期商品，#146。
    public let nonRenewingDurations: [String: TimeInterval]

    public init(
        productTiers: [String: StoreTier],
        nonRenewingDurations: [String: TimeInterval] = [:]
    ) {
        self.productTiers = productTiers
        self.nonRenewingDurations = nonRenewingDurations
    }

    /// 商品表本体：全量商品 ID 与档位映射。
    ///
    /// - `.pro`：授予 Pro 权益（解除仓库容量限制等）。
    /// - `.none`：不授予任何等级。消耗品与非消耗品占位商品属于这一类——
    ///   它们不提供订阅权益，列出它们只是为了在配置里保留位置。
    public static let shared = CisumStoreCatalog(
        productTiers: [
            // Consumables
            "consumable.fuel.octane87": .none,
            "consumable.fuel.octane89": .none,
            "consumable.fuel.octane91": .none,

            // Non-consumables
            "nonconsumable.car": .none,
            "nonconsumable.utilityvehicle": .none,
            "nonconsumable.racecar": .none,

            // Auto-renewable subscriptions — Cisum
            //
            // 这两个是 App Store Connect 上 Cisum（com.yueyi.cisum）真实在售的
            // 自动续期商品，也是购买面板应当展示的两档。
            //
            // 历史上这里还映射了 .pro.monthly / .pro.yearly / .pro.annual / .annual
            // 四个 ID，但它们从未在 App Store Connect 上架过。保留这些映射会让
            // 购买面板按 `allProductIds` 请求一批永远拿不到的商品，并把本地
            // mock 的档位数量推到 6 行，与生产的 2 行不一致。
            "com.yueyi.cisum.monthly": .pro,
            "com.yueyi.cisum.yearly": .pro,

            // 非续期通行证（.pro.day.7 / .pro.month.1 / .pro.year.1）已移除。
            //
            // 它们从未在 Cisum 的 App Store Connect 上创建过（2026-12-09
            // 实测只有两个自动续期订阅在售），购买面板的入口也只渲染自动
            // 续期订阅组，因此声明这些 ID 只会请求一批永远拿不到的商品。
            //
            // 快易知的同名商品属于另一个 App（bundle id 不同），Cisum 的
            // `currentEntitlements` 看不到跨 App 的交易；映射它们同样不会
            // 授予任何权益，故一并移除。
            //
            // 若将来确实要卖通行证：先在 App Store Connect 创建商品并上架，
            // 再恢复这里的映射、nonRenewingDurations 与购买面板的通行证区块。
        ]
    )
}
