# TestPlan — PluginBookStatus

## 包概述

有声书状态插件：在有声书场景下，通过控制区 `ControlLoadingSlot` 承载两件事：
- iCloud 载入横幅（名称 + 进度 + 取消/重试），替代裸百分比；
- 「继续收听」卡（上次播放的书、净化章节名、进度与位置，一键续播）。

载入横幅优先于继续收听卡；继续收听卡在播放/载入期间隐藏，让位给进度条。

核心组件:
- `BookStatusPlugin` — `AsyncSuperPlugin`，装配能力、两个 ViewModel、Observer 与插槽
- `BookLoadingPlaybackCapability(Adapter)` — 收窄的播放能力（状态 / 资源 / 取消 / 重试 / 按位置播放）
- `BookLoadingSceneCapability(Adapter)` — 收窄的只读场景能力
- `BookLoadingLibraryCapability(Adapter)` — 收窄的书籍库能力（书单 / 封面 / 播放状态 / 偏好 / 事件）
- `BookLoadingSubjectResolver` — 章节路径 → 书名 + 章节位置（与播放侧一致的自然排序）
- `BookLoadingViewModel` — 场景 + 播放状态 → `BannerMode`；资源切换后补全主语
- `BookContinuePolicy` / `BookContinueVisibilityPolicy` — 摘要构建、书籍匹配、可见性策略
- `BookContinueViewModel` — 摘要加载、续播、事件响应
- `BookStatusObserver` — 初始快照同步与后续场景/播放/书库事件转发
- `BookLoadingBanner` / `BookContinueCard` / `BookStatusSlotView` — 插槽内容与无障碍标识

## 测试用例清单

| ID | 类别 | 描述 | 优先级 | 状态 | 测试文件 | 测试方法 |
|----|------|------|--------|------|----------|----------|
| 1 | 模型 | 下载百分比夹取到 0…1，0 渲染不确定态 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `downloadingModeCarriesClampedProgress` |
| 2 | 模型 | 只有 iCloud 载入失败才显示失败态 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `onlyICloudFailureBecomesVisible` |
| 3 | 模型 | 横幅仅在有声书场景可见 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `sceneGatesBannerToAudiobooks` |
| 4 | 模型 | 无书籍库数据时标题退回文件名 stem，且只保留章节名 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `subjectFallsBackToFileStemWithoutLibraryData` |
| 5 | 视图模型 | 场景与播放事件驱动模式切换，离开场景不取消载入 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `viewModelFollowsSceneAndPlaybackChanges` |
| 6 | 视图模型 | 取消立即转发，重试异步转发到播放能力 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `viewModelForwardsCancelAndRetry` |
| 7 | 视图 | 隐藏/有进度/不确定/失败四种模式均可构建 body | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `bannerBodyBuildsForEveryMode` |
| 8 | 插件 | 插槽激活态跟随横幅模式，禁用/启用/关闭正确装卸监听 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `pluginActivatesSlotOnlyForAudiobookLoading` |
| 9 | 插件 | 无控制区 Provider 时静默休眠且可安全关闭 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `pluginStaysDormantWithoutControlProvider` |
| 10 | 插件 | 注册阶段注入「关于」与「说明书」文档条目，且两者视图不同 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `onRegisterPublishesAboutAndManualDocsEntries` |
| 11 | 模型 | 章节路径解析出书名与章节位置（递归枚举 + 相对路径自然排序） | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `resolverNamesBookAndChapterPosition` |
| 12 | 模型 | 书籍库无该书记录时退回父目录推断，仍给出章节位置 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `resolverFallsBackToParentWhenLibraryHasNoRecord` |
| 13 | 模型 | 顶层单文件识别为整本书，不输出章节位置 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `resolverTreatsTopLevelFileAsWholeBook` |
| 14 | 模型 | 缺少可播扩展名口径时不做目录猜测，只保留章节名 | P1 | ✅ 已覆盖 | `BookStatusTests.swift` | `resolverKeepsChapterTitleWithoutLibraryContext` |
| 15 | 视图模型 | 资源变化后从书籍库补全书名与「第 n 章 / 共 m 章」 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `viewModelResolvesBookContextFromLibrary` |
| 16 | 插件 | 插槽在继续收听卡可见时激活，播放/切场景/载入态切换正确 | P0 | ✅ 已覆盖 | `BookStatusTests.swift` | `pluginActivatesSlotForContinueCardAndLoading` |
| 17 | 模型 | 摘要包含书名、章节位置、净化章节名、占比与时间 | P0 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `buildsSummaryWithStateAndIndex` |
| 18 | 模型 | 无播放状态时回退到偏好时间与第一章 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `fallsBackToPreferredTimeWithoutState` |
| 19 | 模型 | 章节列表为空时不生成摘要 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `summaryNilWhenChildrenMissing` |
| 20 | 模型 | 单集书不显示占比与集数前缀 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `chapterLabelWithoutIndexWhenSingleChild` |
| 21 | 模型 | 书籍匹配优先精确命中，缺失返回 nil | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `matchedBookPrefersExactMatch` |
| 22 | 模型 | 可见性要求有声书场景、有摘要且非播放/载入状态 | P0 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `visibilityRequiresAudiobooksSceneAndNonPlayingState` |
| 23 | 视图模型 | 从跨设备偏好加载并生成继续收听摘要 | P0 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `viewModelBuildsSummaryFromPreference` |
| 24 | 视图模型 | 无偏好时摘要为空，偏好出现后重载生成 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `viewModelClearsSummaryWithoutPreference` |
| 25 | 视图模型 | 偏好书籍不在库内时清空摘要 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `viewModelDropsSummaryForMissingBook` |
| 26 | 视图模型 | 可见性跟随场景与播放状态切换 | P0 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `visibilityFollowsSceneAndPlaybackState` |
| 27 | 视图模型 | 点按续播使用存档章节与存档时间 | P0 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `continueTapResumesSavedChapterAtSavedTime` |
| 28 | 视图模型 | 无存档状态时续播回退到第一章且不带起始时间 | P1 | ✅ 已覆盖 | `BookContinuePolicyTests.swift` | `continueTapFallsBackToFirstChapterWithoutState` |

## 覆盖率统计

- P0: 12 / 12 ✅
- P1: 16 / 16 ✅
- P2: 0 / 0

**总计: 28 / 28**（本包 `Tests/` 中已声明的 `@Test` 全部登记）

## 优先级说明

- **P0**: 场景门控、模式推导、插槽激活与生命周期、取消/重试转发、书名与章节位置解析、继续收听可见性与续播
- **P1**: 命名、视图可构建性、Provider 缺席时的退化、摘要边界
- **P2**: 真实窗口内的布局与动画（未在单测覆盖）

## 跨平台说明

- 单测以 macOS 主机 `swift test` 为基准；视图层像素/布局未在本包断言
- 横幅与继续收听卡共用控制区插槽高度，切换内容不改变控制区高度
- 紧凑插槽（< 70pt）横幅收紧内边距与行距、取消入口并入标题行；
  < 78pt 收起底部说明行，但书名/章节位置始终保留。继续收听卡为紧凑单行布局
- 真实窗口行为由 `CisumUITests/CisumAudiobooksICloudBannerUITests` 覆盖

## 测试执行

```bash
cd Packages/PluginBookStatus
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
