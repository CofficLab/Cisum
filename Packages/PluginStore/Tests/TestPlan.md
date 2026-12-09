# TestPlan — PluginStore

## 包概述

商店插件：内购/订阅的购买面板与设置页、交易更新通知、订阅权益 Provider（供仓库容量规则等消费方经内核解析）。

公开类型:
- `StorePlugin`
- `StoreSetting`
- `StoreEntitlementProvider` / `StorePurchasePresentingProvider`

## 测试用例清单

下表由 `Tests/` 下的真实 `@Test` 声明生成，方法名与代码一一对应。

| ID | 类别 | 描述 | 优先级 | 状态 | 测试文件 | 测试方法 |
|----|------|------|--------|------|----------|----------|
| 1 | 元数据 | 插件元数据与免费档判定导出稳定 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeInfoExportsMetadata` |
| 2 | 商品表 | Cisum 在售的两个自动续期订阅映射到 Pro | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `cisumSubscriptionProductAliasesGrantProTier` |
| 3 | 商品表 | 每个授予 Pro 的商品都出现在购买面板可渲染的订阅组里，且不声明通行证（#146 回归） | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `everyProProductIsReachableFromThePurchaseSurface` |
| 4 | 商品表 | 未经上架的历史订阅别名不在商品表里（回归） | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `unshippedSubscriptionAliasesAreNotInCatalog` |
| 5 | 订阅状态 | subscribed 状态选中当前订阅 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `activeSubscribedStatusSelectsCurrentSubscription` |
| 6 | 订阅状态 | expired 状态被忽略 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `expiredSubscriptionStatusIsIgnored` |
| 7 | 状态机 | 商品列表在 loading/error/empty/content 间正确切换 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `productListShowsLoadingErrorEmptyAndContentStates` |
| 8 | 状态机 | 商品列表只应用最新一次加载结果 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `productListOnlyAppliesLatestLoadResult` |
| 9 | 展示 | 订阅数量文案仅在单个选项时用单数 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `productListUsesSingularSubscriptionCountOnlyForOneOption` |
| 10 | 状态机 | 设置页只应用最新一次权益查询结果 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeSettingOnlyAppliesLatestPurchaseInfoResult` |
| 11 | 无障碍 | 设置页图标按钮具备可读标签 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeSettingIconButtonsExposeReadableLabels` |
| 12 | 无障碍 | 购买面板关闭按钮具备可读标签 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeSheetCloseButtonExposesReadableLabel` |
| 13 | 文案 | `StoreError` 使用用户可读描述 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeErrorsUseUserReadableDescriptions` |
| 14 | 服务 | 交易监听只启动一次 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `transactionListenerStartsOnlyOnce` |
| 15 | 通知 | 交易更新广播携带 productID | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseUpdatePostsStoreTransactionNotification` |
| 16 | 插件 | 插件装配设置入口并复用同一 ViewModel | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `storePluginAssemblesAndTearsDownState` |
| 17 | 观察者 | `StoreObserver.cancel()` 幂等，取消后不崩溃 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeObserverCancelsTokensIdempotently` |
| 18 | 视图模型 | ViewModel 初始为免费展示状态 | P2 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeViewModelStartsWithFreePresentation` |
| 19 | 权益快照 | 临近到期的时刻仍视为有效（容差） | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseInfoTreatsNearFutureExpiryAsStillActive` |
| 20 | 权益快照 | 过去到期视为过期，不再授予 Pro | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseInfoTreatsPastExpiryAsExpired` |
| 21 | 权益快照 | `expiresAt` 为 nil 视为过期，避免无期限豁免 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseInfoWithNilExpiryIsTreatedAsExpired` |
| 22 | 权益快照 | 未过期的 Pro/Ultimate 保留原档位与 active 文案 | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseInfoKeepsTierForUnexpiredHigherTiers` |
| 23 | 权益快照 | 免费档无论如何不授予 Pro | P0 | ✅ 已覆盖 | `StorePluginTests.swift` | `purchaseInfoNeverGrantsProWhenTierIsFree` |
| 24 | 档位 | 档位排序与显示名稳定 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `subscriptionTierOrderingAndDisplayNames` |
| 25 | 视图模型 | 订阅状态描述覆盖 active/expired/free 三种互斥状态 | P1 | ✅ 已覆盖 | `StorePluginTests.swift` | `storeStatusDescriptionCoversActiveExpiredAndFree` |
| 26 | 权益 Provider | 每次访问都直接读快照，不缓存副本 | P0 | ✅ 已覆盖 | `StoreEntitlementProviderTests.swift` | `entitlementProviderReadsSnapshotOnEveryAccess` |
| 27 | 权益 Provider | 过期快照派生的档位是免费档 | P0 | ✅ 已覆盖 | `StoreEntitlementProviderTests.swift` | `entitlementProviderTreatsExpiredSnapshotAsFree` |
| 28 | 权益 Provider | 交易更新且等级变化时派发一次，等级未变不重复派发 | P0 | ✅ 已覆盖 | `StoreEntitlementProviderTests.swift` | `entitlementProviderPublishesTierChangeOnTransactionUpdate` |
| 29 | 权益 Provider | 取消观察后不再收到事件 | P1 | ✅ 已覆盖 | `StoreEntitlementProviderTests.swift` | `entitlementProviderStopsPublishingAfterCancel` |
| 30 | 权益 Provider | 构造时已是 Pro 不把初始等级当作变化派发 | P1 | ✅ 已覆盖 | `StoreEntitlementProviderTests.swift` | `entitlementProviderDoesNotPublishInitialTierAsChange` |
| 31 | 恢复购买 | #124 没有任何权益时不报恢复成功（sync 不抛错 ≠ 成功） | P0 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `emptyEntitlementsAreNotASuccess` |
| 32 | 恢复购买 | 已验证且未撤销的权益视为恢复成功 | P0 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `verifiedActiveEntitlementIsRestored` |
| 33 | 恢复购买 | 被撤销的权益不算恢复成功 | P0 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `revokedEntitlementIsNotRestored` |
| 34 | 恢复购买 | 未通过验证的交易不算恢复成功 | P1 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `unverifiedEntitlementIsNotRestored` |
| 35 | 恢复购买 | 多笔权益中只要有一笔有效就算恢复成功 | P1 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `anyActiveEntitlementIsEnough` |
| 36 | 恢复购买 | 全部撤销或全部未验证时仍不报成功 | P1 | ✅ 已覆盖 | `RestoreEntitlementPolicyTests.swift` | `allInactiveEntitlementsAreNotRestored` |

## 覆盖率统计

- P0: 21 / 21 ✅
- P1: 14 / 14 ✅
- P2: 1 / 1 ✅

**总计: 36 / 36**（本包 `Tests/` 中已声明的 `@Test` 全部登记）

## 测试文件

- `StorePluginTests.swift` — 25 条用例
- `StoreEntitlementProviderTests.swift` — 5 条用例
- `RestoreEntitlementPolicyTests.swift` — 6 条用例

## 优先级说明

- **P0**: 商品表一致性、购买面板可达性、状态推导、事件翻译、核心策略判定
- **P1**: 边界与退化（Provider 缺失、取消、失效、竞态）、文案与无障碍
- **P2**: 视图 / 布局 / 系统集成相关，依赖真实窗口或系统环境

## 跨平台说明

- 测试以 `swift test`（macOS 主机）运行为基准
- 平台判定通过注入 `isMacOS` 一类参数在单测内同时覆盖 iOS / macOS 两条分支
- 视图层端到端行为需在 iOS 模拟器或真机验证，不在单测清单内

## 测试执行

```bash
cd Packages/PluginStore
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
