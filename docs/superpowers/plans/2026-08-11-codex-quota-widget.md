# Codex Quota Widget Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a local macOS SwiftUI menu-bar app and WidgetKit desktop widget that show the signed-in Codex account's five-hour and weekly quota windows.

**Architecture:** The menu-bar app owns credentials, networking, normalization, and refresh scheduling. It writes a credential-free `QuotaSnapshot` to an App Group cache and triggers WidgetKit timeline reloads. The widget extension reads that cache only and renders successful, stale, and unavailable states without accessing either the network or `~/.codex/auth.json`.

**Tech Stack:** Swift 6.2, SwiftUI, WidgetKit, Foundation `URLSession`, XCTest, XcodeGen (development-only project generator), Xcode 26.

---

## Planned file structure

```text
project.yml
CodexQuota/
  App/CodexQuotaApp.swift
  App/QuotaMenuViewModel.swift
  App/QuotaMenuView.swift
  Core/CodexAuthStore.swift
  Core/QuotaAPIClient.swift
  Core/QuotaSnapshot.swift
  Core/QuotaSnapshotStore.swift
  Core/QuotaRefreshCoordinator.swift
  Resources/Info.plist
  Resources/CodexQuota.entitlements
CodexQuotaWidget/
  CodexQuotaWidget.swift
  QuotaWidgetView.swift
  Resources/Info.plist
  Resources/CodexQuotaWidget.entitlements
CodexQuotaTests/
  Fixtures/usage-valid.json
  Fixtures/usage-missing-window.json
  Fixtures/usage-invalid-values.json
  CodexAuthStoreTests.swift
  QuotaAPIClientTests.swift
  QuotaSnapshotStoreTests.swift
```

The bundle prefix is `com.local.CodexQuota`, and both targets use `group.com.local.CodexQuota`. If the developer team cannot register that App Group, replace only the `DEVELOPMENT_TEAM` and group identifier in `project.yml` and both entitlement files with a registered identifier before signing; do not change any cache API.

### Task 1: Create a reproducible native project

**Files:**
- Create: `project.yml`
- Create: `CodexQuota/Resources/Info.plist`
- Create: `CodexQuota/Resources/CodexQuota.entitlements`
- Create: `CodexQuotaWidget/Resources/Info.plist`
- Create: `CodexQuotaWidget/Resources/CodexQuotaWidget.entitlements`

- [ ] **Step 1: Install the local project generator if it is missing**

Run:

```bash
xcodegen --version || brew install xcodegen
```

Expected: a version number from `xcodegen`; this affects only the development machine and is not an application dependency.

- [ ] **Step 2: Add the XcodeGen manifest**

```yaml
name: CodexQuota
options:
  bundleIdPrefix: com.local
  deploymentTarget:
    macOS: "15.0"
settings:
  base:
    SWIFT_VERSION: "6.0"
    PRODUCT_NAME: CodexQuota
targets:
  CodexQuota:
    type: application
    platform: macOS
    sources: [CodexQuota]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.local.CodexQuota
        INFOPLIST_FILE: CodexQuota/Resources/Info.plist
        CODE_SIGN_ENTITLEMENTS: CodexQuota/Resources/CodexQuota.entitlements
        GENERATE_INFOPLIST_FILE: NO
  CodexQuotaWidget:
    type: app-extension
    platform: macOS
    sources: [CodexQuotaWidget, CodexQuota/Core]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.local.CodexQuota.widget
        INFOPLIST_FILE: CodexQuotaWidget/Resources/Info.plist
        CODE_SIGN_ENTITLEMENTS: CodexQuotaWidget/Resources/CodexQuotaWidget.entitlements
        GENERATE_INFOPLIST_FILE: NO
    dependencies:
      - target: CodexQuota
        embed: true
  CodexQuotaTests:
    type: bundle.unit-test
    platform: macOS
    sources: [CodexQuotaTests, CodexQuota/Core]
    dependencies:
      - target: CodexQuota
```

- [ ] **Step 3: Add the two entitlement files**

`CodexQuota/Resources/CodexQuota.entitlements`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.application-groups</key>
  <array><string>group.com.local.CodexQuota</string></array>
</dict></plist>
```

`CodexQuotaWidget/Resources/CodexQuotaWidget.entitlements` has the identical App Group value. Do not add `com.apple.security.app-sandbox`: the app needs to read the Codex authentication file from the user's home directory.

- [ ] **Step 4: Add target Info.plists and generate the project**

Set `LSUIElement` to `true` in the app Info.plist so it runs as a menu-bar utility. Set `NSExtensionPointIdentifier` to `com.apple.widgetkit-extension` in the extension Info.plist. Then run:

```bash
xcodegen generate
xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota -sdk macosx CODE_SIGNING_ALLOWED=NO build
```

Expected: project generation succeeds; the build may fail before source entry points exist, which establishes the project wiring failure to resolve in Task 5.

- [ ] **Step 5: Commit the project scaffold**

```bash
git add project.yml CodexQuota/Resources CodexQuotaWidget/Resources
git commit -m "chore: scaffold Codex quota macOS targets"
```

Expected: one focused scaffold commit. If the workspace is still not a Git repository, omit only the commit and state that fact in the handoff.

### Task 2: Model and test credential access without leaking secrets

**Files:**
- Create: `CodexQuota/Core/CodexAuthStore.swift`
- Create: `CodexQuotaTests/CodexAuthStoreTests.swift`

- [ ] **Step 1: Write failing credential tests**

```swift
func testLoadReadsAccessTokenAndAccountID() throws {
    let store = CodexAuthStore(fileURL: fixtureURL(named: "auth-valid"))
    XCTAssertEqual(try store.load(), CodexCredentials(accessToken: "test-access", accountID: "acct-test"))
}

func testLoadRejectsMissingAccountID() {
    let store = CodexAuthStore(fileURL: fixtureURL(named: "auth-missing-account"))
    XCTAssertThrowsError(try store.load()) { error in
        XCTAssertEqual(error as? CodexAuthError, .missingCredentials)
    }
}
```

- [ ] **Step 2: Run the focused test to verify the missing implementation fails**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/CodexAuthStoreTests
```

Expected: FAIL because `CodexAuthStore` and `CodexCredentials` do not exist.

- [ ] **Step 3: Implement the minimal auth reader**

```swift
struct CodexCredentials: Equatable {
    let accessToken: String
    let accountID: String
}

enum CodexAuthError: Error, Equatable { case missingCredentials, unreadableFile, invalidFormat }

struct CodexAuthStore {
    let fileURL: URL
    init(fileURL: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/auth.json")) {
        self.fileURL = fileURL
    }
    func load() throws -> CodexCredentials {
        // Decode only tokens.access_token and tokens.account_id; never log the decoded object.
    }
}
```

Use a private `Decodable` struct whose nested `tokens` type contains `access_token` and `account_id`. Map missing/empty values to `.missingCredentials`; map unreadable data to `.unreadableFile`; map malformed JSON to `.invalidFormat`.

- [ ] **Step 4: Run the test and scan for accidental secrets**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/CodexAuthStoreTests
rg -n 'access_token|refresh_token|id_token|account_id' CodexQuota CodexQuotaTests
```

Expected: tests pass; only JSON coding keys, fixture values, and explicit test assertions match. No production `print`, `logger`, `UserDefaults`, or cache serialization contains a credential.

- [ ] **Step 5: Commit credential access**

```bash
git add CodexQuota/Core/CodexAuthStore.swift CodexQuotaTests/CodexAuthStoreTests.swift CodexQuotaTests/Fixtures
git commit -m "feat: read local Codex credentials safely"
```

### Task 3: Decode and normalize the two usage windows

**Files:**
- Create: `CodexQuota/Core/QuotaSnapshot.swift`
- Create: `CodexQuota/Core/QuotaAPIClient.swift`
- Create: `CodexQuotaTests/QuotaAPIClientTests.swift`
- Create: `CodexQuotaTests/Fixtures/usage-valid.json`
- Create: `CodexQuotaTests/Fixtures/usage-missing-window.json`
- Create: `CodexQuotaTests/Fixtures/usage-invalid-values.json`

- [ ] **Step 1: Write failing normalizer tests**

```swift
func testDecodeMapsPrimaryAndSecondaryWindows() throws {
    let snapshot = try QuotaPayloadDecoder().decode(data: fixtureData(named: "usage-valid"), fetchedAt: fixedDate)
    XCTAssertEqual(snapshot.fiveHour.usedPercent, 72)
    XCTAssertEqual(snapshot.weekly.usedPercent, 38)
    XCTAssertEqual(snapshot.fiveHour.remainingPercent, 28)
}

func testDecodeRejectsMissingSecondaryWindow() {
    XCTAssertThrowsError(try QuotaPayloadDecoder().decode(data: fixtureData(named: "usage-missing-window"), fetchedAt: fixedDate)) {
        XCTAssertEqual($0 as? QuotaRefreshError, .responseFormatChanged)
    }
}
```

- [ ] **Step 2: Run the focused test and observe it fail**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/QuotaAPIClientTests
```

Expected: FAIL because snapshot and decoder types do not exist.

- [ ] **Step 3: Implement normalized quota types and strict parsing**

```swift
struct QuotaWindow: Codable, Equatable {
    let usedPercent: Int
    let resetAt: Date
    var remainingPercent: Int { 100 - usedPercent }
}

struct QuotaSnapshot: Codable, Equatable {
    let fiveHour: QuotaWindow
    let weekly: QuotaWindow
    let fetchedAt: Date
}

enum QuotaRefreshError: Error, Codable, Equatable {
    case notLoggedIn, unauthorized, requestTimedOut, transport, responseFormatChanged
}
```

Decode `rate_limit.primary_window.used_percent` and `rate_limit.secondary_window.used_percent`, accepting integer or whole-number decimal JSON values only. Decode `reset_at` as either a Unix seconds number or ISO-8601 string. Reject percentage values outside `0...100`, absent windows, and invalid reset values as `.responseFormatChanged`; do not infer a window from unrelated fields.

- [ ] **Step 4: Add request construction and error mapping tests**

Inject `URLSession` through a small `HTTPSession` protocol. Assert the client builds a `GET` to `/backend-api/wham/usage`, sets `Authorization: Bearer test-access`, `ChatGPT-Account-Id: acct-test`, and `Accept: application/json`, and maps status 401/403 to `.unauthorized` and `URLError.timedOut` to `.requestTimedOut`.

- [ ] **Step 5: Run all decoder/client tests**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/QuotaAPIClientTests
```

Expected: PASS for valid data, every malformed fixture, header construction, and transport/status mappings.

- [ ] **Step 6: Commit quota decoding**

```bash
git add CodexQuota/Core/QuotaSnapshot.swift CodexQuota/Core/QuotaAPIClient.swift CodexQuotaTests
git commit -m "feat: fetch and normalize Codex quota windows"
```

### Task 4: Persist only cached quota state for the widget

**Files:**
- Create: `CodexQuota/Core/QuotaSnapshotStore.swift`
- Create: `CodexQuotaTests/QuotaSnapshotStoreTests.swift`

- [ ] **Step 1: Write cache behavior tests**

```swift
func testSaveAndLoadRoundTripSnapshot() throws {
    let store = QuotaSnapshotStore(defaults: isolatedDefaults())
    try store.save(snapshot: sampleSnapshot, lastError: nil)
    XCTAssertEqual(try store.load()?.snapshot, sampleSnapshot)
}

func testRecordFailureRetainsLastSuccessfulSnapshot() throws {
    let store = QuotaSnapshotStore(defaults: isolatedDefaults())
    try store.save(snapshot: sampleSnapshot, lastError: nil)
    try store.recordFailure(.requestTimedOut, at: fixedDate)
    XCTAssertEqual(try store.load()?.snapshot, sampleSnapshot)
    XCTAssertEqual(try store.load()?.lastError, .requestTimedOut)
}
```

- [ ] **Step 2: Run cache tests to confirm they fail**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/QuotaSnapshotStoreTests
```

Expected: FAIL because `QuotaSnapshotStore` has not been implemented.

- [ ] **Step 3: Implement App Group cache**

Use `UserDefaults(suiteName: "group.com.local.CodexQuota")`. Encode a `CachedQuotaState` containing only `QuotaSnapshot`, `lastError`, and `lastAttemptAt` under the key `cachedQuotaState`. Make `save` overwrite a successful snapshot and clear `lastError`; make `recordFailure` keep the previous snapshot and update error/attempt time. Throw a dedicated `.appGroupUnavailable` storage error when the suite is unavailable.

- [ ] **Step 4: Run cache tests**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/QuotaSnapshotStoreTests
```

Expected: PASS; a persisted cache never contains a credential field.

- [ ] **Step 5: Commit cache support**

```bash
git add CodexQuota/Core/QuotaSnapshotStore.swift CodexQuotaTests/QuotaSnapshotStoreTests.swift
git commit -m "feat: share cached quota with widget"
```

### Task 5: Build the menu-bar host and refresh coordinator

**Files:**
- Create: `CodexQuota/App/CodexQuotaApp.swift`
- Create: `CodexQuota/App/QuotaMenuViewModel.swift`
- Create: `CodexQuota/App/QuotaMenuView.swift`
- Create: `CodexQuota/Core/QuotaRefreshCoordinator.swift`

- [ ] **Step 1: Write refresh coordinator tests**

Use fake auth, API, cache, and widget-reloader protocols. Assert a successful refresh calls `cache.save`, calls `reloadAllTimelines`, and does not record an error. Assert an unauthorized response records `.unauthorized`, does not erase the old cache, and does not expose credential text in the error.

- [ ] **Step 2: Run the coordinator tests and confirm failure**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS' -only-testing:CodexQuotaTests/QuotaRefreshCoordinatorTests
```

Expected: FAIL because the refresh coordinator is absent.

- [ ] **Step 3: Implement a single refresh pipeline**

`QuotaRefreshCoordinator.refresh()` loads `CodexCredentials`, invokes `QuotaAPIClient.fetch(credentials:)`, writes the outcome to `QuotaSnapshotStore`, and invokes a `WidgetReloading` adapter backed by `WidgetCenter.shared.reloadAllTimelines()`. It returns a display-safe `RefreshStatus`, never `Error.localizedDescription` from raw networking or decoded data.

`QuotaMenuViewModel` starts a five-minute `Timer.publish(every: 300, on: .main, in: .common)` publisher, refreshes once on appearance, and offers `refreshNow()`. Cancel the subscription on deinitialization.

- [ ] **Step 4: Implement the menu-bar UI**

```swift
@main
struct CodexQuotaApp: App {
    var body: some Scene {
        MenuBarExtra("Codex Quota", systemImage: "gauge.with.dots.needle.50percent") {
            QuotaMenuView(viewModel: .live())
        }
        .menuBarExtraStyle(.window)
    }
}
```

In `QuotaMenuView`, render two labelled `ProgressView` rows (`5 hours`, `Week`), remaining percentage, reset time, last updated time, `Refresh now`, and a status banner. The no-data state reads `Unable to load Codex quota` and maps safe statuses to `Sign in to Codex`, `Access was denied`, `Request timed out`, or `The quota response changed`.

- [ ] **Step 5: Run all app tests and build without signing**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS'
xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota -sdk macosx CODE_SIGNING_ALLOWED=NO build
```

Expected: all unit tests pass and the menu-bar app compiles.

- [ ] **Step 6: Commit the menu-bar host**

```bash
git add CodexQuota/App CodexQuota/Core/QuotaRefreshCoordinator.swift CodexQuotaTests
git commit -m "feat: refresh Codex quota from menu bar"
```

### Task 6: Render cached state in a desktop WidgetKit widget

**Files:**
- Create: `CodexQuotaWidget/CodexQuotaWidget.swift`
- Create: `CodexQuotaWidget/QuotaWidgetView.swift`

- [ ] **Step 1: Add widget timeline/provider tests where target support permits**

Create a widget provider with a cache injected through a protocol. Test a populated cache produces a `.ready` entry and a missing cache produces `.unavailable`; use fixed dates for deterministic refresh dates.

- [ ] **Step 2: Implement the cache-only provider**

```swift
struct QuotaTimelineProvider: TimelineProvider {
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaEntry>) -> Void) {
        let entry = QuotaEntry(date: .now, state: cachedState())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(300))))
    }
}
```

The provider must only call `QuotaSnapshotStore.load()`. It must not instantiate `CodexAuthStore`, `QuotaAPIClient`, `URLSession`, or schedule any network work.

- [ ] **Step 3: Implement the visual states**

`QuotaWidgetView` has three states:

1. Ready: separate 5-hour and Week rows with a linear progress indicator, `N% left`, and relative/date-formatted reset time.
2. Stale: the same cached rows with `Updated <time>` and a subdued `Update failed` caption.
3. Unavailable: `Unable to load Codex quota` plus the safe reason from `RefreshStatus`.

Use `containerBackground(for: .widget)` and support `.systemSmall` and `.systemMedium`; reject unsupported families in the widget configuration.

- [ ] **Step 4: Build the app plus extension**

```bash
xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota -sdk macosx CODE_SIGNING_ALLOWED=NO build
```

Expected: `CodexQuota.app` embeds `CodexQuotaWidget.appex` and both targets compile.

- [ ] **Step 5: Commit WidgetKit rendering**

```bash
git add CodexQuotaWidget project.yml
git commit -m "feat: display Codex quota in desktop widget"
```

### Task 7: Final security and manual integration verification

**Files:**
- Modify: `README.md` (create it if absent)

- [ ] **Step 1: Add concise local-use documentation**

Document: requirements (macOS 15+, local Codex login, Xcode), that this is an unofficial backend integration, the default five-minute refresh cadence, the need to launch the host app for refreshes, and the four safe error messages. State explicitly that the app is not App Store sandboxed and that tokens never leave the device except in the direct request to `chatgpt.com`.

- [ ] **Step 2: Run the full static safety checks**

```bash
xcodebuild test -project CodexQuota.xcodeproj -scheme CodexQuotaTests -destination 'platform=macOS'
xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota -sdk macosx CODE_SIGNING_ALLOWED=NO build
rg -n 'print\(|Logger|os_log|UserDefaults\.standard|accessToken|refreshToken|idToken|accountID' CodexQuota CodexQuotaWidget
```

Expected: all tests and build pass. Any credential-name matches must be confined to in-memory auth/request code and must not flow to a logging API or `QuotaSnapshotStore`.

- [ ] **Step 3: Manually validate four deterministic states**

1. Point `CodexAuthStore` at a non-existent test path: UI says `Sign in to Codex`.
2. Use the valid fixture through a fake API client: both rows and reset values render in the menu and widget.
3. Return a mocked timeout after a prior success: old values remain and say `Update failed` with timestamp.
4. Return `usage-missing-window.json`: UI says `The quota response changed`; it does not show a fabricated percentage.

- [ ] **Step 4: Commit documentation and verification updates**

```bash
git add README.md
git commit -m "docs: explain local Codex quota widget"
```

Expected: the branch contains one commit per independently reviewable capability. If no repository was initialized, report the uncommitted file set rather than initializing or committing without user approval.

## Plan self-review

- Spec coverage: Tasks 2–3 secure credentials and request/normalization; Task 4 separates shared cache from credentials; Task 5 adds five-minute/manual host refresh and failure UI; Task 6 adds the cache-only WidgetKit UI; Task 7 checks security and manual states.
- Placeholder scan: the plan contains no placeholder language.
- Type consistency: `CodexCredentials`, `QuotaWindow`, `QuotaSnapshot`, `QuotaRefreshError`, and `QuotaSnapshotStore` are introduced before dependent tasks and keep identical names throughout.
