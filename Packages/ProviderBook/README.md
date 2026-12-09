# ProviderBook

Defines the audiobook-library contracts and data layer. The package ships **two products**:

- `ProviderBook` — the protocol/DTO/error surface (`BookProviding`, `BookDatabaseProviding`, `BookDTO`, `BookPluginError`, `BookPluginInfo`, `BookProvidingEvent`, `BookPlaybackStateDTO`).
- `ProviderBookData` — the concrete SwiftData model and repository layer (`BookModel`, `BookState`, `BookDB` actor, `BookRepo`, `BookCoverRepo`, `BookSettingRepo`, `BookPathContainment`, `BookConfig`).

## Functional Logic

- **Core responsibility**: abstract cross-plugin access to the audiobook library (read books, sync imported files, persist playback position, fetch covers) and house the SwiftData persistence layer.
- **Key protocols / types**:
  - `BookProviding` (`@MainActor`, `AnyObject`): `bookDisk: URL?`, `isAvailable: Bool`, `totalCount() async -> Int`, `addObserver(_:)` returning `BookProvidingObserverHandle`.
  - `BookDatabaseProviding: BookProviding`: adds `databaseRoot: URL`, `repositoryOpenErrorDescription: String?` (non-nil when the SwiftData container failed to open, so callers show "library cannot be opened" instead of empty-library guidance), `books(reason:) async -> [BookDTO]`, `syncImportedItems(_:)`, `coverData(for:) async -> Data?`, `playbackState(for:) async -> BookPlaybackStateDTO?`, `savePlaybackState(for:currentURL:time:)`, `currentBookURL()`, `currentBookTime()`, `storeCurrentBookURL(_:)`, `storeCurrentBookTime(_:)`.
  - `BookSchemaV1` / `BookMigrationPlan`: version the `books.db` schema via `Schema(versionedSchema:)` so a future `@Model` change goes through an explicit migration stage instead of silently failing to open; legacy unversioned stores adopt v1 as-is (covered by `BookSchemaCompatibilityTests`).
  - Events (`BookProvidingEvent`): `.librarySyncing`, `.librarySynced`, `.libraryChanged(totalCount:)`, `.libraryDeleted(urls:)`, `.playbackStateChanged(url:)`, `.storageLocationChanged`.
  - `BookDTO`: `Sendable`/`Equatable` value type (`url`, `bookTitle`, `childCount`, `isCollection`, `order`; equality by URL).
  - `BookModel` (`@Model`) / `BookState` (`@Model`): SwiftData records with parent/child relationships, cover data, and per-book playback position; several `FetchDescriptor` helpers.
  - `BookDB`: `ModelActor` serializing SwiftData reads/writes — full/incremental disk sync, deletes, next/previous navigation, playback-state persistence.
  - `BookRepo`: `@MainActor` repository that monitors the library directory (with debounce + initial-sync waiters), filters displayable items off the main actor, and exposes `getAll(reason:)`, `find(_:)`, `getCover(for:thumbnailSize:)`.
  - `BookCoverRepo`: recursive cover search with a lock-protected in-flight cache; prefers `cover/folder/front/poster/thumbnail` names, skips non-downloaded iCloud files, and falls back to embedded artwork (ID3/APIC, iTunes cover art) from the first playable chapter when the book has no cover image file. Raw-data lookups are cached, including misses, until `clearCache()` / `clearCache(for:)`.
  - `BookSettingRepo`: persists current book URL/time to both `UserDefaults` and `NSUbiquitousKeyValueStore`.
  - `BookPluginError`: localized errors (`.configurationMissing`, `.NoNextAsset`, `.NoPrevAsset`, `.NoDisk`, `.DiskNotFound`, `.initialization(reason:)`).
- **Dependencies**: `MagicKit`, `CisumUIComponents` (localized strings, `SuperLog`, URL helpers).

## Testing Logic

- **Test files**:
  - `Tests/BookLibraryPolicyTests.swift` — `BookDB.downloadProgressPercentText` clamping; `BookLibraryItemSupport` distinguishing playable files vs. collections; symlink/alias dedup via `uniqueSupportedBookLibraryItems`; stable insertion sort and duplicate-order detection; path containment; `BookModel` metadata derivation; `BookCoverRepo.getCoverData`; `BookRepo.shutdown` releasing initial-sync waiters.
  - `Tests/BookCoverArtworkTests.swift` — cover resolution order (image file before embedded artwork), embedded-artwork fallback for folders and single-file books, first-chapter selection, and cache invalidation. Fixtures are real m4a files synthesized at runtime with `AVAssetWriter`, so no binary test assets are committed.
  - `Tests/BookModelTests.swift` — `BookState` defaults and `currentTitle`; in-memory SwiftData fetch descriptors; URL identity across symlinks; `BookDTO` equality/collection helpers; filesystem sibling/child resolution; `BookPluginInfo.dirName`/extensions; `BookPluginError` localized descriptions.
  - `Tests/BookCoverageTests.swift` — `BookSettingRepo` URL/time parsing and UserDefaults/NSUbiquitousKeyValueStore round-trips (serialized suite).
  - `Tests/BookPathContainmentTests.swift` — containment for root/descendants vs. sibling prefixes; canonical identity for missing files and remote URLs; symlinked libraries resolving to the same book.
  - `Tests/BookSchemaCompatibilityTests.swift` — a store created by the legacy unversioned `Schema([BookModel.self, BookState.self])` reopens through `BookConfig.getContainer` (versioned schema + empty migration plan) with its books intact.
- **Running tests**:
  ```bash
  cd /Users/angel/Code/Coffic/Cisum/Packages/ProviderBook
  swift test
  ```
- **Note**: unlike most Provider packages, this one ships real logic (SwiftData actor, file-system monitoring, cover cache, path normalization). Tests cover that logic directly, including temporary filesystem fixtures and in-memory `ModelContainer`s.
