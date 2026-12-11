# What the official app did, and what this one does

Compared by static reading of Misfit for Android 2.20.1, limited to what applies to
an original Shine. Nothing here has been checked against the official app running.

## Covered

| Area | Here |
|---|---|
| Daily goal | Points or steps, presets, past days keep their goal |
| Progress | Goal ring, week rings, streaks, what is left to reach today's goal |
| Day | Hourly steps, points per quarter hour, a timeline of the day |
| History | Week, month, year, all time; personal bests; a 20-week calendar |
| Sleep | Detection, stages, quality, sleep goal, add, correct, delete |
| Activity | Detection, intensity names, triple-tap tagging, type list including yoga and dancing, add, correct, delete |
| Distance and calories | Same formulas; resting calories also given as food |
| Weight | Log, goal, graphs, metric or imperial |
| Food | Time and name |
| Watch settings | Clock display, what a tap shows, tagging, goal, time zone |
| Care | Battery level and forecast, wearing and tagging tips, several trackers |
| Travel | Clock changes shown in the timeline |
| Sharing | A day copied as a picture |

## Beyond it

No account or server, backup and import, daily automatic backups, CSV export,
re-dating of recordings after a battery change, optional notifications, progress in
the menu bar, overnight syncs held back, and an offer of a likely night when none is
detected.

## Differences and gaps

| Item | Official app | Here | Why |
|---|---|---|---|
| Sleep goal | Appears to count the whole session, wakefulness included | Counts time asleep | Seems the truer measure; not confirmed either way |
| Stillness of two hours or more | Taken as not worn | Only if it also reads like a table | Kept still sleepers from losing nights |
| Days after travel | Grouped by the zone in force that day | Grouped by this Mac's current zone | Not built |
| Triple tap as "sleep" | Offered as a choice of what a tap means | Worked out from what you are doing: idle in the evening it starts your night, idle in the morning it ends it, and when you are active (over 200 steps within 10 minutes either side) it tags the exercise | Better evidence than stillness |
| Activity points entered by hand | Worked out by the server | Uses the tracker's recorded points | Server is gone |
| Calories for one activity | Shown | Not shown | Method is in native code |
| Swimming laps | Speedo Shine only | Not built | Needs that hardware and its native algorithm |
| Food pictures | Optional | Not built | Little use |
| Age | From date of birth | From birth year | At most a small calorie difference |
| Showing the tracker | Its own button | "Make it light up" also syncs | Not built separately |
| Short walks | Below 125 raw points, nothing | From 75 raw points (about 300 steps) over 3 minutes, shown as a short walk | Small walks are worth seeing |
| Steps while asleep | Not known | Left out of step and point totals unless 20+ within 3 minutes | Rolling over registers as steps |
| Short walks in the night | Not known | Under 100 steps between two good stretches of sleep do not end it | Toilet trips are normal |
| Short rests | Counted in full | Under 75 minutes counts half, never deep | Getting to sleep and waking take time |
| Quiet evenings | Counted as sleep if long enough | The night starts after you settle, and ends when you get up and walk | Sitting at a laptop reads like sleep |
| Tracker taken off | Not shown | Greyed on the day graph, listed in the day, never counted as sleep | Quiet is not the same as unworn |
| Firmware update | Downloaded from the server | Never attempted | No trusted image, and a failure could brick it |

## Gone with the servers

Accounts, restore from the cloud, friends and leaderboards, third-party links,
help articles, and anything for other Misfit hardware (alarms, inactivity and phone
alerts, buttons, heart rate, GPS).

## Not yet proven on hardware

Sleep, activity and distance results have not been compared with the official app's.
A Shine 2 (firmware S21.1.15r) has been read: 130 files in format 0x13, all parsed and continuous. Its settings writes and erase order are still to be watched; see [shine2-notes.md](shine2-notes.md).
