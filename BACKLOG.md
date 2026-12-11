# Backlog

Outstanding work, roughly in priority order. Values in behaviour rules are first
guesses to be tuned against real nights and days.

## Bugs

- **Sync icon doesn't spin for tap-started syncs.** Reported for long syncs. On 11 Dec
  menu bar captures showed it spinning for automatic syncs and for clicked syncs with
  the panel open. Part of the report was the Shine 2's "syncing" chase running on after
  the sync (now stopped at the end of each sync). Recheck during a long sync.
- **Recordings from a reset clock.** A tracker that lost power restarts its clock at
  2013-03-20 and records from there until it is next set. If that happened on an
  earlier battery, nothing can re-date it later. One second Shine 1 brought back about
  18 days of zero-step minutes dated March–April 2013. Decide whether to hide or drop
  such files (zero steps, dated from the reset epoch), and whether to ask first.
- **Never import zero-step recordings.** A file (or a long stretch) with no steps at
  all is a tracker lying unused, such as in a drawer, and should not enter history,
  whatever its date. Keep it in `raw_files` so nothing is lost, but don't turn it into
  minutes. Judge per file or per stretch of hours, not per minute: most sleep minutes
  have zero steps, and sleep detection needs them. Then remove the zero-step 2013
  minutes already imported from the second Shine.
- **`data_through` for the second Shine reads 2013-04-08** although its minutes run to
  January 2014. Check how it is worked out when files arrive out of order.
- **"0 steps" report (6 Dec).** The user saw 0 steps once; the data was intact. Never
  reproduced. Suspect a transient while the sleep mask rebuilds after launch.

## Hardware to verify

- **Firmware `0.0.50r`** (second Shine 1): download, clock and erase work. Goal, clock
  display and triple-tap writes are untested on it.
- **Shine 2.** Download and format 0x13 verified (130 files). Still to watch on it:
  settings writes, which file erase removes, light patterns and colours (`02 0e 04`
  colours 0-5), vibration, alarm and move reminder. No reset, OTA or licence commands.
- **Triple taps for sleep.** The bedtime and wake-up tap flow has not been tried on a
  real night (triple tap must be enabled for the tracker in Settings).

## Sleep and activity

- **Sleep quality reads 97–100 most nights.** The formula and constants match the
  original app; about 70% of sleep is classed deep (restful), which drives it up.
  Review the deep/light split over a week of real nights before changing it.
- **Bedtime rule risk.** The night starts after the last bout of movement before 02:00.
  Someone who falls asleep early and is then up and about before 02:00 loses the
  earlier sleep. Watch for it in real nights.
- **Unworn detection** catches only stretches reading at the table noise floor for 45
  minutes or more. One evening the tracker was off longer than was detected. Tune
  with the user's notes of when it was off.
- **Lying awake in bed** still reads as sleep. Wake taps and the pencil are the fixes
  for now; a rule may be possible.
- Compare sleep, steps, distance and activities with what actually happened.

## Features not built

- Grouping days by the time zone they were lived in.
- Swimming laps.
- Photos for food entries.
- Sync between Macs (iCloud or a shared folder); the user hasn't decided.
