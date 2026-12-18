# Contributing to Cisum

Thanks for your interest in improving Cisum. This document explains how to set up a
development environment, the conventions the codebase follows, and how to submit
changes.

Cisum is a plugin-based SwiftUI audio player for macOS and iOS. Most of the code lives
in independent Swift packages under `Packages/`, so contributions are usually scoped
to one package and can be built and tested independently.

---

## Table of Contents

- [Development Environment](#development-environment)
- [Getting Started](#getting-started)
- [Project Structure](#project-structure)
- [Architecture Rules](#architecture-rules)
- [Coding Conventions](#coding-conventions)
- [Localization](#localization)
- [Logging](#logging)
- [Commit Convention](#commit-convention)
- [Testing](#testing)
- [Submitting a Pull Request](#submitting-a-pull-request)
- [Reporting Bugs](#reporting-bugs)
- [Requesting Features](#requesting-features)
- [License](#license)

---

## Development Environment

### Requirements

| Tool | Version | Notes |
|------|---------|-------|
| macOS | 14.0 or later | iOS 17.0+ / macOS 14.0+ / visionOS 2.0+ |
| Xcode | 27.2 or later | Xcode 27.2 replaced `project.pbxproj` with the JSON `project.xcproj` format |
| Swift | 6.0 or later | Packages declare `swift-tools-version: 6.0`; the language mode is Swift 6 |
| Xcode Cloud | — | The `main` branch builds and publishes releases automatically |

Check your local toolchain:

```bash
xcodebuild -version   # Xcode 27.2, Build 27B52
swift --version       # Apple Swift version 6.x
```

### Signing

The app targets a real team (`Y6HZ9JJYV6`) and uses two iCloud containers:

| Build configuration | Bundle identifier | iCloud container | App group |
|---------------------|-------------------|------------------|-----------|
| Debug | `com.yueyi.cisum.debug` | `iCloud.yueyi.cisum.debug` | `group.com.yueyi.cisum.debug` |
| Release | `com.yueyi.cisum` | `iCloud.yueyi.cisum` | `group.com.yueyi.cisum` |

Debug builds use separate containers so a debug run never touches your real library.
If you do not have the team provisioned, change `DEVELOPMENT_TEAM` and the three
`CISUM_*_IDENTIFIER` settings in `Cisum.xcodeproj/project.xcproj` to your own values,
or run with automatic signing and a personal team.

Both configurations need the **iCloud (CloudDocuments + CloudKit)** and **App Groups**
capabilities enabled on the App ID.

---

## Getting Started

```bash
git clone https://github.com/CofficLab/Cisum.git
cd Cisum
```

### Build and run the app

```bash
# List the available schemes
xcodebuild -list -project Cisum.xcodeproj

# Build for macOS
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'platform=macOS' build

# Run the unit and UI test suites
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'platform=macOS' test
```

Two shared schemes are available:

- `Cisum` — the default scheme (Chinese-first UI).
- `Cisum-EN` — the same app with the English development region, useful for checking
  localization work.

### Build and test a single package

Every package under `Packages/` is a standalone Swift package. This is the fastest
inner loop for day-to-day work:

```bash
cd Packages/PluginAudioDBView
swift build
swift test
```

To run the same for every package that has tests:

```bash
cd Packages && for p in Plugin*/; do [ -d "$p/Tests" ] || continue
  printf "%-26s " "$(basename $p)"; (cd $p && swift test 2>&1 | grep -E "✘|error:|Test run with" | tail -1)
done
```

### Run only the packages a change actually touches

Testing all 59 packages means compiling the whole dependency graph 59 times, which
takes about an hour.

**CI does not run package tests.** The release pipeline only bumps the version and
publishes, so these tests are your responsibility before pushing. Use these two
scripts to keep it affordable:

```bash
scripts/affected-packages.sh origin/main HEAD   # 哪些包需要测
scripts/test-all-packages.sh PluginAudioDBView  # 只测这些
```

`affected-packages.sh` 的判定规则：

| 变更位置 | 影响范围 |
|---|---|
| `Packages/<X>/Sources/`、`Package.swift`、`Package.resolved` | `<X>` + 所有（传递）依赖它的包 |
| `Packages/<X>/Tests/`、`Resources/`、`*.md` | 只有 `<X>` |
| `Packages/` 之外的非文档文件 | 全量 |
| 只有文档（`docs/`、`marketing/`、`*.md`、图片） | 不测任何包 |

输出为空表示「无法缩小范围，跑全量」，输出 `NONE` 表示「本次无需测试」。
改成基础包（如 `MagicKit`）时受影响包会接近全量，这是正常的。

### 测试需要串行的包

`PluginBook` 的用例各自建一个 SwiftData `ModelContainer`。Swift Testing 默认并行
执行，多个容器在同一进程内并发初始化时，Core Data 生成 derived-attribute trigger
会对内部共享字典做并发写，随机 SIGSEGV（`_generateTriggerSQL`，重试仍崩）。
`scripts/test-all-packages.sh` 会为该包加 `--no-parallel`，代价是 0.2 秒量级。

新加的包如果也直接建 `ModelContainer`，需要同样处理 —— 在 `test-all-packages.sh`
的 `extra_args_for()` 里加一条。

### Coverage

```bash
scripts/collect-coverage.sh              # all packages with source code
scripts/collect-coverage.sh MagicKit     # one package
```

The report is written to `temp/coverage/report.md`.

---

## Project Structure

```text
Cisum/
├── Cisum.xcodeproj/        # Xcode project (JSON project.xcproj format)
├── CisumApp/               # App entry points, Info.plist, app entitlements
├── CisumUITests/           # XCUITest end-to-end suite
├── CisumWidget/            # Widget sources (target currently disabled)
├── Packages/               # 59 local Swift packages — the bulk of the codebase
├── Shared/                 # Code shared with the widget extension
├── docs/                   # Architecture notes, code maps, plans
├── scripts/                # Coverage and store configuration helpers
└── .agent/rules/           # Project conventions enforced on every change
```

### Package roles

The package graph must stay within four roles:

```text
CisumApp (HostManifest) + LumiFactory (shared assembly engine)
  ├── Plugin*  ── consumes ──> Provider*
  ├── Provider* ── uses ─────> Kit*
  └── Kit*
```

| Role | Purpose | Examples |
|------|---------|----------|
| `Kit*` | Reusable foundations not owned by one feature | `MagicKit`, `KitAppEvents`, `KitEventObservation` |
| `Provider*` | App-facing contracts, domain models, events, observer handles | `ProviderPlayback`, `ProviderStorage` |
| `Plugin*` | One feature each; consumes others via Provider contracts | `PluginAudioDBView`, `PluginAudioCopy` |
| `CisumApp` + `LumiFactory` | The composition root: app-side manifest interpreted by the shared remote factory | `CisumApp/CisumManifest.swift` |

Three rules are absolute:

1. **Plugins never depend on each other.** Use a `Provider*` (for data and contracts)
   or `Kit*` (for pure utilities) package instead.
2. **The manifest is the only assembly layer.** Features are wired together in
   `CisumApp` (via `HostManifest` hooks interpreted by `LumiFactory`),
   never inside a plugin.
3. **Providers stay pure.** A `Provider*` package declares protocols and data only —
   no SwiftData, SwiftUI, FileManager, or NotificationCenter plumbing.

### Layout inside a package

```text
Packages/<PackageName>/
├── Package.swift              # required
├── README.md                  # required
├── Sources/
│   └── <PackageName>/         # wrapper directory named after the package
│       ├── <Name>Plugin.swift # entry point
│       ├── Models/            # data models
│       ├── Views/             # SwiftUI views
│       ├── ViewModels/        # view models
│       ├── Observers/         # event subscriptions
│       ├── Capabilities/      # narrow contracts this package consumes
│       ├── Providers/         # contracts this package implements
│       └── Support/           # helpers
├── Tests/
│   └── <PackageName>Tests/    # wrapper directory named after the package
└── Resources/                 # optional, e.g. Localizable.xcstrings
```

Some newer packages use `path: "."` with `sources: ["Sources"]` instead of a wrapper
directory. Both layouts are acceptable — check the package's own `Package.swift` before
adding files. **If you add a new directory to a package that lists `sources:` explicitly,
add that directory to the list as well**, otherwise the files are silently not compiled.

---

## Architecture Rules

### Capabilities: narrow what you consume

A plugin should never hold `any SomeProviding` directly in a View, ViewModel, or
Observer. Instead, declare the exact members you need in a local capability protocol
and adapt the Provider to it:

```text
Sources/Capabilities/PlaybackSettingsSceneCapability.swift
```

```swift
@MainActor
protocol PlaybackSettingsSceneCapability: AnyObject {
    var currentScene: AppScene? { get }

    @discardableResult
    func addObserver(_ callback: @escaping (AppScene?) -> Void) -> any PlaybackSettingsSceneObserverHandle
}

@MainActor
final class PlaybackSettingsSceneCapabilityAdapter: PlaybackSettingsSceneCapability {
    private weak var scene: (any SceneProviding)?

    init(scene: (any SceneProviding)?) {
        self.scene = scene
    }

    var currentScene: AppScene? { scene?.currentScene }

    @discardableResult
    func addObserver(_ callback: @escaping (AppScene?) -> Void) -> any PlaybackSettingsSceneObserverHandle {
        // ...
    }
}
```

Rules that matter in practice:

- The capability protocol declares **only the members actually used**.
- Do **not** leak the Provider's `*ObserverHandle` type; define your own handle
  protocol inside the capability file.
- The Adapter holds the Provider with `weak`.
- **The plugin entry point must strongly retain the Adapter.** If the entry point
  creates an Adapter inline and injects it, the Adapter is released immediately and
  every capability silently becomes `nil`.
- If the Provider may register *after* your view is requested, hold a **lazy resolve
  closure** instead of a Provider snapshot:

  ```swift
  @MainActor
  final class XxxCapabilityAdapter: XxxCapability {
      private let resolve: @MainActor @Sendable () -> (any XxxProviding)?

      init(resolve: @escaping @MainActor @Sendable () -> (any XxxProviding)?) {
          self.resolve = resolve
      }

      private var provider: (any XxxProviding)? { resolve() }
  }
  ```

### Where to put shared code

| Need | Destination |
|------|-------------|
| A contract, model, or event shared by features | `Provider*` package |
| A reusable UI or pure utility | `Kit*` package |
| Behavior belonging to one feature | `Plugin*` package |
| App-only wiring | `CisumApp` (manifest hooks) |

Avoid capability adapters that merely mirror an entire Provider protocol — that adds
indirection without narrowing, which is the actual defect the pattern exists to prevent.

---

## Coding Conventions

### SwiftUI

- Follow `.claude/SWIFTUI_GUIDE.md` and the `swiftui-standards` skill.
- Use the `@Observable` macro where possible; prefer `@Observable` over
  `ObservableObject` for new types.
- Group code with `// MARK:` sections.
- Provide a `#Preview` for every view.
- Keep views free of business logic; move it into a ViewModel.

### General Swift

- The language mode is Swift 6 with strict concurrency. Code must compile without
  concurrency warnings.
- Prefer `async`/`await` and actors over `DispatchQueue`. Avoid adding new
  `DispatchQueue.main` usage; migrate touched call sites when practical.
- Use `os.Logger` via the `SuperLog` protocol for logging (see [Logging](#logging)).
- Never use `print()` for logging in production code.

### Swift Package Manager

- Packages declare `swift-tools-version: 6.0` and use the Swift 5 language mode
  (`swiftLanguageModes: [.v5]`).
- Platforms are `.macOS(.v14)`, `.iOS(.v17)` and `.visionOS(.v2)`. Every package
  under `Packages/` declares all three — see [Platform support](#platform-support).
- Packages that ship resources declare `defaultLocalization: "en"`. The four
  resource-free packages (`KitAppEvents`, `KitAudioRepositoryImport`,
  `KitEventObservation`, `ProviderSettingsHost`) omit it.
- Local dependencies use `.package(path: "../OtherPackage")`; shared packages use
  `.package(url: "https://github.com/CofficLab/...", from: "x.y.z")`.

### Platform support

Cisum ships on three platforms: **macOS 14+**, **iOS/iPadOS 17+** and
**visionOS 2+**.

```bash
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'platform=macOS' build
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'generic/platform=iOS' build
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'generic/platform=visionOS' build
```

> **Use `-jobs 1`.** Concurrent Swift compilation of `LumiUI` crashes the SDK's
> `swift-plugin-server` ("produced malformed response"), which surfaces as
> bogus errors in `PreviewsMacros`/`SwiftUIMacros` expansion. It is a
> concurrency bug in the toolchain, not in this codebase; `-jobs 1` avoids it.

#### Writing platform-conditional code

visionOS is a **UIKit** platform, not an AppKit one. Anything that works on
iOS should also work on visionOS, so prefer `#if os(iOS) || os(visionOS)` over
platform-specific forks. Watch for these traps:

| Trap | Why | What to do |
|------|-----|------------|
| `#elseif os(iOS)` | visionOS falls into the empty branch — the code silently disappears | Use `#elseif os(iOS) \|\| os(visionOS)` |
| `UIScreen.main` | `UIScreen` is **unavailable** on visionOS | Return a zero size; visionOS layouts follow the window, not a main screen |
| `UIDevice.current.userInterfaceIdiom` | visionOS has no iPad idiom | `isPad` must be `false` there |
| `Product.purchase(options:)` | StoreKit marks it **unavailable** on visionOS | Use `purchase(confirmIn: scene)` with a `UIScene` |
| `WidgetCenter` | Only available from visionOS 26.0 | Guard with `#available(visionOS 26.0, *)` |
| `Process` / shell execution | Not permitted on visionOS | Keep the iOS-style no-op placeholder |

#### Vendored upstream packages

Two upstream packages are vendored under `Packages/` because they have not
been adapted to visionOS yet. Both keep the upstream source structure so
upstream changes stay easy to merge:

| Package | Upstream | Why vendored |
|---------|----------|--------------|
| `Packages/LumiStoreKit` | [CofficLab/LumiStoreKit](https://github.com/CofficLab/LumiStoreKit) | `purchase(options:)` is unavailable on visionOS |
| `Packages/LumiPluginSettingView` | [CofficLab/LumiPluginSettingView](https://github.com/CofficLab/LumiPluginSettingView) | `#elseif os(iOS)` leaves the settings shell out of visionOS builds |

`Packages/MagicKit` is also vendored (see `git log --grep="vendor MagicKit"`).

#### App targets and Info.plist

Each platform has its own Info.plist, selected by build-setting condition:

| Platform | Release | Debug |
|----------|---------|-------|
| iOS / iPadOS | `CisumApp/Cisum-Info.plist` | `CisumApp/Cisum-Info-Debug.plist` |
| macOS | `CisumApp/Cisum-Info-macOS.plist` | `CisumApp/Cisum-Info-macOS-Debug.plist` |
| visionOS | `CisumApp/Cisum-Info-visionOS.plist` | `CisumApp/Cisum-Info-visionOS-Debug.plist` |

iOS-only keys (`UILaunchScreen`, interface orientations) live in the iOS
plists only — the visionOS plist omits them. Interface orientations are
declared in the plist rather than in `INFOPLIST_KEY_*` build settings, because
Xcode applies the `~ipad` orientation variant on every SDK regardless of the
`sdk=` build-setting condition.

The visionOS app icon is a layered icon: `Assets.xcassets/AppIcon.solidimagestack`
holds the three visionOS layers (`idiom: vision`, `2x`).

---

## Localization

Every user-visible string must be localized. Each package owns its own string
catalog.

### Where catalogs live

All 50 catalogs currently live in the package's **root** `Resources/` directory:

```text
Packages/<PackageName>/Resources/Localizable.xcstrings
```

The `Package.swift` declares it in one of two equivalent forms:

```swift
resources: [.process("Resources")]                              // whole directory
resources: [.process("Resources/Localizable.xcstrings")]        // single file
```

If you add a catalog to a package that lists `sources:` explicitly, make sure the
`Resources` directory is still reachable — otherwise the file is silently not bundled
and `bundle: .module` lookups fall back to the raw key.

### Using a string

```swift
// ✅ Correct — bundle: .module is mandatory
Text(String(localized: "Add", bundle: .module))

// ❌ Wrong — the translation will not be found
Text(String(localized: "Add"))
```

With arguments:

```swift
String(localized: "Only %lld files were added because the free file limit is almost full",
         bundle: .module, arguments: count)
```

### Adding a language

1. Add the key with an English source value to the package's `.xcstrings`.
2. Add every supported language entry. The set matches the upstream Lumi
   packages and must stay in sync with them:

   | Language id | Meaning |
   |-------------|---------|
   | `en` | English (source language) |
   | `zh-Hans` | Simplified Chinese |
   | `zh-Hant` | Generic Traditional Chinese |
   | `zh-HK` | Traditional Chinese (Hong Kong) |
   | `zh-TW` | Traditional Chinese (Taiwan) |

3. Keep the source language English — never use Chinese as the key.
4. `zh-Hant` is the generic Traditional fallback and normally mirrors
   `zh-HK`. Only give `zh-HK` and `zh-TW` different wording where the two
   markets genuinely differ.
5. If the package lists `sources:` explicitly, confirm the `Resources` directory is
   included in `resources: [.process("Resources")]` or
   `.process("Resources/Localizable.xcstrings")`.

### Locale naming

- Use the ids above verbatim. `zh-Hant-HK` and `zh-Hant-TW` are **not** valid
  catalog ids — Xcode still compiles them, but they are not standard locale
  identifiers and only match by string approximation.
- The app target (`CisumApp/Localizable.xcstrings`) uses the same ids. Its
  `zh-Hant` / `zh-HK` / `zh-TW` entries also have to be listed in
  `Cisum.xcodeproj/project.xcproj` under `localizations.supported`, otherwise
  Xcode does not emit the matching `.lproj`.
- A catalog key must not contain `>`. Xcode's string catalog compiler silently
  drops such entries, which leaves the UI showing the raw English key.

### Testing localized resources

Never assert that a `<locale>.lproj` directory exists in the resource bundle.
Whether one is produced depends on the build backend: Xcode and newer SwiftPM
compile the catalog into `.lproj/Localizable.strings`, older SwiftPM ships only
the source `.xcstrings`. The same assertion then reads green on one setup and red
on another for identical, correct resources.

Assert what the bundle can *answer* instead, through `BundleLocalizationProbe`
(the `LumiPluginSettingView` and `PluginBookDBView` test targets each have one).
It walks the same lproj → catalog → miss chain the runtime uses, so it fails
only when a translation is genuinely missing from the resources.

Also do not assert a specific language through the runtime lookup
(`LumiLocalization.string`): it resolves against the host's
`Locale.preferredLanguages`, so the result depends on the machine running the
tests. Verify the resource here, and the resolution chain in its own package.

### Resolving a locale at runtime

`String(localized:bundle:locale:)` ignores its `locale` argument — the result
is decided by `Bundle.preferredLocalizations`, which for a plugin bundle is
driven by the app bundle's own localizations. A plugin that needs an explicit
language must look the value up itself, the way
`MagicPlayMan`'s `Localization` does, following the upstream `LumiLocalization`
fallback chain:

```text
zh-Hant → zh-TW → zh-HK
zh-TW   → zh-Hant → zh-HK
zh-HK   → zh-Hant → zh-TW
```

---

## Logging

The project uses `SuperLog` (`Packages/MagicKit/Sources/Protocols/SuperLog.swift`),
which produces a consistent prefix:

```text
[UI] | 📦 AudioDB | 消息内容
```

The prefix carries the thread QoS, a type emoji, and the type name.

```swift
final class SomeService: SuperLog {
    nonisolated static let emoji = "📦"
    nonisolated static let verbose = false

    func doSomething() {
        os_log("\(self.t)开始处理")
    }
}
```

Guidelines:

- Always include the `self.t` (instance) or `Self.t` (static) prefix.
- Use `os_log` / `os.Logger`, never `print`.
- Gate verbose logging behind `if Self.verbose { ... }`.
- Detailed conventions: `docs/superlog-logging-convention.md`.

---

## Commit Convention

The project follows a strict commit message format:

```text
<type>(<scope>): <description>
```

- `type` and `description` are **required** and written in **English**.
- `scope` is optional but recommended — use the package or component name.
- `description` starts lowercase, uses the imperative mood, and has **no trailing period**.

### Types

| Type | Use |
|------|-----|
| `feat` | New feature |
| `fix` | Bug fix |
| `refactor` | Refactor without behavior change |
| `style` | Formatting only |
| `perf` | Performance improvement |
| `chore` | Dependencies, build scripts, housekeeping |
| `docs` | Documentation |
| `test` | Tests |

### Scopes

Use the package or component name: `PluginAudioDBView`, `ProviderPlayback`,
`CisumApp`, `MagicKit`, `CisumUITests`.

### Examples

```text
feat(PluginAudioDBData): add capacity gate and sync fallback
fix(MagicKit): harden JSON int parsing and markdown blank-line collapsing
refactor(CisumApp): assemble the root view before it first appears
chore: update Package.resolved and add screen recorder plugin plan
```

Keep one commit to one concern. Split unrelated changes, and separate refactors from
new features.

---

## Testing

### Test frameworks

New tests use **Swift Testing**:

```swift
import Testing
@testable import PluginAudioDBView

@Test func audioListLoadsMoreFromCurrentLoadedCount() {
    #expect(AudioListLoadPolicy.nextLoadOffset(loadedCount: 90, currentPage: 0, pageSize: 50) == 90)
}
```

A suite-based variant is used when several tests share a fixture:

```swift
@Suite("列表项文件大小缓存")
struct AudioItemFileSizeCacheTests {
    @Test("returns a cached size for the same URL")
    func returnsCachedSize() {
        #expect(cache.size(for: url) == expected)
    }
}
```

Legacy XCTest suites may remain; they do not need to be migrated.

### What to test

- Unit tests live in the package's own `Tests/` directory.
- Keep policy and decision logic in testable, non-UI types so it can be asserted
  directly — the codebase already does this with types like `AudioListLoadPolicy`.
- Add a UI test in `CisumUITests/` for end-to-end user flows (launch, playback,
  library, iCloud download, copy, storage location, store, settings navigation).

### Test isolation and determinism

**Different developers must get the same result on their own machines.** This
requires two orthogonal properties:

| | Solves | How |
|---|---|---|
| **Isolation** | different inputs | no leftover state from previous runs |
| **Determinism** | different outputs for the same input | fixed ordering, no wall-clock, no fixed sleeps |

The full rules live in `.agent/rules/testing-hermetic-determinism.md`. The
non-negotiable parts:

**Never touch process-global state in a test.** No `UserDefaults.standard`,
no `NSUbiquitousKeyValueStore.default` — the latter's behaviour depends on
whether the device is signed into iCloud, so the same assertion can pass on one
machine and fail on another.

```swift
// ❌ reads and writes the developer's real preferences
UserDefaults.standard.set(url, forKey: "currentBookURL")

// ✅ isolated instance
let defaults = UserDefaults(suiteName: "BookSettingRepoTests-\(UUID().uuidString)")!
let preferences = PreferenceStore(
    defaults: defaults,
    cloud: InMemoryCloudKeyValueStore()
)
```

Production state stores must therefore take their preference storage as an
injectable dependency (`BookSettingRepo(preferences:)`,
`AudioStateRepo(preferences:)`, `AudioPlayModeStore(preferences:)`), with
`shared` as the production default.

**Never wait with a fixed sleep.** Use `DeterministicWait`, which budgets by
wall-clock time and reports a diagnosable message on timeout:

```swift
await DeterministicWait.expect(
    "library.totalCount() 应等于 2",
    timeout: 2.0
) { await library.totalCount() == 2 }
```

**Do not assert on real wall-clock time.** Assert the *semantics* instead —
a timeout override being honoured is a fact about the configuration, not about
how fast the machine is.

**`.serialized` is not a fix.** If a suite needs `@Suite(.serialized)` to pass,
it is probably reading or writing global state. Isolate instead. The one legitimate
exception is a framework that is itself unsafe under concurrency — see
[测试需要串行的包](#测试需要串行的包).

### UI test isolation

The UI test base class enables isolation by default — data roots are rebuilt
from scratch on every launch, so "the repository is empty" is a deterministic
precondition rather than an eventually-consistent one.

Seed data is synthesised at runtime and must be **genuinely usable**:

| Capability | Launch argument |
|---|---|
| Music repository | `--cisum-ui-testing-seed-audio <name>[,<name>]` |
| Music duration | `--cisum-ui-testing-seed-duration <seconds>` |
| Audiobook repository | `--cisum-ui-testing-seed-book <book>[/<chapter>,...][;...]` |

Seed files are real decodable PCM WAVs, and audiobook seeds mirror the real
layout (a folder per book, audio files as chapters) so the actual scanning and
indexing path is exercised.

Tests that need a capability the machine may not have (a real iCloud container,
the system file picker) must **skip explicitly** rather than pass vacuously —
see `requireRealICloudContainer(reason:)` in `CisumUITestCase`.


### Running tests

```bash
# One package
cd Packages/PluginAudioDBView && swift test

# Every package with tests
cd Packages && for p in Plugin*/; do [ -d "$p/Tests" ] || continue
  printf "%-26s " "$(basename $p)"; (cd $p && swift test 2>&1 | grep -E "✘|error:|Test run with" | tail -1)
done

# Full app suite including UI tests
xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'platform=macOS' test
```

### Boundary self-check

Before delivering a change that adds or modifies a plugin package, run the boundary
scans described in `.agent/skills/plugin-boundaries/SKILL.md`. They check for
plugin-to-plugin imports, implicit environment injection, and View/ViewModel code
holding a wide `any *Providing` provider.

---

## Submitting a Pull Request

1. **Branch from `dev`.** The `main` branch is reserved for releases.
   ```bash
   git checkout dev
   git pull
   git checkout -b feature/short-description
   ```
2. **Make focused changes.** One concern per commit, following the commit convention.
3. **Run the checks.**
   ```bash
   cd Packages/<YourPackage> && swift test
   xcodebuild -project Cisum.xcodeproj -scheme Cisum -destination 'platform=macOS' build
   ```
4. **Run the boundary scan** if you touched package dependencies.
5. **Write a clear PR description**: what changed, why, and how it was verified.
6. **Open the PR against `dev`.**
   ```bash
   git push -u origin feature/short-description
   ```
7. Keep the PR open for review. The maintainer may ask for changes or squash the
   commits.

### Commit signing

CI signs release tags. Individual commits do not need to be signed.

---

## Reporting Bugs

Open an issue at [CofficLab/Cisum/issues](https://github.com/CofficLab/Cisum/issues)
and include:

- **What you did** — the steps to reproduce.
- **What you expected** — the behavior you think should happen.
- **What actually happened** — including the exact error message.
- **Environment** — macOS version, Xcode version, and whether the problem also occurs
  in the Debug build.
- **Screenshots or logs** when they help.

Log output can be filtered by subsystem:

```bash
log stream --predicate 'subsystem == "com.coffic.cisum"'
log stream --predicate 'subsystem == "com.coffic.cisum" AND category == "plugin.audio-db-view"'
```

Please search existing issues first — the repository has closed many duplicates already.

---

## Requesting Features

Open an issue describing the user-facing problem, not just the implementation you
have in mind. Include:

- The workflow you are trying to complete.
- Why the current behavior does not support it.
- Any alternatives you have considered.

Feature work that crosses package boundaries usually needs a design note first; the
existing notes in `docs/plans/` are a good reference.

---

## License

Cisum is released under the [Apache License 2.0](LICENSE). By contributing, you agree
that your contributions are licensed under the same terms.
