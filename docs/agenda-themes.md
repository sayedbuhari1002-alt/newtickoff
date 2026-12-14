# Agenda and themes

The Today page uses the existing V4 local day. Open Daily plan to set a budget and estimates, then use Set start time on any draft row. Use Anytime to remove its clock time. Accept or save the draft to publish the schedule. The date strip still browses history and the planner edits today only. A time block is a local calendar interval. It does not create an alarm, start a focus session or change a deadline.

- Adjacent blocks are allowed. Overlaps and end times after midnight are rejected.
- The first and latest revisions keep independent start times. The optional startMinute lives in the immutable plan item JSON alongside the completion rule, so schema 15 and untimed records remain usable. Replanning clears elapsed start times from the proposed remaining day.
- Today shows accepted work once. Other due tasks and habits stay in their dashboard sections. The original plan stays available for review. Existing section visibility and saved order still apply.
- Today, Tasks, Create, Habits and More share a navigation bar. More opens Productivity, Notes and expenses, Goals, Focus, Analytics, Themes and Settings.
- In More → Themes, choose Obsidian, Kingdom, Arena, Command, Ocean or Porcelain. Signature uses the theme’s default brightness. System follows the platform. Switch themed wording off to keep standard labels.
- Open a goal and choose Pin to Today. Without a pin the first unfinished active goal appears. Artwork stages follow weighted completion at 0, 25, 50, 75 and 100 percent. Editing weights or undoing milestones can change the stage. A missed day cannot.
- Stage illustrations are local Flutter drawings. There is no separate currency, leaderboard or scoring path. Navigation, form fields and destructive actions retain standard wording.

## Device checks

Use an isolated Android test profile. Upgrade a populated V4 install, verify an untimed plan, then save and revise timed work. Check the original in review, switch themes during a paused timer, test light and dark system changes on resume and reopen the app. Verify large text, narrow screens, TalkBack, the keyboard, home widgets, Android reminders and existing media before release.
