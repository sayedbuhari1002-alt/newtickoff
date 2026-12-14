# Tazkiyane V4 development build

Start focus from a task or habit. Settings includes focus history and insights, weekday goals and encrypted backups. The daily planner offers a revised draft for the remaining day. Review the draft and save to commit changes.

## Data and behavior

- Schema 15 stores focus runs and dated weekly preferences in app_settings. There is one active run. UTC intervals exclude pauses, and local day boundaries split totals. A countdown caps recorded time. Reopen the app to save the session. Saving time does not complete a task or award points.
- Mark a session as finished work only when it represents the estimated work. After three comparable finished sessions of at least one minute, suggestions apply the median actual-to-estimate ratio of up to twelve samples, bounded to half through double. Habits match by ID and tasks by category or, when uncategorized, title.
- Repeated postponement flags use manual deferrals of open tasks. They cannot determine intent. Usage warnings depend on Android usage access and refresh in the app. They do not block apps or fire background alarms.
- A blank weekday inherits the default. Zero schedules rest. Weekly preferences apply going forward. Date-specific point targets take priority for scoring.
- Export a password-protected .tzk file to a location you control. Keep the password separately. No recovery service exists. The archive includes database records and referenced media. It requires a matching schema and has a 32 MiB limit. Restore replaces local records after confirmation. Files are staged under new names and previous media can remain on disk. Android permissions are device-specific.

## Android acceptance checks

Use a separate test profile. Upgrade a populated V3 installation and compare prior scores and plans. Pause, restart, resume and save a run. Compare partial and finished sessions. Check rest-day reminders and a revised plan after midnight. Refresh usage with and without permission. Export photo and audio notes, restore on another test installation, then verify media playback, wrong-password rejection and unchanged records after cancellation.
