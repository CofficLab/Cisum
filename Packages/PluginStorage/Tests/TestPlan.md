# TestPlan — PluginStorage

## 包概述

存储插件：存储位置选择、迁移、导入导出与扫描。

公开类型:
- `StorageProvider`
- `StoragePlugin`
- `StoragePluginInfo`
- `StorageSettingView`

### README 中的测试说明（摘自 `README.md`）

- **Test files:**
  - `Tests/StoragePluginTests.swift` — a large suite covering storage info, file listing, file size/status, migration, and settings behavior.
  - `Tests/MigrationJournalTests.swift` — 13 tests covering rollback on failure/cancel/verification failure, commit/rollback of a verified migration, crash recovery (rollback uncommitted, finalize committed), journal truncation tolerance, and inventory accounting.
- **Key scenarios tested:**
  - Plugin info metadata; `FileItem` directory-read failures.
  - File list generation only applies the latest visible-items update (generation guard), refreshes the cache on re-expansion, and tracks repository URL changes.
  - Expand-button accessibility label; file-info cells only apply results for the current file (including symlinked files, and correctly rejecting results across distinct dangling symlinks).
  - File-size policy reads Foundation number attributes, clamps negatives, streams directory sizes, and reads single-file sizes.
  - File status reports missing local files, clamps download percent text, and ignores local directories/hidden files during scans.
  - Repository info only opens existing local paths; storage settings clear the displayed selection after reset and sync the target after external location changes.
  - Migration progress only applies the current generation, normalizes invalid values, preserves download state on failure, completes only after source files leave, ignores unknown files, and disables interactive dismissal only while running.
  - Journaled migration restores the source on failure, cancellation, or verification mismatch; keeps the journal until the location is committed; restores symlinks as links; and recovers or finalizes interrupted migrations on launch.
- **Running tests:**
  ```bash
  cd /Users/angel/Code/Coffic/Cisum/Packages/PluginStorage
  swift test
  ```
- Tests are extensive and focus on the pure, deterministic policies (generation guards, size parsing, symlink handling, migration messaging) as well as real file-system migrations in temporary directories.

## 测试用例清单

下表由 `Tests/` 下的真实 `@Test` 声明自动生成，方法名与代码一一对应。

| ID | 类别 | 描述 | 优先级 | 状态 | 测试文件 | 测试方法 |
|----|------|------|--------|------|----------|----------|
| 1 | 行为 | Onboarding gate opens only after storage choice is committed | P0 | ✅ 已覆盖 | `OnboardingStorageGateTests.swift` | `onboardingGateOpensOnlyAfterStorageChoiceIsCommitted` |
| 2 | 行为 | Committing unavailable iCloud keeps onboarding gate closed | P1 | ✅ 已覆盖 | `OnboardingStorageGateTests.swift` | `committingUnavailableICloudKeepsOnboardingGateClosed` |
| 3 | 插件 | Storage plugin info is exposed | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storagePluginInfoIsExposed` |
| 4 | 持久化 | Storage provider persists location to its own data directory | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageProviderPersistsLocationToItsOwnDataDirectory` |
| 4a | 迁移 | #137 3.x 偏好键一次性落盘为新配置 | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `legacyUserDefaultsLocationSeedsConfigurationOnce` |
| 4b | 迁移 | #137 已有 JSON 配置优先于旧偏好键 | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `persistedConfigurationWinsOverLegacyUserDefaultsKey` |
| 4c | 迁移 | #137 非法旧值丢弃而非落盘 | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `invalidLegacyLocationIsDiscardedInsteadOfSeeded` |
| 5 | 持久化 | Storage location survives provider recreation | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageLocationSurvivesProviderRecreation` |
| 6 | 行为 | Storage provider exposes Lumi contract over the same root | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageProviderExposesLumiContractOverTheSameRoot` |
| 7 | 插件 | Storage plugin registers one instance under both contracts | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storagePluginRegistersOneInstanceUnderBothContracts` |
| 8 | 行为 | File item reports directory read failures | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileItemReportsDirectoryReadFailures` |
| 9 | 行为 | File list only applies latest visible items update | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileListOnlyAppliesLatestVisibleItemsUpdate` |
| 10 | 缓存 | File list refreshes directory cache when expanded again | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileListRefreshesDirectoryCacheWhenExpandedAgain` |
| 11 | 状态 | File list root state tracks changed repository URL | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileListRootStateTracksChangedRepositoryURL` |
| 12 | 状态 | File expand button accessibility label matches state | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileExpandButtonAccessibilityLabelMatchesState` |
| 13 | 行为 | File info cells only apply current URL results | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileInfoCellsOnlyApplyCurrentURLResults` |
| 14 | 行为 | File info cells apply symlinked current URL results | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileInfoCellsApplySymlinkedCurrentURLResults` |
| 15 | 行为 | File info cells do not apply results across distinct dangling symlinks | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileInfoCellsDoNotApplyResultsAcrossDistinctDanglingSymlinks` |
| 16 | 策略 | File size read policy reads Foundation number attributes | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileSizeReadPolicyReadsFoundationNumberAttributes` |
| 17 | 策略 | File size read policy normalizes negative attributes | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileSizeReadPolicyNormalizesNegativeAttributes` |
| 18 | 行为 | File size calculation streams directory files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileSizeCalculationStreamsDirectoryFiles` |
| 19 | 行为 | File size calculation reads single file size | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileSizeCalculationReadsSingleFileSize` |
| 20 | 行为 | File status reports missing local files | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileStatusReportsMissingLocalFiles` |
| 21 | 行为 | File status download percent text is clamped | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileStatusDownloadPercentTextIsClamped` |
| 22 | 行为 | File status directory scan ignores local directories and hidden files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `fileStatusDirectoryScanIgnoresLocalDirectoriesAndHiddenFiles` |
| 23 | 行为 | Repository info only opens existing local paths | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `repositoryInfoOnlyOpensExistingLocalPaths` |
| 24 | 视图 | Repository info open entry follows platform capability | P2 | ✅ 已覆盖 | `StoragePluginTests.swift` | `repositoryInfoOpenEntryFollowsPlatformCapability` |
| 25 | 视图 | Storage setting open repository entry follows platform capability | P2 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageSettingOpenRepositoryEntryFollowsPlatformCapability` |
| 26 | 行为 | Direct storage switch says where old files remain | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `directStorageSwitchUsesAccurateCompletionMessage` |
| 26b | 行为 | #136 有可迁移数据时保数据的动作做主按钮 | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `dataPreservingActionIsPrimaryWhenExistingDataCanMigrate` |
| 27 | 迁移 | #136 警告文案如实说明 Use Directly 的后果 | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationWarningTextUsesEnglishResourceKeys` | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationWarningTextUsesEnglishResourceKeys` |
| 28 | 迁移 | #134 失败弹层渲染恢复指引（已接入状态页） | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationErrorAlertUsesEnglishRecoveryGuidance` |
| 29 | 迁移 | Migration error alert includes cancellation recovery note | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationErrorAlertIncludesCancellationRecoveryNote` |
| 30 | 迁移 | Migration error alert falls back for blank errors | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationErrorAlertFallsBackForBlankErrors` |
| 30b | 迁移 | #134 失败时确认设置未被改动 | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `failedMigrationGuidanceConfirmsSettingWasNotChanged` |
| 31 | 行为 | Storage settings clears displayed selection after reset | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageSettingsClearsDisplayedSelectionAfterReset` |
| 32 | 行为 | Storage settings syncs target after external location change | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageSettingsSyncsTargetAfterExternalLocationChange` |
| 33 | 迁移 | Migration progress only applies current generation updates | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationProgressOnlyAppliesCurrentGenerationUpdates` |
| 34 | 归一化 | Migration progress normalizes invalid values | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationProgressNormalizesInvalidValues` |
| 35 | 状态 | Migration status update preserves download state on failure | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationStatusUpdatePreservesDownloadStateOnFailure` |
| 36 | 迁移 | Migration status update completes only after source file leaves | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationStatusUpdateCompletesOnlyAfterSourceFileLeaves` |
| 37 | 迁移 | Migration status update ignores unknown files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationStatusUpdateIgnoresUnknownFiles` |
| 38 | 迁移 | Migration sheet only disables dismiss while running | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationSheetOnlyDisablesDismissWhileRunning` |
| 39 | 迁移 | Missing source storage does not attempt migration | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `missingSourceStorageDoesNotAttemptMigration` |
| 40 | 迁移 | Migration action requires existing source storage | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationActionRequiresExistingSourceStorage` |
| 41 | 迁移 | Migration uses displayed source and target roots | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationUsesDisplayedSourceAndTargetRoots` |
| 42 | 迁移 | Migration root resolution reports missing displayed roots | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationRootResolutionReportsMissingDisplayedRoots` |
| 43 | 迁移 | Migration preview skips .DS_Store like migration manager | P2 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationPreviewSkipsDSStoreLikeMigrationManager` |
| 44 | 迁移 | Migration moves contents but keeps source root | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationMovesContentsButKeepsSourceRoot` |
| 45 | 迁移 | Migration rejects target inside source root before moving files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationRejectsTargetInsideSourceRootBeforeMovingFiles` |
| 46 | 迁移 | Migration treats root source as containing target | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationTreatsRootSourceAsContainingTarget` |
| 47 | 迁移 | Migration treats symlinked target root as same source | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationTreatsSymlinkedTargetRootAsSameSource` |
| 48 | 迁移 | Migration rejects target inside source through symlink | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationRejectsTargetInsideSourceThroughSymlink` |
| 49 | 迁移 | Migration reports local availability before moving files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationReportsLocalAvailabilityBeforeMovingFiles` |
| 50 | 迁移 | Migration reports local availability for visible folder descendants | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationReportsLocalAvailabilityForVisibleFolderDescendants` |
| 51 | 迁移 | Migration renames conflicting target files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationRenamesConflictingTargetFiles` |
| 52 | 迁移 | Migration renames when target has dangling symlink | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationRenamesWhenTargetHasDanglingSymlink` |
| 53 | 迁移 | Migration copies symlinked files as standalone files | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationCopiesSymlinkedFilesAsStandaloneFiles` |
| 54 | 迁移 | Migration reports completion only after move finishes | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationReportsCompletionOnlyAfterMoveFinishes` |
| 55 | 迁移 | Empty migration reports complete progress | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `emptyMigrationReportsCompleteProgress` |
| 56 | 迁移 | Migration cancellation stops before moving files | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationCancellationStopsBeforeMovingFiles` |
| 57 | 迁移 | Migration cancellation keeps preexisting empty target directory | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationCancellationKeepsPreexistingEmptyTargetDirectory` |
| 58 | 迁移 | Migration cancellation requested from progress stops before moving current file | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationCancellationRequestedFromProgressStopsBeforeMovingCurrentFile` |
| 59 | 观察者 | Storage observer performs initial sync | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageObserverPerformsInitialSync` |
| 60 | 视图模型 | Storage observer forwards location change to view model | P2 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageObserverForwardsLocationChangeToViewModel` |
| 61 | 视图模型 | Storage observer cancel stops view model updates | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageObserverCancelStopsViewModelUpdates` |
| 62 | 插件 | Plugin data directory resolves under database root and creates | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `pluginDataDirectoryResolvesUnderDatabaseRootAndCreates` |
| 63 | 插件 | Plugin data directory keeps per plugin subdirectories | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `pluginDataDirectoryKeepsPerPluginSubdirectories` |
| 64 | 插件 | Plugin data directory path resolves without creating directory | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `pluginDataDirectoryPathResolvesWithoutCreatingDirectory` |
| 65 | 插件 | Legacy directory is migrated when target directory is not yet created | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `legacyDirectoryIsMigratedWhenTargetDirectoryIsNotYetCreated` |
| 66 | 视图模型 | Storage plugin binds preexisting settings view model when provider becomes available | P2 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storagePluginBindsPreexistingSettingsViewModelWhenProviderBecomesAvailable` |
| 67 | 迁移 | Migration merges into existing repository directory | P0 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationMergesIntoExistingRepositoryDirectory` |
| 68 | 迁移 | Migration merges nested directories and renames conflicting files | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `migrationMergesNestedDirectoriesAndRenamesConflictingFiles` |
| 69 | 持久化 | Failed location write does not broadcast or persist | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `failedLocationWriteDoesNotBroadcastOrPersist` |
| 70 | 持久化 | Failed location reset propagates and keeps configuration on disk | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `failedLocationResetPropagatesAndKeepsConfigurationOnDisk` |
| 71 | 持久化 | Storage provider broadcasts availability on iCloud identity change | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageProviderBroadcastsAvailabilityOnICloudIdentityChange` |
| 72 | 持久化 | Storage provider broadcasts availability on CloudKit account change | P1 | ✅ 已覆盖 | `StoragePluginTests.swift` | `storageProviderBroadcastsAvailabilityOnCloudKitAccountChange` |
| 73 | 适配器 | Exposes current storage location | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `exposesCurrentLocation` |
| 74 | 适配器 | Exposes storage root | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `exposesStorageRoot` |
| 75 | 适配器 | Missing provider degrades to no storage location | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `missingProviderDegradesGracefully` |
| 76 | 适配器 | Missing provider makes writes a safe no-op | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `missingProviderIgnoresWrite` |
| 77 | 适配器 | Persistence failure propagates to the caller | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `persistenceFailurePropagates` |
| 78 | 适配器 | Resolves storage root per location | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `resolvesRootForLocation` |
| 79 | 适配器 | iCloud root is nil when unavailable | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `icloudRootIsNilWhenUnavailable` |
| 80 | 适配器 | Writes are forwarded to the provider | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `forwardsWrite` |
| 81 | 适配器 | Location change events are forwarded | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `forwardsLocationChange` |
| 82 | 适配器 | Availability change events are forwarded | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `forwardsAvailabilityChange` |
| 83 | 适配器 | Subscription is registered on the provider | P0 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `subscriptionReachesProvider` |
| 84 | 适配器 | Missing provider returns a safely cancellable handle | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `missingProviderReturnsCancellableHandle` |
| 85 | 视图模型 | Reads current state on init | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `readsStateOnInit` |
| 86 | 视图模型 | State is empty without a capability | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `degradesWithoutCapability` |
| 87 | 视图模型 | Rebinding after provider change refreshes state | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `rebindingRefreshesState` |
| 88 | 视图模型 | Switching location writes through the capability | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `settingLocationForwardsWrite` |
| 89 | 视图模型 | Provider change notification refreshes state | P1 | ✅ 已覆盖 | `StorageSettingsCapabilityTests.swift` | `providerChangeRefreshesState` |
| 90 | 迁移 | Failed move rolls back already moved items | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `failedMoveRollsBackAlreadyMovedItems` |
| 91 | 迁移 | Cancellation after partial moves restores source | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `cancellationAfterPartialMovesRestoresSource` |
| 92 | 迁移 | Verification failure rolls back and throws | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `verificationFailureRollsBackAndThrows` |
| 93 | 迁移 | Journal write-ahead does not disturb source when move fails before touching files | P1 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `journalWriteAheadDoesNotDisturbSourceWhenMoveFailsBeforeTouchingFiles` |
| 94 | 迁移 | Rollback recreates emptied merge directories | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `rollbackRecreatesEmptiedMergeDirectories` |
| 95 | 迁移 | Verified journal is kept until commit then deleted | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `verifiedJournalIsKeptUntilCommitThenDeleted` |
| 96 | 迁移 | Rollback migration restores files after failed commit | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `rollbackMigrationRestoresFilesAfterFailedCommit` |
| 97 | 迁移 | Rollback restores symlinked files as links | P1 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `rollbackRestoresSymlinkedFilesAsLinks` |
| 98 | 迁移 | Crash recovery rolls back uncommitted migration | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `crashRecoveryRollsBackUncommittedMigration` |
| 99 | 迁移 | Crash recovery finalizes committed migration without rolling back | P0 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `crashRecoveryFinalizesCommittedMigrationWithoutRollingBack` |
| 100 | 迁移 | Recovery is a no-op without a journal | P1 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `recoveryIsNoOpWithoutJournal` |
| 101 | 迁移 | Journal store ignores truncated trailing line | P1 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `journalStoreIgnoresTruncatedTrailingLine` |
| 102 | 迁移 | Inventory counts files, bytes, and resolves symlinks | P1 | ✅ 已覆盖 | `MigrationJournalTests.swift` | `inventoryCountsFilesBytesAndResolvesSymlinks` |

## 覆盖率统计

- P0: 58 / 58 ✅
- P1: 39 / 39 ✅
- P2: 5 / 5 ✅

**总计: 107 / 107**（本包 `Tests/` 中已声明的 `@Test` 全部登记）

## 测试文件

- `OnboardingStorageGateTests.swift` — 2 条用例
- `StoragePluginTests.swift` — 70 条用例
- `MigrationJournalTests.swift` — 13 条用例
- `StorageSettingsCapabilityTests.swift` — 17 条用例

## 迁移语义（#148）

迁移现在是「日志先行 + 原子提交」的两阶段流程，测试覆盖以下不变量：

- **可见性**：任何时刻，当前存储位置指向的目录都是完整仓库。
- **可恢复性**：失败、取消、崩溃、断电后，下次启动按日志恢复到确定状态。
- **单一线程化点**：`storage.setStorageLocation(target)` 是唯一提交点；提交失败即回滚。
- 取消与失败都会回滚已搬走的文件（含合并目录中被删空的源子目录、符号链接本身）。
- 目标端空目录清理仅针对本次创建且仍为空的根目录；已提交的迁移不再回滚。

## 优先级说明

- **P0**: 主路径行为（状态推导、事件翻译、核心策略判定）
- **P1**: 边界与退化（Provider 缺失、取消、失效、并发、竞态）
- **P2**: 视图 / 布局 / 系统集成相关，依赖真实窗口或系统环境

## 跨平台说明

- 测试以 `swift test`（macOS 主机）运行为基准
- 平台判定通过注入 `isMacOS` 一类参数在单测内同时覆盖 iOS / macOS 两条分支
- 视图层端到端行为需在 iOS 模拟器或真机验证，不在单测清单内

## 测试执行

```bash
cd Packages/PluginStorage
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例,再写实现
2. **Bug 修复** → 追加回归用例,标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan,标记 ✅ 并填写测试方法名
