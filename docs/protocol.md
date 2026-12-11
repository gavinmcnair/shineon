# The original Misfit Shine: what we learned

Everything needed to talk to an original Misfit Shine from your own code, such as an
Android or iPhone app, a Linux tool or a Home Assistant integration. The Misfit cloud
is gone, but the tracker never needed it: all of this happens over Bluetooth Low Energy
between the tracker and whatever is nearby.

Shine On! is a working reference. The byte layouts below are implemented in
[`Sources/ShineKit/`](../Sources/ShineKit/), and the tests in
[`Tests/`](../Tests/) hold hand-derived vectors.

## How sure are we?

Each fact is tagged with where it comes from.

| Tag | Meaning |
|---|---|
| **[H]** | Seen working on a real original Shine (firmware `SH0.1.3x`). |
| **[R]** | Read from Misfit's Android SDK or the official app 2.20.1 by static analysis, not tried on hardware. |
| **[I]** | Inferred. Treat as a hypothesis. |

All integers are **little-endian**. Bytes are in hex.

Sources: Misfit's Android SDK ([codlab/misfit-sdk](https://github.com/codlab/misfit-sdk)),
the official Android app 2.20.1 decompiled with jadx, the community notes linked from
[AGENTS.md](../AGENTS.md), and our own captures. Raw hex of every packet in both
directions goes to `~/Library/Application Support/shineon/logs/menu.log`, which is the
fastest way to see the protocol in action.

## 1. The tracker

- EFM32 Gecko microcontroller with a TI CC2541 Bluetooth chip, powered by a CR2032 coin
  cell [SparkFun's teardown].
- It advertises only briefly after a physical tap, to save the battery. Scan, find it,
  **stop scanning at once**, connect, sync, disconnect. Never poll continuously [H].
- A new battery restarts its clock years in the past. See [section 8](#8-the-clock-after-a-battery-change).
- It keeps recordings in small files in its own memory until they are erased
  ([section 6](#6-file-transfer)).

## 2. Finding it

**Advertisement** [H]. The manufacturer data (AD type `0xFF`) is 12 bytes:

| Bytes | Meaning |
|---|---|
| 0-1 | Varies between trackers (`DF 00` on one Shine 1, `BE 00` on another), so not a fixed company id; ignore it |
| 2-11 | The serial number as 10 ASCII characters, e.g. `SH0xxxxxxx` |

So a tracker can be recognised and told apart from others **without connecting**. The
official app also lists the Misfit service among the advertised services [R]. The
local name is not used for matching.

**Serial numbers** [R]. An original Shine starts `SH`. A Shine 2 starts `S2`. The 4th
character of a Speedo Shine 2 is `S`.

**No pairing** [H]. On macOS the Shine is never paired or bonded in System Settings;
an ordinary unbonded connection works. A "Bluetooth Pairing Request" dialog means
something unexpected is happening. The official Android app bonded only if reading the
serial number failed with "insufficient authentication", and removed bonds before
reconnecting, so it never relied on one [R].

## 3. GATT table

Standard services [H]:

| Service | Characteristics |
|---|---|
| Generic Access `1800` | Device name `2A00` (typically "Shine"), appearance `2A01` |
| Device Information `180A` | Model `2A24`, serial `2A25`, firmware `2A26` (e.g. `SH0.1.3x`), hardware `2A27` |

The Battery Service `180F` is **not** used; read the battery with a command instead.

Misfit's service [H]:

| UUID | Name here | Used for |
|---|---|---|
| `3DDA0001-957F-7D4A-34A6-74696673696D` | service | |
| `3DDA0002-…` | **command** | get/set commands and their replies |
| `3DDA0003-…` | **file control** | file list/get/erase requests and transfer status |
| `3DDA0004-…` | **file data** | file contents |

(The last six bytes, `74696673696D`, are the ASCII text `tifsim`: "misfit" backwards.)
Subscribe to notifications on all three
before sending anything. A write to the command characteristic uses a normal write if
the characteristic allows one.

## 4. Commands

Written to the **command** characteristic. Byte 0 is `01` get, `02` set, or `03` reply
(replies arrive as notifications). Byte 1 is the parameter.

| Purpose | Request | Reply | Status |
|---|---|---|---|
| Get time | `01 04` | `03 04` u32 seconds, u16 ms, i16 tz minutes | [H] |
| Set time | `02 04` u32 UTC seconds, u16 ms, i16 offset from UTC in minutes (including daylight saving) | none; read it back | [H] |
| Get goal | `01 05` | `03 05` u32 | [H] |
| Set goal | `02 05` u32 | none; read it back | [R] |
| Get points today | `01 06` | `03 06` u32 | [H] |
| Set points (writes the ring) | `02 06` u32 | | [R] |
| Get battery | `01 08` | `03 08` percent | [H] |
| Get clock display | `01 07 02` | `03 07` value | [H] |
| Set clock display | `02 07 02` mode: 0 off, 1 on, 2 clock first | | [H] |
| Get/set triple tap | `01 07 03` / `02 07 03` 0 or 1 | `03 07` value | [R] |
| Get/set tagging state | `01 07 09` / `02 07 09` 0 or 1 | `03 07` value | [R] |
| Play the sync animation | `02 f1 05` | none | [H] |

Notes:

- **Time.** Always send the zone offset including daylight saving. Without the clock
  display turned on (`02 07 02 01` or `02`), a tap shows no time at all [H].
- **Points and goals** are raw values held in the **upper 24 bits** of a u32: send
  `raw << 8`, read `u32 >> 8`. The numbers people saw in the Misfit app were
  **raw ÷ 2.5**. A shown goal of 1000 is a raw goal of 2500 [H, R].
- **Replies.** Match a reply by its first two bytes (`03` and the parameter), and ignore
  unrelated notifications. Time out after about 5 seconds.
- **Light patterns.** Only `02 f1 05` is accepted on `SH0.1.3x` [H]. The official app
  also has `02 0b 01 <n>` and `02 0e 04 …` animations; they are rejected on that
  firmware [H].
- **Hardware log.** A diagnostic dump can be read as file handle `0x0010` (below) [R].
  We save it before ever erasing.

### Do not guess at the `02 f1 xx` group

Only `02 f1 05` is a light pattern. Its neighbours include a **device reset**
(`02 f1 0a`) and **firmware update** (`02 f1 08`) [R]. Sending a firmware command
without a genuine image, or a reset exploratively, can brick a tracker. Do not fuzz this
group.

## 5. Settings worth knowing

- Shine On! sets three things: the **goal**, the **clock display** (what a tap shows)
  and **triple tap**. Write one, then read it back to confirm it took. Only the clock
  display has been confirmed on hardware; the other two are as the official app wrote
  them [R].
- The tracker keeps a running count of points today. Steps come from the activity
  files.

## 6. File transfer

Recordings live in numbered **files** on the tracker. Everything below is on the
**file control** characteristic for requests and status, and **file data** for content.

### Listing

Write `05`. The tracker replies on file control with `06 <status>` (status `00` is
success) and sends the list on file data: byte 0 is the **number of files waiting**,
bytes 1-4 are the total size. Example capture: `80 02 44 00 00 00` is "last packet,
2 files, 0x44 bytes in all" [H].

### Reading a file

Write 11 bytes:

| Bytes | Meaning |
|---|---|
| 0 | `01` get |
| 1-2 | **handle** |
| 3-6 | offset, 0 |
| 7-10 | length, `FF FF 00 00` (0xFFFF) |

Handles: activity files are **`0x0101` for the oldest** up to `0x0100 + count`; the
hardware log is `0x0010`. The reply on file control is `02 <handle u16> <status>`.
Reading a file erases nothing [R, H].

### Data packets

Each notification on file data is one packet:

| Byte | Meaning |
|---|---|
| 0 | Header: **bit 7 = last packet**, bits 0-5 = sequence number (wraps at 64) |
| 1… | Payload |

Concatenate payloads in order. The sequence must be consecutive, so a gap means a lost
packet: discard the transfer and retry. A transfer ends when **both** the last packet
and a status notification `08 …` on file control have arrived [H]. Allow about 10
seconds per transfer.

### Erasing

Write `03 00 01` (erase, handle `0x0100`). The reply is `04 00 01 <status>`, with `00`
meaning done [H].

**Erase removes the newest file first**, not the oldest [H]. So whatever the
count says, look again before every erase, because new files can appear. Our safe
procedure:

1. Download every file not already stored.
2. Check each against your database **byte for byte**.
3. Re-read the file count; if it changed, start over.
4. Erase one file, and read the count again to confirm it went down by exactly one.

Shine On! lets files build up to 10, then erases all but the oldest, which stays as a
reference for where stored data ends. Nothing is erased on a model that has not been tested.

## 7. Activity files

Each file is a header, a run of records, and a CRC. It describes one minute at a time.

### Header (16 bytes)

| Bytes | Meaning |
|---|---|
| 0-1 | Handle |
| 2-3 | **Format**: `0x11` or `0x12`; the Shine 2 writes `0x13` [H] (layout in shine2-notes.md section 7). `0x14` exists [R] and is not read |
| 4-7 | Total length of the file, including this header and the CRC |
| 8-11 | Start time, UTC seconds |
| 12-13 | Milliseconds |
| 14-15 | Time zone offset, minutes (signed) |

### Trailer

The last 4 bytes are a **CRC-32** (the usual zlib one) of everything before them. A
file whose length or CRC is wrong is a corrupt transfer.

### Records

Records begin at byte 16. Byte 0 of each record is a **marker** that fixes its length:

| Marker | Length | Meaning |
|---|---|---|
| `0`-`199` | 2 | **One minute.** See below. |
| `200`, `201` | 2 | **Gap**: byte 1 = minutes with no record (1-253) |
| `204` | 10 | **Clock was changed**: bytes 2-5 = the new time (UTC seconds). Following minutes continue from it. |
| `205` | 6 | Unknown, skipped |
| `206` | 4 | Unknown, skipped |
| `208`, `209` | | Never valid; treat as corrupt |
| `215` | 2 | **Triple tap summary**: the next minute record was a triple tap. Shine On! reads it as an exercise tag when over 200 steps fall within 10 minutes either side, and otherwise as a bedtime or wake-up mark |
| `220` | 6 | **One minute, wide counters**: u16 steps at +2, u16 points at +4 |
| anything else | 2 | Other taps, sessions or unknown; skipped |

Each minute record advances time by 60 seconds.

**One minute, format `0x11`:** steps = marker, points = byte 1.

**One minute, format `0x12`:** if the marker is **even**, as format `0x11`. If it is
**odd**, the record also carries *variance*, a measure of how much the tracker moved
within the minute:

```
steps    = marker & 0x0E
points   = byte1 & 0x03
variance = (byte1 >> 2) + ((marker >> 4) << 6)     // up to about 830
```

Records without variance count as 10000 (lots of movement).

Variance is what makes sleep detection possible. Measured on an unworn tracker lying
on a table, it reads 3 or less in 99.96% of minutes [H].

These are **raw points**. People saw **raw ÷ 2.5**.

## 8. The clock after a battery change

A fresh battery restarts the tracker's clock somewhere before 2015. Anything recorded
before the next sync is dated in that false past. Spot it: **drift** (tracker clock
minus yours, read before setting it) puts the tracker before 1 January 2015. After the
clock is set, add `-drift` to every timestamp in files dated before that cut-off. Files
dated afterwards are already right (a clock change record inside the file moves time
forward on its own).

## 9. A sync, in order

1. Scan, stop scanning on the first sighting, connect.
2. Read Device Information. Check the serial matches what you expect.
3. Subscribe to all three characteristics.
4. Read the clock. If it was far off, remember the drift. Set it, read it back.
5. Write any changed settings, reading back each.
6. Read battery, goal and points today.
7. List files. Download from the **newest backwards** until you reach one you already
   hold, so the radio only carries what is new.
8. Store everything only if the whole pass succeeded.
9. Optionally erase, as in section 6.
10. Disconnect cleanly.

A full sync takes a few seconds. Do not hold the connection open.

## 10. Turning minutes into things people understand

### Steps, points, distance, calories

- **Steps** are the sum of steps in the minutes.
- **Points** shown = raw ÷ 2.5.
- **Distance.** Per minute, stride length (as a fraction of height) grows with cadence.
  With `s` steps in the minute:

  ```
  k = 0.33                       s <= 80
  k = 0.33 + 0.002 * (s - 80)    81...140
  k = 0.45 + 0.0085 * (s - 140)  141...186
  k = 0.841 + 0.001 * (s - 186)  187...255
  k = 0.91                       256 and up
  distance = height_inches * sum(s * k) / 63360 miles
  ```

- **Calories** for a day (Mifflin-St Jeor resting energy, plus movement):

  ```
  resting = 10*kg + 6.25*cm - 5*age + (male ? 5 : -161)
  total   = 0.145 * rawPoints * (kg / 60) + 1.26 * hours * resting / 24
  total   = min(total, 0.5 * total + 0.925 * resting)
  ```

These came from the official app's code [R]. Distance and calories have not been
compared with the official app's results.

### Activity

A session is a run of minutes of sustained effort, judged on points with a decaying
score, merged when close together. It counts as an activity at **125 raw points**, and as a lighter "short walk" from **75** (Shine On!'s own addition).
Triple-tapping the tracker tags the session that follows (within 15 minutes) as a chosen
sport, and then different minimums and points per step apply (run 84 points, cycling
32 points at 0.375 points per step, tennis 32 at 1.25, and so on; see
`Activities.swift`) [R].

### Sleep

Sleep is found from variance, because someone asleep barely moves. The constants below
are from the official app's native code [R]; none has been compared with the official
app's results on a real night, so treat sleep as provisional.

- A minute is **quiet** when variance ≤ **50**.
- A minute is **resting** when more than 4 of the 9 minutes around it are quiet.
  Runs of resting under 5 minutes do not count.
- A resting minute is **deep** when its disturbance, the sum of
  `0.980199^(distance²)` over non-quiet minutes within 9 minutes either side, is
  under **1.00265**. Otherwise **light**. Deep runs under 5 minutes become light.
- Everything else is **awake**; awake runs under 5 minutes become light.
- A night must start between **19:00 and 05:00**, contain **150 to 1200** minutes
  asleep and be at least **60%** asleep. A wake of 60 minutes, or 20 with more than one
  step a minute on average, ends it.
- Quality (0-100) is `((s + s/t + d + d/t - sqrt(penalty)) * 7.4074)`, where `s` is
  hours asleep, `d` hours deep, `t` the length in hours, and the penalty sums
  `(awake hours)²` for each wake.
- **Not worn:** the official app treated 121 or more still minutes in a row as the
  tracker lying unused.

Where Shine On! **differs** from the official app, on purpose:

1. **Still sleepers.** A very still sleeper trips the 121-minute rule and loses their
   night. Here the stillness must also look like a tracker on a table (variance of 3 or
   less in at least 90% of a 15-minute window), because worn trackers mostly read
   higher.
2. **Walks in the night.** Under 100 steps over up to 90 minutes between two good
   stretches of sleep does not end the night; the time awake comes off it.
3. **Short rests.** An unbroken rest under 75 minutes counts for half and never as
   deep.
4. **Steps in bed** (movement while asleep) are left out of step totals unless 20 or
   more come within a few minutes.
5. **Bedtime.** The night starts after the last bout of movement (10 restless minutes,
   variance over 50, within 20) between 19:00 and 02:00 that has 4 hours of night
   after it. Quiet evenings read the same as sleep; getting into bed does not.
6. **Getting up.** A morning walk of 100 steps within 20 minutes, after 4 hours, ends
   the night if less than 80 minutes of it would follow.
7. **Not worn.** At least 45 minutes without steps in which 80% of the minutes around
   each read variance 2 or less. In storage the tracker reads 2 or less in 99% of
   minutes; a still sleeper mostly reads 3 or more [H]. Such time is never sleep.

## 11. Building an app on a phone

What carries over, and what to watch:

- **Android.** Use the platform's BLE APIs; a foreground service for the sync. Do not
  bond. Request the Bluetooth scan and connect permissions at runtime. The official app
  filtered scans on the service UUID; Shine On! scans without a filter and matches the
  manufacturer data. Read the serial from it, and stop scanning at once.
- **iOS.** CoreBluetooth, as Shine On! does on the Mac (see
  `Sources/ShineKit/ShineBLEManager.swift`). `NSBluetoothAlwaysUsageDescription` is
  required. A tracker advertises only briefly after a tap, so a sync needs the user to
  tap it.
- **Everywhere.** One connection at a time. Wait for each reply before the next request.
  Treat every transfer as untrusted until its length and CRC check out. Store the raw
  files as well as what you derive from them, so analysis can be redone later.
- **Never** send reset, firmware or other unexplained commands.
- **Do not** write to a model you haven't tested. Shine On! only sets the clock and
  copies data from a tracker whose serial doesn't start `SH`.

## 12. What we don't know

- The meaning of markers `205` and `206`, and of some format `0x12` details.
- Whether settings other than goal, clock display and triple tap exist on `SH0.1.3x`.
- Behaviour on other firmware revisions. Verify the discovered service and
  characteristics before changing any command payload.
- Everything about the Shine 2, which has different capabilities, activity formats
  `0x13`/`0x14`, alarms and notifications. See [shine2-notes.md](shine2-notes.md).
- Sleep and activity accuracy against the official app.

## Contributing findings

If you try something on your own tracker, `swift run shined discover` dumps the GATT
table and `swift run shined report` shows a day's sleep result and the movement behind
it. Capture raw hex. Please say which firmware (characteristic `2A26`) you saw it on,
and whether you saw it work or only read it somewhere.
