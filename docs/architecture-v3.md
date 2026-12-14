# Planning in Tazkiyane 0.8.0-dev.1+38

This development branch builds on architecture-v2 at 82f0b54. It uses the same Android application identity, signing workflow and database. An in-place install can replace an existing installation. Use a disposable test profile or a verified independent backup including media. The existing private SQLite backup does not preserve media and is not an automatic downgrade path.

## Try all five features together

1. In Tasks open the flag icon. Add a goal and two milestones with weights 2 and 3. Confirm the first to reach 40%. A completed task alone never changes that percentage.
2. Set an estimate and optionally link the goal in a task or habit editor. Create a 15-minute application due today, a 45-minute report planned today and due tomorrow, and a 20-minute Build habit. Leave longer work outside the budget.
3. Open Daily plan on the Dashboard. Set 90 minutes available and reserve 10. Regenerate and accept the 80-minute plan. Reorder with the arrow or tap an estimate to adjust it for this draft. An accepted revision preserves the original denominator.
4. Do next uses a 30-minute starting window. Tap the time to change it, or skip temporarily. Open the suggestion and complete it using the existing detail screen. After the application, 30 minutes should suggest reading and 50 minutes should suggest the report. The separate Suggested Next list omits accepted items.
5. Open Weekly review from Analytics or Daily Log. Monday begins each week. Previous weeks support reflection and saved revisions. Unfinished eligible items can be brought into the current draft. Original follow-through uses estimated minutes, independent of productivity points and elapsed time.

## Engineering notes

Schema 15 adds eight tables. Goal changes record dated snapshots. Profiles point to one task or habit. Plan headers, items, results and weekly reviews are append-only. New commands use the existing transaction runner. Results for active and original commitments follow source edits. Weekly totals combine original plan minutes and report measured score days separately. A review fingerprint includes daily summaries and goal evidence. An earlier correction can make a saved review stale without overwriting its reflection.

The planner is an ordered time budget. It cannot infer calendar availability. Free time and skipped actions reset on a day change. Overrides on a draft do not change the reusable estimate. Unaccepted drafts are local to the screen. There is no automatic inference of past goals, plans or unknown Android usage. Goal links and estimates are not part of task templates. On device, validate the populated upgrade, media, cold start, dashboard layout at high text scaling, rollover, reminder actions and permissions before adopting this branch.
