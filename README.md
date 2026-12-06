# shineon

A macOS menu bar companion for original Misfit Shine activity trackers. No cloud:
everything stays on this Mac, in
`~/Library/Application Support/shineon/shineon.sqlite`.

<p align="center">
  <img src="docs/screenshot.png" width="320" align="top" alt="Day view: steps today, a goal ring, a graph by hour, distance and calories">
  &nbsp;&nbsp;
  <img src="docs/screenshot-week.png" width="320" align="top" alt="Week view: steps for the week with a bar for each day">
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
    swift test

## Status

Tested on a Shine with firmware `SH0.1.3x`: setting the clock, turning on the clock
display (without which a tap shows no time), reading battery,
goal and points, downloading activity files and erasing them.

When 10 files have built up on a tracker, a sync erases all but the oldest, after
confirming each one is stored byte for byte. Erase removes the newest file first, so
the file count is checked again immediately before and after every erase.

## Features

- Several trackers, each with its own name, daily goal, tap display and triple-tap setting
- Steps by day, week, month, year or all time
- A daily goal in steps or points, set by clicking the ring
- The menu bar icon spins while a sync is running
- Distance and calories, once you enter your measurements in Settings
- Metric or imperial height and weight, and kilometres or miles, chosen separately
- Activity detection, with triple-tap tagging
- Sleep detection, with deep and light sleep
- Backup export and import, and CSV export (empty minutes left out), under
  Settings > Your data

Distance, calories, activity and sleep follow the official app's methods as
recovered by static analysis. They pass hand-derived test vectors, but have not
been compared with the original app's results; treat sleep in particular as
provisional.

On `SH0.1.3x` only the sync animation of those light patterns is accepted.

Protocol details come from disassembly of Misfit's Android SDK
(<https://github.com/codlab/misfit-sdk>) and static analysis of the official app 2.20.1; see `Sources/ShineKit/Protocol.swift`.
