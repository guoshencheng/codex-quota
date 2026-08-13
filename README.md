# Codex Quota

`Codex Quota` is a personal macOS menu-bar app with a desktop WidgetKit widget. It shows the Codex weekly remaining quota, using the Codex login already present on this Mac.

## Requirements

- macOS 15 or later
- Xcode with the macOS 15 SDK and command-line tools
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An existing Codex login whose credentials are available at `~/.codex/auth.json`

## Build and use locally

1. Generate the Xcode project:

   ```sh
   xcodegen generate
   ```

2. Open `CodexQuota.xcodeproj` in Xcode, select the **CodexQuota** scheme, and run it. For a command-line build without signing:

   ```sh
   xcodebuild -project CodexQuota.xcodeproj -scheme CodexQuota -configuration Debug CODE_SIGNING_ALLOWED=NO build
   ```

3. Keep the menu-bar app running. It performs the initial refresh and then requests a refresh every five minutes; **the widget never reads credentials or calls the network**. It only displays the latest cache written by the host app.
4. Add **Codex Quota** from the macOS widget gallery and place it on the desktop. Use **Refresh now** in the menu-bar app to refresh immediately.

The menu-bar popover also records each successful weekly response locally and shows a curve for the selected `24H`, `7D`, or `30D` range. The history database is kept for one year and is pruned automatically; the one-year query is retained internally but is not currently exposed in the compact picker. The database is stored as `QuotaHistory.sqlite` in the same App Group container used by the widget cache. Changing the range reads local data only; it does not trigger a network request.

If the chart is empty or only has one point because the app has not accumulated enough successful refreshes yet, click **Generate sample data** in the History card. This writes 57 clearly synthetic, credential-free points across seven days to the local history database, so `24H` and `7D` show different curves for visual verification.

## Data and security

The host app reads `access_token` and `account_id` from `~/.codex/auth.json` only to make the current HTTPS request. Credentials are not written to the App Group cache, logs, or any other local store, and no proxy or third-party service is used. The shared cache contains only quota windows, refresh timestamps, and normalized error states. The history database contains only timestamp, weekly used/remaining percentages, and reset time; it does not contain profile fields, response bodies, email addresses, tokens, or account identifiers.

This is an unsandboxed personal tool because macOS App Sandbox would prevent it from reading the existing Codex credentials file. It is therefore not designed for Mac App Store distribution. Review the source before running it and do not redistribute a build you do not trust.

## Important compatibility notice

The quota request uses `https://chatgpt.com/backend-api/wham/usage`, an **unofficial, undocumented internal endpoint**. It is not an OpenAI public API, can change or stop working without notice, and is limited here to the currently observed Codex quota response. It does not promise to expose all ChatGPT subscription usage.

## Safe error behavior

Failures retain the last successful quota snapshot when one exists and show a safe status instead of credentials or raw server responses:

- **Sign in to Codex** — no usable local credentials were found.
- **Access was denied** — the service returned 401 or 403.
- **Request timed out** — the request exceeded its network timeout.
- **The quota response changed** — the internal response no longer matches the expected two-window format.
- **Unable to load Codex quota** — another local cache, network, or transport failure occurred.

On a first-run failure, the widget reports that quota data is unavailable rather than inventing a value.
