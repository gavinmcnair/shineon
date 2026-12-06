# shineon

A macOS menu bar companion for original Misfit Shine activity trackers. No cloud:
everything stays on this Mac, in
`~/Library/Application Support/shineon/shineon.sqlite`.

<p align="center">
  <img src="docs/screenshot.png" width="320" align="top" alt="Day view: steps today, a goal ring, a graph by hour, last night's sleep, distance and calories">
  &nbsp;&nbsp;
  <img src="docs/screenshot-week.png" width="320" align="top" alt="Week view: steps for the week with a bar for each day">
</p>

<p align="center">
  <img src="docs/demo-day.png" width="260" align="top" alt="A full day: goal ring, graph, distance and calories, the week as rings, last night's sleep and the day's timeline">
  &nbsp;&nbsp;
  <img src="docs/demo-week.png" width="260" align="top" alt="A week: totals, sleep against its goal and weight">
  &nbsp;&nbsp;
  <img src="docs/demo-history.png" width="260" align="top" alt="All time: steps by month, a calendar of recent weeks and personal bests">
  <br><em>Day, week and all-time views, shown with made-up data.</em>
</p>

## Run

    ./scripts/install.sh          # sign, build, install in /Applications and start

The first run creates a self-signed certificate in your login keychain, so that macOS
asks for Bluetooth access only once. To build without installing:

    ./scripts/build-app.sh && open build/Shine.app

Click the menu bar icon, open settings (the gear), choose **Add a Shine**, tap the
tracker, and register it. The pencil beside a name renames it.
The graph shows steps by day, week, month, year or forever.
**Sync now** also makes the tracker play an animation; background syncs are silent.

## Command line

    swift run shined discover   # dump the GATT table
    swift run shined sync       # set the time and download data from the next Shine
    swift run shined time       # read the watch clock without changing it
    swift run shined export DIR # write each tracker's history as CSV
    swift run shined lights     # play each light pattern and report which are accepted
    swift run shined report     # a day's sleep result and the movement behind it
    swift test

For work on the interface without touching your own history or the radio, debug builds
draw every screen to PNG files from the folder named by `SHINE_DATA`:

    SHINE_DATA=/some/copy SHINE_PREVIEW=/some/output swift run ShineMenu

## Status

Tested on a Shine with firmware `SH0.1.3x`: setting the clock, turning on the clock
display (without which a tap shows no time), reading battery,
goal and points, downloading activity files and erasing them.

When 10 files have built up on a tracker, a sync erases all but the oldest, after
confirming each one is stored byte for byte. Erase removes the newest file first, so
the file count is checked again immediately before and after every erase.

## Features

See [docs/coverage.md](docs/coverage.md) for how this compares with the official app.

**Day to day**
- Steps by day, week, month, year or all time; the day graph can show the official
  app's points per quarter hour instead
- A daily goal in steps or points, set by clicking the ring; past days keep the goal
  they had
- The week as seven rings, your streak, and what it would take to finish today's goal
- A timeline of the day: waking, activity, goal reached, streaks, weight, food and
  clock changes after travel
- Today compared with your usual pace; copy any day as a picture

**Sleep and activity**
- Sleep detection with a graph of the night, a sleep goal, and weekly summaries
- Activity detection with intensity, and triple-tap tagging
- Movement during a night's sleep is not counted as steps, unless 20 or more come
  within a few minutes (as on a trip to the bathroom)
- A trip to the toilet (under 100 steps, up to 90 minutes) does not end the night; the
  time awake is taken off it. Rest of under 75 minutes, as when lying in bed before
  sleep, counts for half and never as deep
- A quiet stretch is offered as sleep when no night is detected
- Add, correct or delete sleep and activities, and undo it again; correcting a night
  shows the movement around it
- Weight log with a goal and graph, and a simple food log

**History**
- Distance and calories, once you enter your measurements in Settings
- A calendar of the last 20 weeks, shaded by progress; click a day to open it
- Weekly, monthly and yearly summaries; personal bests, busiest day and usual bedtime
- Metric or imperial height and weight, and kilometres or miles, chosen separately

**The tracker and the app**
- Several trackers, each with its own name, goal, tap display and triple-tap setting
- Battery level and a forecast of how long the cell will last
- Recordings made after a battery change, before the next sync, are re-dated
- The menu bar icon spins while syncing, and can show goal progress and steps
- Optional notifications for a reached goal, last night's sleep and a low battery
- No automatic syncs overnight (hours of your choosing), so the tracker records sleep
  undisturbed
- Keyboard: ⌘R sync, ⌘, settings, ⌘[ back, ⌥⌘← and ⌥⌘→ to move through time
- A daily backup (the last 14 are kept), backup export and import, and CSV export of
  minutes and daily summaries, all under Settings > Your data

Distance, calories, activity and sleep follow the official app's methods as
recovered by static analysis, with one deliberate change: the app treated any two
hours of stillness as the tracker not being worn, whereas here it must also read
like a tracker lying on a table, so that still sleepers keep their night. A
sleeper who hardly stirs at all (less than about once in 45 minutes) may still be
missed; the app then offers the quiet stretch for you to accept. The methods pass
hand-derived test vectors, but have not been compared with the original app's
results; treat sleep in particular as provisional.

On `SH0.1.3x` only the sync animation of those light patterns is accepted.

A Shine 2 has not been tried. Until it has, any tracker whose serial doesn't start
`SH` only has its clock set and its recordings copied: nothing else is written and
nothing is erased. See [docs/shine2-notes.md](docs/shine2-notes.md) for what static
analysis suggests, and the order to test it in.

Protocol details come from disassembly of Misfit's Android SDK
(<https://github.com/codlab/misfit-sdk>) and static analysis of the official app 2.20.1; see `Sources/ShineKit/Protocol.swift`.
