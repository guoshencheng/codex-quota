# Codex Quota Widget Design

## Goal

Create a personal, native macOS application that exposes the existing Codex account's two usage windows: five-hour and weekly. A menu-bar host refreshes the data; a WidgetKit desktop widget renders cached data.

## Scope

- Show only the five-hour and weekly Codex quota windows.
- Reuse the local Codex login in `~/.codex/auth.json`; do not offer token entry or account login UI.
- Read `access_token` and `account_id` only in the main application process.
- Query ChatGPT's currently known, undocumented endpoint `https://chatgpt.com/backend-api/wham/usage` directly from the device.
- Display used percentage, remaining percentage, reset time, last successful update, and refresh failure state.
- Provide manual refresh and periodic refresh every five minutes while the menu-bar app is running.
- Do not transmit credentials or quota data to any third party and do not log credentials.

## Non-goals

- ChatGPT chat, Deep Research, image, API-billing, or any other quota category.
- A public API, multi-account setup, cloud sync, or server component.
- App Store distribution. The app must not use App Sandbox because it must read `~/.codex/auth.json`.
- Claiming that the endpoint is an official or stable OpenAI API.

## Architecture

The SwiftUI macOS app is the data owner. It reads and validates local credentials, makes the HTTPS request, normalizes the response into a small internal model, and persists only the normalized result in an App Group `UserDefaults` store. The WidgetKit extension has no access to credentials and never makes a network request; it renders the shared cached model.

`QuotaRefreshCoordinator` is used by the menu-bar app. It performs a refresh at launch, on the five-minute schedule, and after a manual menu action. Successful fetches replace the shared model and call `WidgetCenter.reloadAllTimelines()`. Failed fetches record a non-secret status while retaining the prior successful data.

## Data flow

```text
~/.codex/auth.json
  └─ main app reads access_token + account_id in memory
       └─ GET chatgpt.com/backend-api/wham/usage
            └─ response decoder / normalizer
                 └─ App Group cache (no credentials)
                      ├─ menu-bar popover
                      └─ WidgetKit timeline
```

## Model and decoding

The normalized model contains a fetched-at timestamp, a five-hour `QuotaWindow`, a weekly `QuotaWindow`, and an optional `RefreshError` value. Each window stores `usedPercent` (0...100), the derived `remainingPercent`, and `resetAt`.

The upstream endpoint was not verified in this environment: a read-only request timed out after 20 seconds. The decoder must therefore tolerate upstream response drift. It first recognizes the established `rate_limit.primary_window` and `rate_limit.secondary_window` shape, then treats absent or invalid values as unavailable rather than guessing. Fixture-based tests cover valid values, missing primary/secondary windows, invalid percentages, invalid reset timestamps, and non-2xx responses.

## UI

The desktop WidgetKit widget shows two vertically stacked rows:

- `5 hours` with a progress bar, remaining percentage, and next reset time.
- `Week` with the same content.

The menu-bar item has a concise status label. Its popover presents the two rows, last updated time, a `Refresh now` action, and a non-dismissive failure banner. If no successful cache exists, the widget and popover say `Unable to load Codex quota` and show the actionable reason: Codex login missing, request denied, request timed out, or response format changed.

## Error handling and security

- Never print, persist, or copy `access_token`, `refresh_token`, `id_token`, or `account_id` into the App Group, logs, UI, tests, or crash messages.
- Treat HTTP 401/403 as an expired or unavailable Codex login; ask the user to log into Codex again.
- Treat timeout, transport, decode, and missing-data conditions as refresh failures.
- Retain a last successful result only as historical cached data, labelled with its timestamp and stale state.
- The app is intentionally a local, non-sandboxed personal utility because macOS App Sandbox denies arbitrary home-directory credential files.

## Verification

- Unit-test credential decoding using redacted test fixtures only.
- Unit-test request construction to ensure the required headers are added without serializing secrets.
- Unit-test usage normalization for valid two-window payloads and malformed/missing payloads.
- Unit-test cache encode/decode and stale-state behavior.
- Build the macOS app and widget extension with `xcodebuild`; run the unit-test target.
- Manually validate: no Codex login, a mocked successful response, a mocked HTTP error, and a mocked schema change.

## Delivery constraints

The repository is currently empty and is not a Git repository. The implementation will scaffold a minimal Xcode project and package source fixtures with it. This design document cannot be committed until a repository exists or the user provides a repository location.
