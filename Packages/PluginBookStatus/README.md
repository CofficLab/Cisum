# PluginBookStatus

The audiobook status plugin for Cisum. It owns two pieces of UI shown in the
player control area above the control buttons, via a single `ControlLoadingSlot`
— only while the audiobooks scene is active:

- **iCloud loading banner:** replaces the bare-percentage loading state with a
  named, cancellable, retryable banner.
- **Continue-listening card:** surfaces the last audiobook chapter and resumes
  it at the saved position with one tap.

The loading banner always takes priority over the continue-listening card. The
card hides while audio is playing/loading so the progress bar stays available;
it appears when playback is idle, paused, stopped, or failed (non-iCloud).

## Functional Logic

- **Core responsibility:** show where the current audiobook stands in its iCloud
  load (cancel / retry) and keep the last-listened chapter one tap away. It
  never touches the playback engine directly; resuming goes through the narrow
  playback capability.
- **Key types/protocols:**
  - `BookStatusPlugin` — `AsyncSuperPlugin`, `SuperLog`; singleton `shared`,
    `id = "com.coffic.cisum.plugin.book-status"`, `order = 9`,
    `iconName = "book.closed"`, `policy = .alwaysOn`.
  - `BookStatusPluginInfo` — title "Book Status", description "Show iCloud
    loading progress and continue listening for audiobooks", `order = 9`.
  - `BookLoadingPlaybackCapability` / `BookLoadingPlaybackCapabilityAdapter` —
    narrow view of `PlaybackProviding`: state, current URL, cancel, retry,
    `play(_:startTime:)`, and only `.stateChanged` / `.assetChanged` events.
  - `BookLoadingSceneCapability` / `BookLoadingSceneCapabilityAdapter` — narrow
    read-only view of `SceneProviding`.
  - `BookLoadingLibraryCapability` / `BookLoadingLibraryCapabilityAdapter` —
    narrow view of `BookDatabaseProviding`: books, cover data, playback state,
    current book URL/time preferences, library root, playable extensions, and
    library/playback-state events. Resolved lazily so plugin boot order does not
    matter.
  - `BookLoadingSubject` / `BookLoadingSubjectResolver` — maps the chapter URL to
    a book title and "chapter n of m" for the loading banner, mirroring playback
    ordering and falling back to the file stem without guessing.
  - `BookLoadingViewModel` — derives `BannerMode` (`.hidden`,
    `.downloading(progress:)`, `.failed(detail:)`) from scene + playback state.
    Progress clamps to `0...1`; zero renders an indeterminate bar. Only
    `.iCloudDownloadFailed` becomes `.failed`. Leaving the audiobooks scene only
    hides the banner and never cancels the load.
  - `BookContinueSummary` / `BookContinuePolicy` — builds the continue summary
    (book title, cleaned chapter label, episode fraction, saved time) and matches
    a preference URL to its book.
  - `BookContinueVisibilityPolicy` — show only in the audiobooks scene with a
    summary and non-playing/non-loading state.
  - `BookContinueViewModel` — reloads the summary with a generation guard,
    listens for scene/playback/library changes, and resumes the saved chapter and
    time (or the first playable chapter) on tap.
  - `BookContinueChildrenLoader` — MainActor-confined per-book chapter scan cache
    invalidated on library changes.
  - `BookStatusObserver` — syncs the initial snapshot, then forwards scene,
    playback, and library events to both view models.
  - `BookLoadingBanner` — glass card with iCloud icon, loading title, bold
    percentage, book line (`《title》  Chapter n of m`), 4pt progress track,
    footer hint and Cancel link; failed card uses the error tint and a filled
    Retry button. Adaptive for compact slot heights. Identifiers:
    `cisum.player.loading` (container), `.title`, `.subject`, `.progress`,
    `.cancel`, `.error`, `.help`, `.retry`.
  - `BookContinueCard` — compact single-row card sized for the slot: generated
    or embedded cover thumb, "Continue Listening" eyebrow, book title, cleaned
    chapter label, progress/time, and play button. Identifiers:
    `cisum.book.continue.card` (card), `cisum.player.continue.play` (button).
  - `BookStatusSlotView` — chooses the loading banner, then the continue card,
    else `EmptyView`.
- **Plugin registration:** in `onRegister` it publishes the About and Manual
  docs entries through `DocsViewProviding`. In `onReadyAsync` / `onEnable` it
  resolves `SceneProviding`, `PlaybackProviding`, and `ControlViewProviding`,
  installs a `ControlLoadingSlot` via `setLoadingSlot`, and combines
  `loadingViewModel.$mode != .hidden` with `continueViewModel.$isVisible` to
  drive `slot.isActive`. `onDisable` / `onShutdownAsync` cancel the observer,
  stop both view models, deactivate the slot, and call `setLoadingSlot(nil)`.
- **Cooperating plugins:** `PluginPlaybackProgress` keeps the music-side progress
  UI; `PluginBookProgress` owns the audiobook progress scrubber and restores the
  saved current book; `PluginBookControlButtons` disables play while loading;
  `PluginBookDBView` no longer owns the continue-listening card.

## Tests

Run:

```bash
cd Packages/PluginBookStatus
swift test
```

`Tests/BookStatusTests.swift` covers banner mode derivation, scene gating,
subject naming and book/chapter resolution, cancel/retry forwarding, banner body
construction, docs registration, and plugin lifecycle including slot activation
for both loading and the continue card. `Tests/BookContinuePolicyTests.swift`
covers continue summary construction, book matching, visibility rules, summary
loading/nil cases, and resume at saved time or first chapter. See
`Tests/TestPlan.md`.
