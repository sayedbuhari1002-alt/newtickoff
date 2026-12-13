# Tazkiyane architecture-v2

This branch keeps the existing application ID, Flutter package, media paths, release signing workflow and tickoff.db. It upgrades schema 12 through 13 to 14. Use a test installation with replaceable data. An older APK may be unable to read schema 14. Keep a verified pre-upgrade backup, including media, before testing an in-place upgrade.

## Implementation map

| Responsibility | Location |
|---|---|
| Command serialization, private working copy and publication | lib/state/app_state.dart |
| One handler group per feature | lib/state/*_commands.dart |
| Scoped Riverpod subscriptions | lib/state/feature_queries.dart |
| Dated score queries and serialized breakdowns | lib/state/score_book.dart |
| Habit outcomes and dated schedule selection | lib/domain/logic/habit_engine.dart |
| Task credit, recommendations and interval sweep | lib/domain/logic/productivity_engine.dart |
| Transaction-scoped adapters, successor reservations and reminder queue | lib/data/repositories/sqlite_app_repository.dart |
| Fresh install and sequential upgrades | lib/data/database/app_database.dart |
| Usage capture and local notification transport | lib/data/services |
| Acceptance and upgrade inventories | docs/routes.csv and docs/migration.csv |

## Write and read rules

The existing provider is a compatibility facade. Commands wait for previous commands, then read the newest snapshot. Nested operations reuse the same transaction-bound repository. Only a successful SQLite commit publishes the working copy. Platform calls run afterwards. Interrupted reminder jobs are retried on startup. Notification payloads carry a task version so a stale action opens the detail view. Android delivery still depends on platform permissions and scheduling.

Save the original habit rules on first edit, then keep the final definition for each effective day. Open-day scoring uses current task and habit inputs. Affected dates receive an append-only score revision when their breakdown changes. Closed days prefer stored breakdowns. Explicit backdated edits recompute affected days. The target remains a separate dated query. A missing revision falls back to available activity and completion evidence. Versions before this migration may lack rules or successor relationships. The application never guesses relationships from matching titles.

Automatic usage refresh is restricted to the open day. The requested date, generation and rules are checked again before replacement. Missing events and decreasing coverage retain previous evidence. Screen time and chargeable intervals are separate measurements. Equal rates have a stable tie-break. Previously recorded legacy assignments remain outside the score.

## Reviewing past dates

On the SQLite path, edits to past habit inputs, manual distraction logs and target overrides show the affected day, displayed score, deficit, goal and remaining points. A dry run executes the same command in a transaction that is always rolled back before asking for confirmation. Cancellation leaves no receipt, score, alarm or saved input. A concurrent change invalidates the preview and requires a fresh review. Notes retain their existing editor and do not affect points.

## Retry and upgrade safety

Habit input commands, task progress, completion, postponement and subtask toggles accept a stable action ID. Reuse it when resubmitting the same request. SQLite records the ID and a SHA-256 digest of the ordered input values inside the write transaction. Replaying the same request has no effect. A changed payload raises a conflict. A new tap gets a new ID. Notification completion derives its ID from the task and expected version. Alarm calls are ordered per subject to prevent an older schedule from overtaking cancellation.

Before upgrading a file-backed database, bootstrap checks database integrity, checkpoints any write-ahead log and closes SQLite. It verifies a private copy against the original SHA-256 digest before reopening for migration. Failure stops the upgrade. The copy stays beside the database under a versioned name. It contains personal data, and uninstalling the app may erase both copies. It does not copy media. There is no automatic restore. A developer should check the digest, version and integrity of a copy in a separate location before attempting recovery.

## Verification

Run the existing Build Android APK workflow. It prepares the Android project, performs static analysis, runs unit, widget, SQLite and migration suites, builds a release APK and checks its certificate. The large synthetic test uses 100,000 foreground sessions spread over one year. It checks totals and caching, not phone frame times.

Exercise the route and migration inventories on a signed test installation. Verify launch after reboot, alarm grant and denial, usage access, switching dates during a refresh, crossing midnight, habit and task edits, journal recordings and widget updates. Reconcile the source and upgraded counts, stored files and income and expense totals in paise. Test a forced restart during a save and compare the next launch with the last committed state.

## Remaining boundaries

The migration is additive. There is no automatic downgrade or retroactive repair of missing Android evidence. A local calendar date keys history. Travel across time zones still needs device validation. The compatibility facade loads the underlying collections at startup. Scoped queries and indexes reduce repeated work, but the cold start still scales with history. The existing Android widget and notification APIs are best effort. A plugin reporting success cannot guarantee the OS will display an alert.
