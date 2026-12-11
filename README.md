<div align="center">

<img src="docs/shine.gif" width="140" alt="A Misfit Shine lighting its ring of dots">

# Shine On!

**Your original Misfit Shine, working again.**<br>
A native macOS menu bar app. No account, no cloud, no subscription.

[Install](#install) · [Features](#features) · [How it compares](docs/coverage.md) · [Protocol](docs/protocol.md) · [Command line](#command-line) · [Status](#status-and-limits)

<br>

<img src="docs/tour.gif" width="520" alt="A tour of the app, one view at a time: your day, steps and goal, rings and sleep, a week, totals, weight, the calendar and personal bests">

<sub>A tour of the app. Most views use made-up data; the last is a real Shine.</sub>

</div>

<br>

Misfit's servers have gone, and with them the app that made the Shine useful. Shine On!
talks to the tracker directly over Bluetooth, keeps everything in one SQLite file on
your Mac (`~/Library/Application Support/shineon/shineon.sqlite`), and rebuilds what
the official app showed, with a few extras.

## Install

```sh
./scripts/install.sh          # sign, build, install in /Applications and start
```

The first run creates a self-signed certificate in your login keychain, so that macOS
asks for Bluetooth access only once. To build without installing:

```sh
./scripts/build-app.sh && open build/Shine.app
```

Click the ring-of-dots icon in the menu bar, open settings (the gear), choose
**Add a Shine**, tap the tracker, and register it. The pencil beside a name renames it.
**Sync now** also makes the tracker play an animation; background syncs are silent.

## Features

How this compares with the official app is in [docs/coverage.md](docs/coverage.md).

| | |
|---|---|
| **Day to day** | Steps by day, week, month, year or all time; click a bar to open that day or month. A daily goal in steps or points, set by clicking the ring, with past days keeping the goal they had. The week as seven rings, your streak, and what it would take to finish today's goal. A timeline of the day. Today against your usual pace. Copy any day as a picture. |
| **Sleep** | Detection with a graph of the night, a sleep goal and weekly summaries. A trip to the toilet (under 100 steps, up to 90 minutes) does not end the night. Rest under 75 minutes counts for half and never as deep. A quiet evening is not counted: the night starts when you settle into bed and ends when you get up. Time the tracker was off is greyed out. Movement in bed is not counted as steps. A quiet stretch is offered as sleep when no night is found. A triple tap while idle marks your night: tap when you go to bed and again when you wake. One when you are active (over 200 steps within 10 minutes either side) tags the exercise instead. |
| **Activity** | Detection with intensity, with a lighter "short walk" for about 300 steps or more over 3 minutes, and triple-tap tagging. Add, correct or delete sleep and activities, and undo it again. |
| **History** | A calendar of the last 20 weeks shaded by progress. Weekly, monthly and yearly summaries. Personal bests, busiest day and usual bedtime. Distance and calories from your height and weight. |
| **Body** | A weight log with a goal and graph, and a simple food log. Metric or imperial height and weight, and kilometres or miles, chosen separately. |
| **The tracker** | Several trackers, each with its own name, goal, tap display and triple-tap setting. Battery level and a forecast of how long the cell will last. Recordings made after a battery change are re-dated. |
| **The app** | The menu bar icon spins while syncing and can show your progress. Optional notifications. No automatic syncs overnight, so the tracker records sleep undisturbed. Keyboard shortcuts: ⌘R sync, ⌘, settings, ⌘[ back, ⌥⌘← and ⌥⌘→ to move through time. |
| **Your data** | A daily backup (the last 14 are kept), backup export and import, and CSV export of minutes and daily summaries, all under Settings > Your data. Nothing leaves your Mac. |

## Status and limits

Tested on a Shine with firmware `SH0.1.3x`: setting the clock, turning on the clock
display (without which a tap shows no time), reading battery, goal and points,
downloading activity files and erasing them. Of the tracker's light patterns, only the
sync animation is accepted on that firmware.

When 10 files have built up on a tracker, a sync erases all but the oldest, after
confirming each one is stored byte for byte. Erase removes the newest file first, so
the file count is checked again immediately before and after every erase.

**Sleep, activity and distance are provisional.** They follow the official app's
methods as recovered by static analysis, and pass hand-derived test vectors, but have
not been compared with the official app's results. One deliberate change: the official
app treated any two hours of stillness as the tracker not being worn, whereas here it
must also read like a tracker lying on a table, so that still sleepers keep their
night. A sleeper who hardly stirs at all (less than about once in 45 minutes) may
still be missed; the app then offers the quiet stretch for you to accept.

**Shine 2.** A Shine 2 must first be paired in System Settings > Bluetooth (macOS
asks when it first connects). Once paired it stays connected and no longer advertises,
so **Add a Shine** lists it as "(paired)" rather than waiting for a tap. Its recordings
(format 0x13) are read and erased like the original's. Its settings card adds what the
official app offered for it: **Show my Shine**, one **alarm** (once or every day, with
"wake me up early" by up to 30 minutes) and the **move reminder** (active hours and
20 to 120 minutes still). The tracker can't report these back, so the app sends them at
every sync, as the official app did. The triple-tap activity is sent to it too. Call,
text and app alerts came from the phone in the official app and have no Mac equivalent yet. See [docs/shine2-notes.md](docs/shine2-notes.md).
Any other model only has its clock set and its recordings copied.

## For developers

The tracker needs no cloud, and anyone can talk to it. [docs/protocol.md](docs/protocol.md)
writes down everything learned from reverse engineering it: how to find and connect to
a Shine, every command and file format, how to sync and erase safely, and how sleep,
activity, distance and calories are worked out. Each fact says whether it was seen on
hardware or only read from Misfit's code. It is meant to be enough to build an Android
or iPhone app. [docs/shine2-notes.md](docs/shine2-notes.md) has what is known about the
Shine 2.

## Command line

<details>
<summary>The <code>shined</code> tool, and drawing the interface without a tracker</summary>

```sh
swift run shined discover   # dump the GATT table
swift run shined sync       # set the time and download data from the next Shine
swift run shined time       # read the watch clock without changing it
swift run shined export DIR # write each tracker's history as CSV
swift run shined lights     # play each light pattern and report which are accepted
swift run shined report     # a day's sleep result and the movement behind it
swift test
```

For work on the interface without touching your own history or the radio, debug builds
draw every screen to PNG files from the folder named by `SHINE_DATA`:

```sh
SHINE_DATA=/some/copy SHINE_PREVIEW=/some/output swift run ShineMenu
```

</details>

## Credits

Protocol details come from disassembly of Misfit's Android SDK
([codlab/misfit-sdk](https://github.com/codlab/misfit-sdk)) and static analysis of the
official app 2.20.1; see `Sources/ShineKit/Protocol.swift`. Shine On! is an independent
project and is not affiliated with Misfit or Fossil.
