# Quota History Chart Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record successful weekly-quota observations for one year in an App Group Core Data/SQLite store and render selectable history curves in the menu-bar popover.

**Architecture:** The host app owns a main-actor `QuotaHistoryStore` backed by a programmatic Core Data model and an App Group SQLite file. The refresh coordinator appends only successful snapshots containing a weekly window; the menu view model queries the store for a selected range and supplies value types to a Swift Charts view. The Widget target remains unaware of the history store and continues reading only the current cache.

**Tech Stack:** Swift 6, Foundation, Core Data/SQLite, SwiftUI, Swift Charts, XCTest, XcodeGen, Xcode 26.

---

## File structure

- Create `Sources/CodexQuota/QuotaHistoryStore.swift`: `QuotaHistoryRange`, `QuotaHistorySample`, repository protocols, managed object, programmatic model, App Group SQLite store, pruning and range queries.
- Create `Sources/CodexQuota/QuotaHistoryChartView.swift`: Swift Charts rendering and empty/unavailable states.
- Modify `Sources/CodexQuota/QuotaRefreshCoordinator.swift`: inject an optional history recorder and append successful weekly snapshots without making persistence failure fail refresh.
- Modify `Sources/CodexQuota/QuotaMenuViewModel.swift`: own selected range, samples, and safe history availability; reload history after startup, refresh, and range changes.
- Modify `Sources/CodexQuota/QuotaMenuView.swift`: add the History card, segmented range picker, chart, and safe warning/empty states below the current weekly quota.
- Modify `Tests/CodexQuotaTests/QuotaSnapshotStoreTests.swift` or create `Tests/CodexQuotaTests/QuotaHistoryStoreTests.swift`: in-memory Core Data tests.
- Modify `Tests/CodexQuotaTests/QuotaRefreshCoordinatorTests.swift`: history recording and isolation tests.
- Create `Tests/CodexQuotaTests/QuotaMenuHistoryTests.swift`: range-selection/view-model repository tests.
- Modify `README.md`: document local one-year history, ranges, and App Group database behavior.

The existing recursive `Sources/CodexQuota` and `Tests/CodexQuotaTests` entries in `project.yml` include the new files after `xcodegen generate`; no Widget source path is changed.

### Task 1: Implement the Core Data history repository

**Files:**
- Create: `Sources/CodexQuota/QuotaHistoryStore.swift`
- Create: `Tests/CodexQuotaTests/QuotaHistoryStoreTests.swift`

- [ ] **Step 1: Write failing in-memory repository tests**

```swift
@MainActor
final class QuotaHistoryStoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testAppendAndFetchReturnsAscendingWeeklySamples() throws {
        let store = try QuotaHistoryStore.inMemory()
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 28, resetAt: now), at: now)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 35, resetAt: now), at: now.addingTimeInterval(300))

        let points = try store.fetch(range: .last24Hours, now: now.addingTimeInterval(300))

        XCTAssertEqual(points.map(\.weeklyRemainingPercent), [72, 65])
        XCTAssertEqual(points.map(\.timestamp), [now, now.addingTimeInterval(300)])
    }

    func testFetchPrunesPointsOlderThanOneYear() throws {
        let store = try QuotaHistoryStore.inMemory()
        let old = now.addingTimeInterval(-365 * 24 * 60 * 60 - 1)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 90, resetAt: now), at: old)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 20, resetAt: now), at: now)

        let points = try store.fetch(range: .lastYear, now: now)

        XCTAssertEqual(points.map(\.weeklyRemainingPercent), [80])
    }

    func testRangesUseTheirOwnCutoff() throws {
        let store = try QuotaHistoryStore.inMemory()
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 10, resetAt: now), at: now.addingTimeInterval(-2 * 24 * 60 * 60))
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 20, resetAt: now), at: now.addingTimeInterval(-12 * 60 * 60))

        XCTAssertEqual(try store.fetch(range: .last24Hours, now: now).count, 1)
        XCTAssertEqual(try store.fetch(range: .last7Days, now: now).count, 2)
    }

    func testEmptyStoreReturnsEmptyArray() throws {
        let store = try QuotaHistoryStore.inMemory()
        XCTAssertTrue(try store.fetch(range: .last24Hours, now: now).isEmpty)
    }
}
```

- [ ] **Step 2: Run the focused tests and verify they fail**

```bash
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO \
  -only-testing:CodexQuotaTests/QuotaHistoryStoreTests
```

Expected: compilation fails because `QuotaHistoryStore`, `QuotaHistoryRange`, and `QuotaHistorySample` are not defined.

- [ ] **Step 3: Implement the value types and repository protocol**

```swift
enum QuotaHistoryRange: String, CaseIterable, Identifiable {
    case last24Hours = "24H", last7Days = "7D", last30Days = "30D", lastYear = "1Y"
    var id: String { rawValue }
    var duration: TimeInterval { switch self { case .last24Hours: 86_400; case .last7Days: 604_800; case .last30Days: 2_592_000; case .lastYear: 31_536_000 } }
}

struct QuotaHistorySample: Equatable, Identifiable {
    let timestamp: Date
    let weeklyRemainingPercent: Int
    let weeklyUsedPercent: Int
    let resetAt: Date
    var id: Date { timestamp }
}

@MainActor
protocol QuotaHistoryRepository {
    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws
    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample]
}
```

- [ ] **Step 4: Implement the programmatic Core Data model and stores**

Create `QuotaHistoryManagedObject: NSManagedObject` with four `@NSManaged` properties: `timestamp: Date`, `weeklyRemainingPercent: Int16`, `weeklyUsedPercent: Int16`, and `resetAt: Date`. Build an `NSManagedObjectModel` programmatically with one `QuotaHistoryPoint` entity and a timestamp fetch index. The production initializer must create `group.com.guoshencheng.codexquota/Library/Application Support/QuotaHistory.sqlite`, create its parent directory, and load an `NSPersistentContainer`; expose `static func inMemory() throws` using `NSInMemoryStoreType` for tests.

`append` maps `weeklyRemainingPercent` to `100 - usedPercent`, saves the context, and deletes objects whose timestamp is older than `timestamp - 31_536_000`. `fetch` first performs the same one-year prune, then fetches `timestamp >= now - range.duration && timestamp <= now` sorted ascending and maps managed objects to `QuotaHistorySample`. Duplicate timestamps remain separate rows. Convert store setup/fetch/save errors to `QuotaHistoryStoreError.unavailable` without exposing raw error text to UI.

- [ ] **Step 5: Run the focused tests and a Core Data security scan**

```bash
xcodegen generate
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO \
  -only-testing:CodexQuotaTests/QuotaHistoryStoreTests
rg -n 'email|user_id|account_id|access_token|refresh_token|id_token' Sources/CodexQuota/QuotaHistoryStore.swift
```

Expected: all focused tests pass; only no credential/profile fields occur in the history store source.

- [ ] **Step 6: Commit the repository unit**

```bash
git add Sources/CodexQuota/QuotaHistoryStore.swift Tests/CodexQuotaTests/QuotaHistoryStoreTests.swift CodexQuota.xcodeproj project.yml
git commit -m "feat: store one year of quota history"
```

### Task 2: Append history from successful refreshes

**Files:**
- Modify: `Sources/CodexQuota/QuotaRefreshCoordinator.swift`
- Modify: `Tests/CodexQuotaTests/QuotaRefreshCoordinatorTests.swift`

- [ ] **Step 1: Add failing coordinator tests with a history spy**

Extend the coordinator initializer with `historyRepository: (any QuotaHistoryRepository)? = nil`. Add a spy that records `append` calls and can throw. Add these tests:

```swift
func testSuccessfulWeeklyRefreshAppendsOneHistoryPoint() async {
    let history = HistoryRepositorySpy()
    let coordinator = makeCoordinator(snapshot: makeSnapshot(weekly: QuotaWindow(usedPercent: 38, resetAt: fixedDate)), history: history)
    _ = await coordinator.refresh()
    XCTAssertEqual(history.samples.map(\.weeklyRemainingPercent), [62])
}

func testSuccessfulRefreshWithoutWeeklyWindowDoesNotAppend() async {
    let history = HistoryRepositorySpy()
    _ = await makeCoordinator(snapshot: QuotaSnapshot(fiveHour: nil, weekly: nil, fetchedAt: fixedDate), history: history).refresh()
    XCTAssertTrue(history.samples.isEmpty)
}

func testHistoryFailureDoesNotTurnQuotaRefreshIntoFailure() async {
    let history = HistoryRepositorySpy(shouldFail: true)
    let status = await makeCoordinator(snapshot: makeSnapshot(), history: history).refresh()
    XCTAssertNotNil(status.cachedState?.snapshot)
    XCTAssertNil(status.failureReason)
}
```

- [ ] **Step 2: Run coordinator tests to verify they fail**

```bash
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO \
  -only-testing:CodexQuotaTests/QuotaRefreshCoordinatorTests
```

Expected: compile failure because the coordinator has no history dependency or append call.

- [ ] **Step 3: Implement isolated history append**

After `snapshotStore.save` succeeds, call `historyRepository?.append(weeklyWindow: snapshot.weekly, at: attemptedAt)` only when `snapshot.weekly` is non-nil. Catch all history errors and still return `.refreshed(...)`; do not put a raw error in `RefreshStatus`. Keep WidgetKit reload behavior unchanged.

- [ ] **Step 4: Wire the live store and run tests**

In `QuotaMenuViewModel.liveCoordinator()`, initialize `QuotaHistoryStore()` independently from `QuotaSnapshotStore()`. Pass `nil` when Core Data setup fails so quota refresh remains usable. Run the focused coordinator tests and then the full unsigned suite; expect all existing tests plus the three new cases to pass.

- [ ] **Step 5: Commit refresh integration**

```bash
git add Sources/CodexQuota/QuotaRefreshCoordinator.swift Sources/CodexQuota/QuotaMenuViewModel.swift Tests/CodexQuotaTests/QuotaRefreshCoordinatorTests.swift CodexQuota.xcodeproj
git commit -m "feat: record history after quota refresh"
```

### Task 3: Add history state to the menu view model

**Files:**
- Modify: `Sources/CodexQuota/QuotaMenuViewModel.swift`
- Create: `Tests/CodexQuotaTests/QuotaMenuHistoryTests.swift`

- [ ] **Step 1: Write failing view-model tests**

Use a `HistoryRepositorySpy` with deterministic samples and errors. Assert:

```swift
func testInitialRangeIs24HoursAndLoadsSamples() async {
    let viewModel = makeViewModel(history: spyWithSamples)
    viewModel.start()
    await waitUntil { viewModel.historyPoints.count == 2 }
    XCTAssertEqual(viewModel.historyRange, .last24Hours)
}

func testChangingRangeReloadsLocalHistory() async {
    let viewModel = makeViewModel(history: spyWithSamples)
    viewModel.setHistoryRange(.last30Days)
    await waitUntil { spy.lastRange == .last30Days }
}

func testHistoryReadFailureIsSafeAndDoesNotEraseCurrentQuota() async {
    let viewModel = makeViewModel(history: FailingHistoryRepository())
    viewModel.reloadHistory()
    XCTAssertTrue(viewModel.historyUnavailable)
}
```

- [ ] **Step 2: Run the focused tests and verify they fail**

```bash
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO \
  -only-testing:CodexQuotaTests/QuotaMenuHistoryTests
```

Expected: compile failure because range/history state and reload methods do not exist.

- [ ] **Step 3: Implement view-model history state**

Add `@Published private(set) var historyRange = QuotaHistoryRange.last24Hours`, `@Published private(set) var historyPoints: [QuotaHistorySample] = []`, and `@Published private(set) var historyUnavailable = false`. Inject `historyRepository` into the designated initializer, defaulting to an unavailable repository only when the live Core Data store cannot initialize. Implement `setHistoryRange(_:)` to update the range and synchronously call `reloadHistory()`. Implement `reloadHistory()` to fetch using `Date()` and set points; on error clear points and set `historyUnavailable = true`. Call `reloadHistory()` at startup and after every refresh completion, while preserving current quota state and the existing single-flight refresh guard.

- [ ] **Step 4: Run view-model tests and full unsigned tests**

```bash
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO
```

Expected: all prior tests and new history view-model tests pass; no Widget target gains a history dependency.

- [ ] **Step 5: Commit view-model history state**

```bash
git add Sources/CodexQuota/QuotaMenuViewModel.swift Tests/CodexQuotaTests/QuotaMenuHistoryTests.swift CodexQuota.xcodeproj
git commit -m "feat: load selectable quota history ranges"
```

### Task 4: Render the Swift Charts history card

**Files:**
- Create: `Sources/CodexQuota/QuotaHistoryChartView.swift`
- Modify: `Sources/CodexQuota/QuotaMenuView.swift`

- [ ] **Step 1: Implement the chart view with explicit states**

Use `import Charts` and a view signature:

```swift
struct QuotaHistoryChartView: View {
    let points: [QuotaHistorySample]
    let range: QuotaHistoryRange
    let unavailable: Bool
}
```

For normal points, render `AreaMark` plus `LineMark` with `x: .value("Time", point.timestamp)` and `y: .value("Remaining", point.weeklyRemainingPercent)`, `.chartYScale(domain: 0 ... 100)`, y-axis marks at `[0, 50, 100]`, and a date-formatted x-axis. If `unavailable` is true, show `History unavailable`; if points are empty, show `No history for this range`. Never synthesize a point.

- [ ] **Step 2: Add the History card to the popover**

Below the current weekly quota row, add a `Picker("History", selection: ...)` with `QuotaHistoryRange.allCases` and `.pickerStyle(.segmented)`, then embed `QuotaHistoryChartView(points:viewModel.historyPoints, range:viewModel.historyRange, unavailable:viewModel.historyUnavailable)`. The picker action calls `viewModel.setHistoryRange`. Keep `Refresh now`, last-updated text, and safe failure banner. Do not add the chart to `Sources/CodexQuotaWidget`.

- [ ] **Step 3: Build the app and verify the Widget remains cache-only**

```bash
xcodegen generate
xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
rg -n 'QuotaHistoryStore|QuotaHistoryRepository|CoreData|Charts' Sources/CodexQuotaWidget Sources/QuotaShared || true
```

Expected: the app and Widget extension build; the search returns no history/Core Data/Charts dependency in Widget/shared sources.

- [ ] **Step 4: Commit menu chart UI**

```bash
git add Sources/CodexQuota/QuotaHistoryChartView.swift Sources/CodexQuota/QuotaMenuView.swift CodexQuota.xcodeproj
git commit -m "feat: show quota history chart in menu popover"
```

### Task 5: Documentation, integration verification, and signed package

**Files:**
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-08-13-quota-history-chart-design.md` only if implementation constraints require clarifying wording.

- [ ] **Step 1: Document history behavior**

Add that successful weekly refreshes are recorded locally for one year in App Group SQLite, ranges are 24H/7D/30D/1Y, failed refreshes are not recorded, and the chart is only in the menu-bar popover. State that deleting the app does not necessarily remove App Group history; provide the manual cleanup path inside `~/Library/Group Containers/group.com.guoshencheng.codexquota/Library/Application Support/QuotaHistory.sqlite` without suggesting deletion of broad directories.

- [ ] **Step 2: Run all tests, static security checks, and unsigned build**

```bash
xcodegen generate
xcodebuild test -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO
xcodebuild -quiet -project CodexQuota.xcodeproj -scheme CodexQuota \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
git diff --check
git grep -n -I -E 'email|user_id|account_id|access_token|refresh_token|id_token' -- Sources/CodexQuota/QuotaHistoryStore.swift Sources/CodexQuota/QuotaHistoryChartView.swift || true
```

Expected: all tests pass, app + Widget build, and history/chart files contain no profile or credential fields.

- [ ] **Step 3: Create and verify a signed Release archive**

```bash
xcodebuild archive -project CodexQuota.xcodeproj -scheme CodexQuota \
  -configuration Release -archivePath build/CodexQuota.xcarchive \
  -allowProvisioningUpdates
codesign --verify --deep --strict --verbose=2 \
  build/CodexQuota.xcarchive/Products/Applications/CodexQuota.app
ditto -c -k --sequesterRsrc --keepParent \
  build/CodexQuota.xcarchive/Products/Applications/CodexQuota.app \
  build/CodexQuota-macOS.zip
```

Expected: archive succeeds, the embedded `CodexQuotaWidget.appex` is present and signed, and the ZIP can replace `/Applications/CodexQuota.app` for local use.

- [ ] **Step 4: Commit the completed feature**

```bash
git add README.md docs/superpowers/specs/2026-08-13-quota-history-chart-design.md docs/superpowers/plans/2026-08-13-quota-history-chart.md
git commit -m "feat: add one-year quota history chart"
git push origin main
```

## Plan self-review

- Spec coverage: Task 1 covers the Core Data entity, App Group SQLite path, index, one-year pruning, duplicate timestamps, range queries, and in-memory tests. Task 2 covers successful-only recording and failure isolation. Task 3 covers range state and safe history errors. Task 4 covers Swift Charts UI and explicit empty/unavailable states while preserving Widget isolation. Task 5 covers documentation, security scans, full tests, build, archive, and package creation.
- Placeholder scan: no TBD/TODO/future-work or unspecified error-handling steps are used.
- Type consistency: `QuotaHistoryRange`, `QuotaHistorySample`, `QuotaHistoryRepository`, `QuotaHistoryStore`, and `QuotaHistoryChartView` are introduced before the tasks that consume them; all later references use the same names and cases.
