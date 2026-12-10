# TestPlan — ProviderStoreKit

## 包概述

ProviderStoreKit 是 Cisum 的商店语义层：把共享的 `KitStoreKit` 机制（交易监听、权益校准、商品拉取、购买、恢复、验证）适配成 Cisum 的商品表与档位语义，并提供权益缓存（`UserDefaults`）与已购清单筛选。

本包不重复覆盖机制层——`KitStoreKit` 有独立单测；这里覆盖 **Cisum 侧** 的语义：商品表映射、权益推导、展示模型、持久化格式与订阅组状态查询。

核心组件：
- `CisumStoreCatalog` / `StoreConfig` — productID → tier 映射、全量 ID 与通行证期限
- `StoreService` — Cisum 适配（商品抓取、已购清单、订阅状态、校验）
- `StoreState` — 权益快照持久化与展示文案
- `StoreTier` / `StoreEntitlementSnapshot` — 档位与权益快照
- `ProductGroupsDTO` / `SubscriptionGroupDTO` / `ProductDTO` — 展示模型

## 测试用例清单

下表由 `Tests/` 下的真实 `@Test` 声明生成，方法名与代码一一对应（参数化用例按 1 条计）。

| ID | 类别 | 描述 | 优先级 | 状态 | 测试方法 |
|----|------|------|--------|------|----------|
| 1 | 商品表 | 商品表包含全部登记的商品 ID（6 个占位商品 + 2 个订阅） | P0 | ✅ 已覆盖 | `productConfigurationContainsMappedProductIDs` |
| 2 | 商品表 | 六个卖不出去的非续期通行证不再声明，期限表为空（#146 回归） | P0 | ✅ 已覆盖 | `unsellableNonRenewingPassesAreNotDeclared` |
| 3 | 商品表 | 订阅商品映射到 Pro，占位商品不授予任何等级 | P0 | ✅ 已覆盖 | `catalogMapsSubscriptionProductsToProTier` |
| 4 | 商品表 | 未经上架的历史订阅别名不授予权益（回归） | P1 | ✅ 已覆盖 | `unshippedSubscriptionAliasesGrantNoTier` |
| 5 | 商品表 | 未登记商品默认拒绝，而非默认放行 | P0 | ✅ 已覆盖 | `unknownProductGrantsNoTier` |
| 6 | 商品表 | 付费商品列表排除占位商品 | P1 | ✅ 已覆盖 | `subscriptionProductIdsExcludePlaceholders` |
| 7 | 权益推导 | 有 tier 映射的商品授予对应权益 | P0 | ✅ 已覆盖 | `mappedProductGrantsTier` |
| 8 | 权益推导 | 未映射商品不能延长付费权益，且与输入顺序无关（回归） | P0 | ✅ 已覆盖 | `unknownProductsCannotExtendPaidEntitlements` |
| 9 | 权益推导 | 过期订阅等价于免费档 | P0 | ✅ 已覆盖 | `expiredEntitlementIsTreatedAsFree` |
| 10 | 档位 | 档位有序；`isFree`/`isProOrHigher`/`isUltimateOrHigher` 判定稳定 | P0 | ✅ 已覆盖 | `tierOrderingAndFlagsAreStable` |
| 11 | 档位 | 档位按原始值 Codable 往返 | P1 | ✅ 已覆盖 | `tierRoundTripsThroughCodable` |
| 12 | 权益快照 | 三种档位的可选到期时间 Codable 往返；nil 到期不授予权益 | P0 | ✅ 已覆盖 | `entitlementSnapshotCodablePreservesOptionalExpiration` |
| 13 | 展示模型 | `ProductGroupsDTO` 展平订阅、按 id 查找分组、空分组返回空 | P1 | ✅ 已覆盖 | `productGroupsFlattenSubscriptionsAndFindGroups` |
| 14 | 展示模型 | 分类商品拆入 cars/subscriptions/nonRenewables/fuel，unknown 被丢弃 | P1 | ✅ 已覆盖 | `classifiedProductsAreSeparatedIntoStoreCategories` |
| 15 | 展示模型 | 订阅组按组 ID 聚合，组内按价格从低到高排序 | P1 | ✅ 已覆盖 | `subscriptionGroupsAggregateByGroupIDAndSortByPrice` |
| 16 | 持久化 | 权益缓存写入可读回、清除回免费档、损坏数据不当有效权益 | P0 | ✅ 已覆盖 | `storeStatePersistsAndClearsEntitlement` |
| 17 | 持久化 | 缓存访问器反映更新与过期，非法缓存一律回落 `.none` | P0 | ✅ 已覆盖 | `cachedAccessorsRejectInvalidCache` |
| 18 | 已购清单 | 有效期内的非续期商品算「已购」（以商店给出的到期时间为准） | P1 | ✅ 已覆盖 | `purchasedNonRenewableWithinValidityIsListed` |
| 19 | 已购清单 | 商店报告已过期的非续期商品不算「已购」 | P1 | ✅ 已覆盖 | `expiredNonRenewableIsNotListed` |
| 20 | 已购清单 | 已撤销（退款）的非续期商品不算「已购」 | P1 | ✅ 已覆盖 | `revokedNonRenewableIsNotListed` |
| 21 | 已购清单 | 商店里不存在的商品不进入已购清单 | P1 | ✅ 已覆盖 | `unknownNonRenewableProductIsNotListed` |
| 22 | 订阅状态 | 跳过 expired/revoked，处理重复商品、宽限期与扣款重试 | P0 | ✅ 已覆盖 | `subscriptionSelectionHandlesDuplicateProductsGraceAndBillingRetry` |
| 23 | 订阅状态 | 无状态时回退 `distantPast` 而非 `now`，避免误判为付费 | P1 | ✅ 已覆盖 | `computeExpirationDateFallsBackToDistantPastWithoutStatus` |
| 24 | 交易校验 | verified 结果原样返回，不篡改载荷 | P0 | ✅ 已覆盖 | `checkVerifiedUnwrapsVerifiedPayload` |
| 25 | 交易校验 | `checkVerified` 对任意可验签类型可用，唯一可构造分支必须成功解包 | P1 | ✅ 已覆盖 | `checkVerifiedOnlyExposesVerifiedBranchInUnitTests` |
| 26 | 元信息 | `StoreError` 文案保持用户可读 | P1 | ✅ 已覆盖 | `storeErrorMessagesRemainUserReadable` |
| 27 | 元信息 | `StorePluginInfo` 常量与通知名保持稳定 | P2 | ✅ 已覆盖 | `storeMetadataAndNotificationNamesRemainStable` |
| 28 | 元信息 | SwiftUI 辅助修饰符可用 | P2 | ✅ 已覆盖 | `storeViewHelpersRemainUsable` |
| 29 | 通知 | `postTransactionUpdated` 广播携带 productID | P1 | ✅ 已覆盖 | `transactionNotificationIncludesProductID` |
| 30 | 服务 | 交易监听只启动一次 | P0 | ✅ 已覆盖 | `storeTransactionListenerStartsOnlyOnce` |

### 未覆盖场景（依赖 StoreKit 运行环境）

- `fetchAllProducts` / `fetchAllSubscriptionGroups` 的真实抓取与分组（StoreKit Testing 或沙盒）
- `purchase(_:)` 购买流程、`inspectSubscriptionStatus`、`bootstrap` 交易监听（真实交易/沙盒）

## 覆盖率统计

- P0: 14 / 14 ✅
- P1: 14 / 14 ✅
- P2: 2 / 2 ✅

**总计: 30 / 30**（本包 `Tests/` 中已声明的 `@Test` 全部登记）

## 优先级说明

- **P0**: 商品表映射、权益推导、档位判定、持久化、校验与监听守卫
- **P1**: 展示模型、已购清单、订阅状态边界、元信息文案
- **P2**: 视图辅助、通知名稳定性

## 跨平台说明

- StoreKit 2 在 iOS 17+ / macOS 14+ 可用；visionOS 的购买需场景承载
- 权益缓存与档位判定为纯逻辑，跨平台一致
- 持久化测试使用独立 `UserDefaults` suite，不触碰开发者真实购买缓存

## 测试执行

```bash
cd Packages/ProviderStoreKit
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
