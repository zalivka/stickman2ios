# PostHog dashboards — `at_elements`

See [iOS AARRR and Pro conversion](aarrr.md) for the saved funnels, baseline and proposed experiments.

Event names and where they fire live in `doc/analytics_events.md`. This file is how to turn one of those events into a dashboard that groups users by how many times they fired it.

Project: **Default project**, id `785394`, US cloud (`https://us.posthog.com/project/785394`). Ingestion host `https://us.i.posthog.com`. The project token is the one in `at_elements/App/Analytics.swift`. DEBUG builds send nothing (`Analytics` is a stub under `#if DEBUG`), so a simulator session never shows up here.

The data catalog has no governed metrics. A chart built from the query below is a one-off definition, not a catalog metric.

## What the chart is

One bar per count. The x-axis is how many times one person fired the event in the window. The y-axis is how many people had that count.

| Saves | Users |
| --- | --- |
| 1 | people who did it once |
| 2 | people who did it twice |

People who never fired the event are absent. A bar for 0 would require picking some other population (everyone who opened the app) and counting their saves, including zeros. These dashboards do not do that.

This is not a Stickiness insight. Stickiness groups people by how many **days** they did the event at least once. Trends can show a total, a unique-user line, or a percentile of the per-user count. None of those is "one bar per exact count." The histogram is a SQL insight.

## Who is left out

Drop an event when either SDK flag is true:

- `$is_testflight`
- `$is_sideloaded`

Both are booleans the iOS SDK sets. They are not in the super-properties table in `doc/analytics_events.md` (`storefront`, `monetization_enabled`, `is_pro`). Confirm they still exist on the event with a property read before reusing the filter. Sample values seen on `scene_saved` and `custom_item_saved` are `true` and `false`.

`coalesce(..., false)` keeps an event whose flag was never set. An event is removed only when the flag is actually true. A person who has a mix of flagged and clean events stays in the chart, counted on the clean events only. On 2026-12-11 every sideloaded saver also had a TestFlight event, so the sideload clause removed no extra person. Leave it in anyway.

The same window, before and after the filter:

| Event | All users | Kept | Removed |
| --- | --- | --- | --- |
| `scene_saved` | 52 | 8 | 44 |
| `custom_item_saved` | 33 | 5 | 28 |
| `video_export_finished` | 27 | 6 | 21 |

Those counts move. Recompute them. The check that the filter did something is `kept + removed = all`, and the histogram's user column sums to `kept`.

## Query

Replace `scene_saved` with the event name. `{filters}` is the date placeholder. Put the window on the insight (`date_from: -30d`), not in the SQL. A hardcoded `timestamp >= now() - INTERVAL 30 DAY` ignores the dashboard date picker. `{filters}` has to sit on the scan of `events`, inside the inner `WHERE`. On the outer `GROUP BY` it filters nothing.

`person_id` is the user. `distinct_id` over-counts, because one person has many of them.

```sql
SELECT
    saves,
    count() AS users
FROM (
    SELECT
        person_id,
        count() AS saves
    FROM events
    WHERE event = 'scene_saved'
      AND {filters}
      AND coalesce(properties.$is_testflight, false) = false
      AND coalesce(properties.$is_sideloaded, false) = false
    GROUP BY person_id
)
GROUP BY saves
ORDER BY saves
LIMIT 500
```

`LIMIT` has to be larger than the number of distinct counts. A saved SQL insight with no `LIMIT` draws only the first 100 rows. 500 is enough while counts stay in the tens. If someone saves thousands of times and the tail is one user per count, raise it (max 50000) or bucket the tail.

To see whether the filter removed anyone, run this with a real time bound (the placeholder is only for the saved insight):

```sql
SELECT
    uniq(person_id) AS all_users,
    uniqIf(person_id, properties.$is_testflight = true OR properties.$is_sideloaded = true) AS removed,
    uniqIf(
        person_id,
        coalesce(properties.$is_testflight, false) = false
        AND coalesce(properties.$is_sideloaded, false) = false
    ) AS kept
FROM events
WHERE event = 'scene_saved'
  AND timestamp >= now() - INTERVAL 30 DAY
```

## How to save it

1. Read the event's properties and confirm `$is_testflight` and `$is_sideloaded` are booleans on that event.
2. Run the histogram SQL over the last 30 days and the removed/kept check. The histogram's users must sum to `kept`.
3. Create a SQL insight, kind `DataVisualizationNode`, display bar chart (`ActionsBar`). X column `saves`, Y column `users`, values drawn on the bars, Y axis starting at 0. Source filters: `dateRange.date_from = -30d`.
4. Create a dashboard, short name, one sentence of description. Pin it. Attach the insight.
5. Lay the tile out on the 12-column grid at `x: 0, y: 0, w: 12, h: 5`, and hide the insight description on the tile. The description stays on the insight page.
6. Run the dashboard tile and compare its rows to the SQL from step 2. They must match. A green dashboard with a different row set is a broken chart.

A table shows the same rows. Use that if the bar labels get cramped. Do not switch this to Stickiness.

## Dashboards that already exist

The first three are pinned, last 30 days, same filter, same per-count bar chart.

| Dashboard | Event | URL |
| --- | --- | --- |
| Scene saves per user | `scene_saved` | https://us.posthog.com/project/785394/dashboard/2493059 |
| Custom item saves per user | `custom_item_saved` | https://us.posthog.com/project/785394/dashboard/2493180 |
| Video exports per user | `video_export_finished` | https://us.posthog.com/project/785394/dashboard/2493225 |
| New users | `Application Installed` | https://us.posthog.com/project/785394/dashboard/2493565 |

Insights: `RDcCIa1L` (scene), `VMNqKsdR` (custom item), `DKBki5hn` (video export), `hYjVGpWS` (new users). Copy the query off one of the first three when adding the next per-count event. Search for an existing dashboard with that event name before creating another. A finished export is `video_export_finished`. `requested_video` is only the tap that starts one.

New users is a different chart. It is a Trends bar, one bar per UTC day, unique people who fired `Application Installed`. Same TestFlight and sideload filter. The window starts 2026-12-02, the first install, so the axis is not a month of zeros. Today’s bar is still open until UTC midnight.

## Rage clicks are not a dashboard filter

`$rageclick` is off in the current release SDK (`rageClickConfig.enabled = false` in `Analytics.swift`), because frame stepping and drawing fire false positives. Events captured before that still sit in the Activity tab. Activity can hide them with an event filter **does not equal** `$rageclick` ([Activity tab](https://posthog.com/docs/activity)). That filter is for the view in front of you. PostHog will save a column layout as the project default. It will not save this exclusion.
