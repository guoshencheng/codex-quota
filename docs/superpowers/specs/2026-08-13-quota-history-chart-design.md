# Quota History Chart Design

## Goal

Record each successful weekly-quota refresh for up to one year and show a local trend chart in the menu-bar popover. The chart uses weekly remaining percentage, where a higher value means more quota remains.

## Scope

- Record one history point after each successful refresh that contains a weekly quota window.
- Store history in a native Core Data persistent store backed by SQLite inside the existing App Group `group.com.guoshencheng.codexquota`.
- Retain points for one year and delete older points during writes and history reads.
- Add a menu-bar popover history section with range controls: `24H`, `7D`, `30D`, and `1Y`; default to `24H`.
- Draw the chart with Swift Charts using timestamp on the x-axis and weekly remaining percentage on the y-axis (0–100%).
- Keep the status-bar label and Widget limited to the current weekly quota. The Widget does not read the history store.
- Keep all history local. Persist no email, user ID, account ID, access token, refresh token, raw response, or other profile fields.

## Non-goals

- Five-hour quota display or history.
- Cloud sync, CSV export, history editing, or a separate history window.
- Recording failed requests or responses without a weekly window.
- Third-party database libraries.

## Data model

The Core Data model has one entity, `QuotaHistoryPoint`, with:

- `timestamp: Date` — time of the successful refresh.
- `weeklyRemainingPercent: Int16` — normalized 0–100 remaining value.
- `weeklyUsedPercent: Int16` — normalized 0–100 used value for auditability.
- `resetAt: Date` — weekly reset timestamp from the response.

The entity has a fetch index on `timestamp`. A managed object context is created against an SQLite store under the App Group container, for example `Library/Application Support/QuotaHistory.sqlite`.

## Data flow

```text
successful QuotaRefreshCoordinator.refresh()
  ├─ save current cache snapshot
  └─ append weekly QuotaHistoryPoint when weekly window exists
       └─ delete points older than now - 1 year

menu-bar popover
  └─ selected range (24H/7D/30D/1Y)
       └─ fetch local points in [now - range, now]
            └─ Swift Charts line/area plot of weeklyRemainingPercent
```

The history writer is injected into the refresh coordinator. A history write failure does not fail the quota refresh or discard the current cache; the view model exposes a safe `historyUnavailable` state for the chart.

## UI behavior

The menu-bar popover contains:

1. The current weekly quota row with remaining percentage and reset time.
2. A `History` card with segmented range controls (`24H`, `7D`, `30D`, `1Y`).
3. A Swift Charts plot with y-axis labels 0%, 50%, and 100%, and a time-based x-axis. The selected range is shown by the active control.
4. Empty state when no points exist for the selected range; no fabricated line is drawn.
5. A subdued warning when the history store is unavailable, while the current quota remains usable.
6. Existing last-updated text and `Refresh now` action.

The chart is refreshed after a new point is written and when the range control changes. The default range is 24 hours each time the popover view model is created.

## Retention and deduplication

On every successful append, delete records with `timestamp < now - 365 days`. If multiple successful refreshes share the same timestamp, retain them as separate observations; the chart may render overlapping points. No point is written for failed refreshes or a response whose weekly window is absent.

## Error handling and security

- History persistence errors are isolated from quota refresh errors.
- Core Data errors are converted into a safe display state; raw store errors are not shown in the UI.
- The history entity and serialized store contain only the four numeric/date fields above.
- Existing credential handling remains unchanged: credentials exist only in memory in the host request path.

## Testing and verification

- Unit-test Core Data history append, fetch by range, one-year pruning, and empty-store behavior using an in-memory persistent store.
- Unit-test that failed refreshes and snapshots without weekly windows do not append history.
- Unit-test coordinator behavior when history storage fails: cache success still returns refreshed status.
- Unit-test range selection and view-model reload behavior with a history repository stub.
- Build and test with XcodeGen/Xcode; validate the signed app archive still embeds the Widget extension.
- Run the full unsigned XCTest suite and a signed Release archive build.

## Compatibility

The current internal usage endpoint is undocumented and may change. History records only normalized weekly values after the existing decoder succeeds; an upstream schema change therefore cannot create malformed history rows.
