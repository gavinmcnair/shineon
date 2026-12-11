# Shine 2 hardware test plan

Every command known from the official app ([shine2-notes.md](shine2-notes.md), sections 4
to 6) that is safe to try, in the order to try them. One person runs `shined`, the
other watches the tracker and says what it did.

## Rules

- **Before:** quit the menu bar app; it must not be syncing. Battery above 30%.
- **Never sent:** anything in notes section 8 except the guarded erase, which is
  covered by the sync. That means no `02 f1 xx` other than `05` and `07`, no `02 f2`,
  no file-control opcodes other than list, get, abort and erase, nothing written to
  `0004`, no licence (`02 03 07 02 …`), no activate (`02 f1 0b`) and no analog-hand
  commands. Unknown ids are never swept. Only values the app itself used are sent,
  plus the sequence numbers in group D.
- **One command at a time.** Each is logged raw with its reply. If the tracker
  disconnects, reboots or shows anything unexpected, stop the group and note it.
- **Restore** every changed setting at the end of its group. The values to put back
  are in the baseline from step A1.
- Results go in the "Seen" column and then into notes section 10a.

Tooling: `shined try <step>` (to be built) sends exactly the bytes in the step, waits
3 s, logs every notification, then disconnects. `shined inspect` covers group A.

## A. Read only

| # | Command | Bytes on 0002 | Expect | Seen |
|---|---|---|---|---|
| A1 | Baseline: time, goal, points, battery, clock display, triple tap, tagging, mapping type | `01 04`, `01 05`, `01 06`, `01 08`, `01 07 02`, `01 07 03`, `01 07 09`, `01 0b ff` | as in notes 10a | done 11 Dec |
| A2 | Connection parameters | `01 0a` | `03 0a …` interval, latency, timeout | |
| A3 | Lap counting status (firmware ≥ S21.1.14r) | `01 03 07 02` | `03 03 …` licence, trials, mode | |
| A4 | Hardware log, read only | file get handle `0x0010` | up to 2048 bytes; saved, not erased | |
| A5 | Live tap events | file get handle `0x8E00`, then abort `07 00 8e` | packets `xx e0 nn tt` while you double and triple tap | |

## B. Settings that can be read back

Each is set, read back and checked, then set back to its baseline value.

| # | Command | Bytes | Watch for | Seen |
|---|---|---|---|---|
| B1 | Set clock to now | `02 04` u32 s, u16 ms, i16 tz | double tap shows the right time | the first app sync does this |
| B2 | Set clock to a test time | as B1, 10:10 | the hands show 10:10; then put the real time back | |
| B3 | Goal | `02 05` u32 (goal << 8) | read back matches; progress ring changes | |
| B4 | Progress points | `02 06` u32 (points << 8) | ring shows that share of the goal; put back to the A1 value | |
| B5 | Clock display off, then on | `02 07 02 00` / `02 07 02 01` | double tap shows progress only, then the time again | |
| B6 | Triple tap off, then on | `02 07 03 00` / `02 07 03 01` | triple tap does nothing, then works again | |
| B7 | Tagging state | `02 07 09 01`, read, `02 07 09 00` | read back follows; note any light | |

## C. Built-in animations

| # | Command | Bytes | Watch for | Seen |
|---|---|---|---|---|
| C1 | Show my Shine | `02 f1 05` | the sync spin | |
| C2 | Stop it early | `02 f1 05`, then `02 f1 07` after 1 s | the spin stops | |
| C3 | Button animations, once each | `02 0b 01 n`, n = 11 to 22 | describe each: colour, shape, length | |
| C4 | Repeat form | `02 0b 02 0b 03` (success, 3 times) | plays three times | |

## D. Coloured light sequences

`02 0e 04 [seq] [repeats] [gap lo] [gap hi] [colour]`, colours 0 blue, 1 yellow,
2 orange, 3 purple, 4 green, 5 pink.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| D1 | `02 0e 04 00 01 01 00 00` to `… 05`, one colour per step | each colour once, named as expected | |
| D2 | `02 0e 04 00 04 f4 01 04` | four green flashes, 500 ms apart | |
| D3 | Sequence 1, 2 and 3 in blue: `02 0e 04 0n 01 01 00 00` | a different shape, or nothing; stop at the first that does nothing | |

## E. Vibration

`02 0f 05 [pattern] [repeats] [gap lo] [gap hi]`. Only patterns the app used.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| E1 | `02 0f 05 00 01 01 00` | one buzz | |
| E2 | `02 0f 05 01 01 01 00` | call/text buzz | |
| E3 | `02 0f 05 03 01 01 00` | alarm/nudge buzz | |
| E4 | `02 0f 05 00 03 f4 01` | three buzzes, 500 ms apart | |

## F. Call and text alerts

No read command exists, so these settings can't be backed up. The values are the
official app's own.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| F1 | `02 07 0f 01 00 01 03 00 01 03` (alert styles) | nothing visible | |
| F2 | `02 07 0f 03 00 00 18 00` (all day) | nothing visible | |
| F3 | `02 07 0f 04` (incoming call) | call light and buzz | |
| F4 | `02 07 0f 05` (incoming text) | text light and buzz; wait 10 s before repeating | |

## G. Alarm

No read command. Clearing at the end returns it to the state the official app left at
link time.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| G1 | `02 07 0e 02 80 01 01 HH MM` with HH:MM = 3 minutes from now (once) | nothing yet | |
| G2 | `02 07 0e 05 00 00 03 01 00 01` (no smart window) | at HH:MM: light and buzz; note how it stops (tap?) | |
| G3 | Daily form: `… 80 01 02 HH MM`, then G2 | fires again tomorrow (check next day) | |
| G4 | Clear: `02 07 0e 01` | no alarm at the set time | |
| G5 | Smart window: G1 + `02 07 0e 05 0a 00 03 01 00 01` (10 min) | may fire early if you move; optional | |

## H. Move reminder

`02 03 03 01 [on] 00 03 01 [start h] [start m] [end h] [end m] [interval]`.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| H1 | On, now to +1 h, every 20 min (shortest in the app) | after 20 still minutes: light and buzz | |
| H2 | Off: `02 03 03 01 00 00 03 01 00 00 00 00 00` | no more reminders | |

## I. Triple-tap activity type

`02 03 06 t`: 1 running, 2 cycling, 3 swimming, 4 walking (the app's default). No read
command, so finish on 4.

| # | Bytes | Watch for | Seen |
|---|---|---|---|
| I1 | `02 03 06 01`, then triple tap | the tap light; tag recorded in the next file | |
| I2 | `02 03 06 04` | back to the default | |

## J. Memory (through the app's sync only)

| # | What | Watch for | Seen |
|---|---|---|---|
| J1 | First sync with 130 files | all stored, erase runs | |
| J2 | Which file erase removes | the app logs `Erased: n files -> n-1`; check whether the oldest or newest went | |
| J3 | Recording resumes | after a day worn, the next sync brings a file dated today | |

## Left out, and why

| Command | Reason |
|---|---|
| Button mapping `02 0b 30`, `02 0b 40 …` | unmapping can leave taps dead if remapping fails; only if taps misbehave |
| Per-app notification list | the phone side of F; D and E cover the tracker side |
| Connection parameters set `02 09` | not needed from macOS |
| Lap mode `02 03 08` | Speedo only |
| Anything in notes section 8 | reset, firmware update, licence, activate, raw erase |
