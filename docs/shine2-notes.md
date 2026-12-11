# Shine 2: what the official Android app 2.20.1 did differently

Static reading only (jadx output, one class re-read in jadx fallback mode, resources). No hardware, nothing from the APK run.

- **[R]** read from code or resources. **[I]** inferred.
- Class names are the obfuscated ones in the decompiled app.
- All integers little-endian. Bytes in hex.
- Characteristics: C = `3dda0002` (command), FC = `3dda0003` (file control), FD = `3dda0004` (file data).
- Nothing here has been tried on a Shine 2. "[R]" means the app would send it, not that your firmware accepts it.
- Internal codename "Pluto" (`DebugShine2DemoActivity`, gesture `PLUTO_TRIPLE_TAP`) [R].

## 0. Read first

1. **No app-level authentication, key exchange or activation step for Shine 2** [R, see section 3].
2. **OS bonding is conditional**: the app bonds only if reading the serial number fails with "insufficient authentication" [R]. On macOS that would appear as a pairing dialog. If it appears, stop and record the exact wording.
3. **Our app may erase files it cannot parse.** The app has parsers for activity formats 0x13 and 0x14 that `ActivityFile.swift` rejects. See section 7. Disable erase for `S2` serials before any sync.
4. **Never copy the app's failure recovery**: a second failed file list makes it send a device reset [R `lv1`].
5. Menu bar app: quit it before first contact, and do not add the Shine 2 as a tracker until section 10 steps 1 to 3 are done [I from `SyncDaemon`: adding it leads to a full sync with settings writes].

## 1. Identification

| Item | Finding | Source |
|---|---|---|
| Serial prefix | `S2` = Shine 2 | [R `o92.i`] |
| Original Shine | starts `S` but not `S2` | [R `o92.h`] |
| Speedo Shine 2 | `S2` and 4th character (index 3) `S` | [R `o92.k`] |
| Colour (index 3) | `R` rose gold, `G` black, others (A N P U V C-F) default | [R `x92.j`] |
| Model number (0x2A24) | SDK treats a value starting `S2` as device family 5 | [R `vu1.k`] |
| Firmware (0x2A26) | form `S2x.y.zzr`, e.g. gates `S21.1.14r` to `S21.1.16r` | [R `x92.b`, `kq1.a`] |
| Advertisement | must list service `3dda0001-957f-7d4a-34a6-74696673696d` (AD types 2 to 7) | [R `ru1.f.a`, `ru1.d`] |
| Serial in advertisement | manufacturer data (AD type 0xFF, length >= 13): skip 2-byte company id, next 10 bytes ASCII serial | [R `ru1.c`] |
| Company id | not checked by the app. Seen as `DF 00` on this Shine 2; the bytes vary between trackers, so ours ignores them (`Sighting.swift`) | [R] / [H] |
| Local name | not used for matching advertisements | [R `ru1.f.onLeScan`] |
| GATT required | 0x180A with 2A24, 2A26 (2A25 read for serial); `3dda0001` with 0002, 0003, 0004 | [R `yu1` service discovery] |
| Battery | read with command `01 08`, not 0x180F | [R `qs1`] |

Same service and characteristic UUIDs as the original [R]. Verify with `shined discover` anyway.

## 2. Capabilities

[R `x92.a(w92)`, `z92`, `y92`]

| Capability | Original | Shine 2 | Speedo Shine 2 |
|---|---|---|---|
| BATTERY, WEARING_POSITION, CLOCK, SERIAL_NUMBER, SHOW_DEVICE, ACTIVITY_TAGGING | yes | yes | yes |
| SLEEP_TAGGING | yes | no | no |
| SWIMMING | yes | no | yes |
| MOVE (inactivity), ALARM, NOTIFICATION (call/text), APP_NOTIFICATIONS, BUTTON | no | yes | yes |
| COUNTDOWN_TIMER | no | no | yes |

LAP_COUNTING is not in the Shine 2 list, but with firmware >= S21.1.14r the app still queries lap-counting status (it was a licensed add-on) [R `x92.b.f`, `p82.t`].

Firmware gates (version compared as numbers, letters stripped, `u62`) [R `x92.b`, names of gates I from call sites]:

| Min firmware | Unlocks |
|---|---|
| S21.1.14r | mapping-type query, activity tagging and its on/off state, lap status query (Speedo: always) |
| S21.1.15r | per-app notifications (Speedo too) |
| S21.1.16r | an extra lap-counting settings item (Speedo too) |

Speedo Shine 2 gets tagging and lap items from any firmware.

## 3. Connection, pairing, authentication

Connect sequence [R `vu1.q`, `yu1`]:
1. Connect, discover services.
2. Enable notifications on 0002, 0003, 0004 (the app calls this the "handshake"; no payload).
3. Read serial 2A25, then model 2A24, then firmware 2A26.
4. Send a file list (`05` on FC) with a 1 s timeout; only then report "connected".

Bonding [R]:
- If the 2A25 read returns GATT status 5, the app calls `createBond()` (`yu1` read callback, `vu1.b`).
- Before a reconnect it removes an existing bond (`yu1.j`); one sync path also unbonds after saving (`p82.a`).
- So a bond was never something it relied on keeping [I].

No other gate [R]:
- `02 f1 0b` "activate" is sent only for devices whose `V()` is true; only Flash overrides it (`r92`, `c82.b`). **Do not send it to a Shine 2.**
- Server "ownership" check during linking was cloud only; nothing from it is written to the tracker in the path read (`c82.w`).
- Whether the firmware itself rejects commands until something happens is not knowable from the app [I: unlikely].

HID: the SDK can drive the OS HID profile for phone-control button modes. The Shine 2 button config defines no mappings for music, selfie or slide modes (`res/xml/button_shine2.xml`) [R]. Whether the firmware exposes HID is unknown; a macOS keyboard pairing prompt is possible [I].

## 4. What the app sent

### 4.1 Order on first link [R `c82`]
connect; firmware update check (cloud); show animation; read config; write config (time, goal, points, clock, triple tap, tagging state); **clear all alarms**; **write call/text notification settings**; **write inactivity nudge disabled**; lap status (fw >= .14r), possibly activity type; **unmap all button events**, then write button mappings.

### 4.2 Order on each sync [R `p82`]
read config (asks the user if tagging state is 1, meaning "tagged in"); set connection parameters; download files; get mapping type (fw >= .14r) and config; write config; alarm (set or clear); call/text; inactivity; lap status / activity type; (button streaming only for phone actions).

### 4.3 Shared with the original (same bytes) [R]

| Purpose | Bytes on C | Reply | Class |
|---|---|---|---|
| get/set time | `01 04` / `02 04` u32 s, u16 ms, i16 tz min | `03 04` ... | `zr1`, `yq1` |
| get/set goal | `01 05` / `02 05` u32(goal<<8) | `03 05` u32 | `er1`, `ns1` |
| get/set progress points | `01 06` / `02 06` u32(points<<8) (writes the ring) | `03 06` u32 | `hs1`, `hr1` |
| battery | `01 08` | `03 08 pct` | `qs1` |
| clock display | `01 07 02` / `02 07 02 mode` | `03 07 v` | `qq1`, `xr1` |
| triple tap on/off | `01 07 03` / `02 07 03 0\|1` | `03 07 v` | `bs1`, `br1` |
| tagging state | `01 07 09` / `02 07 09 0\|1` | `03 07 v` | `ks1`, `jr1` |
| show my Shine / stop | `02 f1 05` / `02 f1 07` | none | `dr1`, `gr1` |

Reply layout `03 07 v` matches what our code and logs show on the original.

### 4.4 Alarm (one alarm only) [R `gv1`, `vq1`, `pr1`, `zq1`, `Alarm.getAlarmSettings`]

Setting an alarm sends two writes in order.

`02 07 0e 02` (time), 9 bytes:

| Offset | Value |
|---|---|
| 0-3 | `02 07 0e 02` |
| 4 | `80` constant (meaning unknown; maybe day mask or slot [I]) |
| 5 | `01` constant (unknown) |
| 6 | repeat: `02` daily, `01` once |
| 7 | hour 0-23 |
| 8 | minute |

`02 07 0e 05` (parameters), 10 bytes:

| Offset | Value |
|---|---|
| 0-3 | `02 07 0e 05` |
| 4 | smart-wake window, minutes (0 = off) |
| 5 | LED sequence id = `00` |
| 6 | vibration pattern id = `03` |
| 7 | third pattern id = `01` (sound [I]) |
| 8 | `00` (field never set) |
| 9 | `01` (unknown) |

Clear all alarms: `02 07 0e 01`.

Example, 07:30 daily, no window: `02 07 0e 02 80 01 02 07 1e` then `02 07 0e 05 00 00 03 01 00 01` [R layout, example constructed].

The window UI is "wake me up to N minutes before". A one-off alarm already past is cleared at next sync instead of resent [R `y72.d`].

### 4.5 Inactivity ("move") reminder [R `ps1`, `au1`, `w72.a(z,int,int,int)`]

`02 03 03 01`, 13 bytes:

| Offset | Value |
|---|---|
| 0-3 | `02 03 03 01` |
| 4 | enabled 0/1 |
| 5 | LED sequence `00` |
| 6 | vibration pattern `03` |
| 7 | third pattern `01` |
| 8, 9 | start hour, minute |
| 10, 11 | end hour, minute |
| 12 | interval in minutes |

Interval choices in the UI: 20, 40, 60, 80, 100, 120 min [R arrays.xml].
Example 09:00-17:00 hourly: `02 03 03 01 01 00 03 01 09 00 11 00 3c`. Disabled form used at link: `02 03 03 01 00 00 03 01 00 00 00 00 00`.

### 4.6 Call and text notifications

Configuration, two writes [R `gv1`, `vr1`, `sr1`, `w72.a(boolean)` confirmed in bytecode view]:

- `02 07 0f 01` + [call LED, call vibe, call third, text LED, text vibe, text third]. App value: `02 07 0f 01 00 01 03 00 01 03`.
- `02 07 0f 03` + [start hour, start minute, end hour, end minute]. App value: `02 07 0f 03 00 00 18 00` (00:00 to 24:00).

The app method takes an on/off flag but **ignores it** and always writes the values above. No disable form was found.

Triggers (tracker has no link to the phone's calls; the phone connects and sends) [R `xq1`, `ar1`, `g82`]:
- incoming call: `02 07 0f 04`
- incoming text: `02 07 0f 05` (app rate-limits to one per 10 s, `ad2.c`)

Each was a connect, send, disconnect job [R `g82`], not a standing connection [I].

### 4.7 App notifications: coloured light and vibration [R `gv1.a(eu1,...)`, `cr1`, `fr1`, `w72.a(byte,int)`]

Two writes:

| Write | Layout | App's app-notification values |
|---|---|---|
| animation | `02 0e 04`, [3]=LED sequence, [4]=repeats, [5..6]=u16 gap ms, [7]=colour | seq 0, gap 1 |
| vibration | `02 0f 05`, [3]=vibe pattern, [4]=repeats, [5..6]=u16 gap ms | pattern 0, gap 1 |

Repeats = the per-app setting (default entries use 4) [R `xd2.d`; which field is repeats I].
Colour byte [R `yd2.a`, `ea2.c`]: 0 blue, 1 yellow, 2 orange, 3 purple, 4 green, 5 pink (names from `nu1` and the matching UI swatches).
Pattern ids seen anywhere: vibration 0, 1 (call/text), 3 (alarm, nudge). Other ids unknown; do not sweep.
`Lights.swift` sends the first write with colour 0 only.

### 4.8 Button / tap behaviour [R `kr1`, `fs1`, `ts1`, `mr1`, `button_shine2.xml`]

- Default config: double tap = time/progress (fixed), triple tap = activity tagging.
- Unmap all events: `02 0b 30` (sent at link before mapping).
- Set mapping to tracker's own behaviour: `02 0b 40 <event>` (type 0x40 = tracker, `pt1`). Events: double tap `14`, "Pluto triple tap" `0c` (`vt1`, `nc2.c`). So defaults would be `02 0b 40 14` and `02 0b 40 0c` [I: composed; gesture-index parsing and tap flag not traced to the end].
- Get mapping type: `01 0b ff`, app reads reply byte 3 as the type; value 2 is treated specially (meaning unknown).
- Play button animation: `02 0b 01 n` once, or `02 0b 02 n count` [R `ts1`]. Numbers (`rt1`): 11 success, 12 error, 13-14, 17-19 "received", 15, 16, 20-22 "succeeded".
- Phone-control modes exist in the SDK (HID media/keyboard, `nt1`/`mt1`; layouts in `fs1`) but the Shine 2 UI maps none by default. Leave alone.
- Event streaming: file get of handle `0x8E00` (open-ended; stop with abort `07 00 8e`) [R `kq1.a`, `ds1`, `kv1`]. Event packet: [0]=sequence (low 6 bits), [1]=`e0`, [2]=event counter, [3]=event type.

### 4.9 Activity type, lap counting, countdown [R `nr1`, `ir1`, `us1`, `ss1`]

- Triple-tap activity type: `02 03 06 t`; t: 1 running, 2 cycling, 3 swimming, 4 walking (default), 5 tennis, 6 basketball, 7 soccer [R `Settings.getSdkActivityType`; names I from the app's type ids].
- Lap status get: `01 03 07 02`; reply `03 03`, [4]=licence status, [5]=trial counter, [6]=mode, [7]=timeout, [8]=max trials.
- Lap mode (countdown, Speedo): `02 03 08 mode minutes`, mode 0 manual, 1 timeout.
- Licence write: `02 03 07 02` + blob. Server-issued. **Never send.**

### 4.10 Connection parameters [R `tq1`, `cs1`]
Get `01 0a` (app pads to 10 bytes). Set `02 09`, u16 min interval (/1.25 ms), u16 max (/1.25), u16 latency, u16 timeout (/10 ms). App target for Shine 2: 15 ms, latency 0, timeout 720 ms, same as Shine 1. Not needed from macOS.

## 5. Settings defaults the app held
Goal, clock state, tagging as for Shine 1. New: one alarm (enabled, time, window, repeat), inactivity (flag, start, end, gap), call alert flag, per-app notification list (colour, repeats, contacts; contact filtering is phone side).

## 6. File operations [R `lv1`, `as1`, `tr1`, `yr1`, `rr1`]
Same as the original: list `05`; get `01` u16 handle, u32 0, u32 0xFFFF; handles `0x0101 + i`; erase activity `03 00 01`; hardware log get handle `0x0010` len 2048, erase `03 10 00`; abort `07` u16 handle.
App order: read all files, save, erase activity, read log, erase log. It **skips the activity erase if a swim session is still open** in the parsed data [R `lv1.j`, `pq1.a`].

## 7. Activity file formats [R `zv1`, `aw1`, `wv1`, `xv1`]

The app picks the parser from the header format field, not the model:

| Format | Parser | Our support |
|---|---|---|
| 0x11, 0x12 | `aw1` | yes |
| 0x13 | `wv1` | no |
| other (parser accepts only 0x14) | `xv1` | no |

Which format a Shine 2 writes is **unknown**; likely depends on firmware [I].

0x13 and 0x14 header [R `o()`]:

| Offset | Field |
|---|---|
| 0 | u16 handle |
| 2 | u16 format |
| 4 | u32 length |
| 8 | u32 start, epoch s |
| 12 | u16 ms |
| 14 | i16 tz minutes |
| 16 | u16 (unused by parser) |
| 18 | u8 (unused) |
| 19 | u8 N |
| 20 | N pairs: u8 record type, u8 payload length |
| 20+2N | records |
| end-4 | CRC-32 (same check as ours for all files, `tr1`) |

Record length: type < 200 is 2 bytes; otherwise 1 + table payload length (1 if not listed). A record immediately followed by type `fd` (253) is skipped together with that `fd` record [R].

| Type | Fields used |
|---|---|
| < 200 | one minute; advances time 60 s. See below |
| 201 | [1]=u8 event id, [2..5]=u32 time; stored as event (does not move the clock in this parser) |
| 213 | [1]=count, tap event kind 1 at current minute |
| 215 | [1]=count, tap event kind 2 (triple tap) |
| 220 | [2..3]=u16, [4..5]=u16 wide minute (steps, points order as in 0x12 [I]); advances 60 s |
| 221, 222 | [1]=second 0-59: marker kind 0 / 1 within the minute (start/stop [I]) |
| 225, 226, 254 | ignored |
| 230 | [1]: top 2 bits swim event kind, low 6 bits tenths of a second |
| 231 | swim lap data: [1]=u8, [2..3]=u16, [4..6]=u24, [7]=u8 |

Gap types 200/201 and clock change 204 as handled in our 0x12 reader are **not** treated that way here [R: no such branch]. Do not reuse our record table for 0x13/0x14.

Minute record, bytes b0 b1:
- 0x13: same as our 0x12. Odd b0: steps = b0 & 0x0e, points = b1 & 3, variance = (b1>>2) + ((b0>>4)<<6). Even: steps = b0, points = b1, variance 10000.
- 0x14: points are **not stored**; the app computes them from steps and variance with a piecewise formula and a carried fraction (`xv1.a(int,int)`, `xv1.m`). Odd b0: steps = b0 & 0x0e, variance as above, plus an extra value (b1&3)*25+1 (meaning unknown). Even b0: steps = b0, variance = floor(sqrt(b1*8)). Re-read that method when implementing; compare against the tracker's own point total (`01 06`).

Timestamp repair for bad clocks is in `vv1` (not compared with ours).

**Risk in our code** [I from `Sync.swift`]: an unparsed file is stored raw and the pass throws, so no erase that time. On the next pass the newest file counts as stored, nothing throws, and the "freeing memory" trim can erase once the count reaches `FileBatch.eraseAt`. Raw bytes would be in the database, but erase behaviour (newest first) is also only observed on SH0.1.3x. Gate all erase on serial/firmware and on every file parsing.

## 8. Destructive or risky: never send exploratorily

| Bytes (char) | Effect | Source |
|---|---|---|
| `02 f1 0a` (C) | reset/reboot; also the app's last step after OTA and its reaction to repeated file-list failure | `ms1`, `lv1` |
| `02 f1 08` (C) | enter OTA mode (expects `03 f1 09`) | `es1` |
| `12 5b 5a ...` (FC) | **erase** firmware area | `gs1` |
| `0b 5b 5a ...` (FC) | firmware put (data then on FD) | `ls1` |
| `10 5b 5a ...`, `0d 5b 5a`, `14 5b 5a` (FC) | OTA verify segment, verify file, size written | `rs1`, `os1`, `is1` |
| any write to FD | OTA payload channel | `yu1.a(byte[],float)` |
| `03 00 01` (FC) | erase activity | `or1` |
| `03 10 00` (FC) | erase hardware log | `qr1` |
| `03 xx xx` (FC) | erase any handle | `rr1` |
| `02 f1 0b` (C) | activate (Flash only) | `rq1` |
| `02 f2 0e` (C) | set calibrated hand position (analog watches) | `ws1` |
| `02 15 01/02/03` (C) | analog hand control | `zs1`, `ys1`, `xs1` |
| `02 03 07 02 ...` (C) | lap-counting licence | `ss1` |
| `02 07 0a ...` (C) | Flash button mode | `js1` |
| `02 12 01 ...` (C) | second time zone (analog) | `at1` |
| `02 0b 30` (C) | unmaps all taps; reversible only if remapping works | `kr1` |
| `02 07 0e 01` (C) | clears alarms | `zq1` |

Rules: no sweeping of `02 f1 xx`, `02 f2 xx` or FC opcodes. No OTA of any kind: no firmware image ships in the paths read and the server is gone, so a failed or half-entered OTA may be unrecoverable [I].

## 9. Writes that change user-visible state (reversible, but know first)
Time, goal, progress points, clock mode, tap flags, alarm set/clear, nudge, call/text config, button mapping, connection parameters. There is **no read command** in this app for alarm, nudge or notification settings [R: no get class found], so previous values cannot be backed up.

## 10. Suggested safe test order (later, with the device) [I]

1. Menu app quit. `shined discover` while tapping: record name, services, manufacturer data, GATT, 2A24/2A25/2A26. It sends no proprietary commands. Stop if a pairing dialog appears.
2. Before any sync, change code so `S2` serials never erase and settings are not auto-applied.
3. Get-only: `01 08`, `01 04`, `01 05`, `01 06`, `01 07 02`, `01 07 03`, `01 07 09`, `01 0b ff` (fw >= .14r). Log raw replies.
4. File list `05`, then get file `0x0101`. No erase. Check header format at offset 2 and CRC. Save raw.
5. `02 f1 05` (show animation).
6. Set time with read-back (our existing `setClock`).
7. Lights: `02 0b 01 n`, then `02 0e 04` sequence 0 with colours 0 to 5, one at a time.
8. One vibration: `02 0f 05 00 01 01 00`; then `02 07 0f 04`/`05` after writing the two config commands.
9. Alarm a few minutes ahead, confirm it fires, then clear. Nudge with a short window, then disable.
10. Button mapping only if taps misbehave; use the defaults in 4.8.
11. Erase only after format is parsed correctly, files are verified stored, and erase order is re-observed on this firmware.

## 10a. Seen on hardware (one Shine 2, December 2026)

Read only; no Misfit commands sent.

- **Advertisement:** manufacturer data `DF 00` + 10-byte ASCII serial (`S21…`). First
  heard with **no name and no services**, later with the name `Shine`. So match on the
  serial in the manufacturer data, not on name or service.
- **Pairing is required.** Unpaired, it dropped the link about 4 s into reading 2A24 and
  macOS showed a pairing request. After the user accepted, every read worked.
- **Once paired, macOS keeps it connected**, so it no longer advertises. Reach it with
  `retrievePeripherals(withIdentifiers:)` (`shined discover --id <uuid>`). Bonding can
  be undone with Forget This Device.
- Device information: manufacturer `Misfit`, model `S2.1.0`, serial `S21AZxxxxx`,
  firmware `S21.1.15r.v4`, hardware `S2.B5.A8`, software `None`, system ID
  `01..08`, regulatory `00 × 6`. macOS lists it as `Shine2`.
- **Battery service 0x180F is present** (2A19 read and notify), unlike the original.
- Misfit service: 0002 [write, notify], 0003 [writeNoRsp, notify], 0004 [writeNoRsp,
  notify], 0005 [write, notify] — the same as the original. All four subscribed.
- No unsolicited notifications in 5 s after subscribing.
- **Get commands all answer** in the original's layouts (`shined inspect`):
  time `03 04 …` (clock had reset to 2013-03-20 after the battery change, offset
  field 1024), goal `03 05 00 c4 09 00` (2500 raw), points `03 06 00 00 00 00`,
  battery `03 08 64` (100%), clock display `03 07 01`, triple tap `03 07 01`,
  tagging state `03 07 00`, button mapping type `03 0b ff 02`.
- **Files:** list `05` → `06 00`, `08 ff 00`; **130 files waiting**. Get `0x0101`
  works as on the original (`02 01 01 00`, data, `08 01 01`); 2048 bytes in 5.4 s.
- **File format 0x13**, as section 7 predicted: header length field matches, CRC-32 ok,
  start 2019-08-13 18:32:02 UTC, tz +60. Byte 19 = 11 record-type pairs:
  `fe 00, fd 00, d5 01, d7 01, dc 04, dd 01, de 01, e1 01, e2 09, e6 01, e7 07`.
  Records begin `fe fe d5 02 50 14 d5 01 56 16 3c 0f 36 0d 73 fd …`.

- **All 130 files parse** with the 0x13 reader (`ActivityFile.format13`): each starts
  60-64 s after the previous file's last minute, so record lengths from the header table
  and "only minutes move the clock" hold. Each full file is 2048 bytes, 1000 minutes.
  They cover 13 Aug to 12 Nov 2019 (worn only the first evening), and none is dated
  after the clock reset: **the memory was full (130 files) and the tracker had stopped
  recording**, so it needs erasing to record again. The `dc` (220) record has payload 4,
  so its counters are the last four bytes; none occurred in these files.
- `DeviceSupport.isTested` is now true for `S2`. Erase still needs every stored file to
  parse (`allFilesReadable`).

## 10b. Test plan results (11 December 2026, `shined try`)

See [shine2-test-plan.md](shine2-test-plan.md). Observed by the user; "no reply" means
the write was acknowledged and no notification followed, which is normal for these.

- **A2** `01 0a` → `03 0a 00 48 00 04 00 f4 01` (interval 72 × 1.25 ms, latency 4,
  timeout 500 × 10 ms [I]). **A3** `01 03 07 02` → `03 03 07 02 00 00 00 1e 0a`
  (no licence, 0 trials used, timeout 30, 10 trials [I]).
- **A4** hardware log get `0x0010`: `02 10 00 00`, then over 240 packets (more than the
  2048 bytes requested) and no end; times out. Not needed.
- **A5** event stream `0x8E00`: packets `[seq] e0 [counter] [type]`. Each tap gives
  type `13`; a triple tap gives three `13` then `15`. Packets `[seq] ff 0n` also
  appear. Each event is resent about every 270 ms until the stream is aborted
  (an acknowledgement is expected; not known). Abort `07 00 8e` works.
- **Erase** removes the **newest** file (the file left after erasing 130 → 1 is
  byte-identical to the oldest). Recording resumed after the erase (memory had been full).
- **Double tap** on the tracker: lights at 12, 3, 6 and 9, then the time. **Triple tap:** a circle.
- **C1/C2** `02 f1 05` blue chase around the ring that runs until `02 f1 07`, which stops it.
- **C3** `02 0b 01 n`, all white: 11 three rapid spins; 12 two flashes, two LEDs on,
  one off all round; 13 two neighbouring dots; 14 three dots in a row; 15, 16, 20 one
  chase round. **17, 18, 21 drop the link** about 5 s after the write (17 also stops a
  running chase; the clock is unaffected, no reboot). 19 and 22 not tried.
- **D** `02 0e 04 [seq] [repeats] [gap u16 ms] [colour]` always lights **the same third
  of the ring**. Colour 0 blue, 1 yellow, 2 orange, 3 purple, 4 green, 5 pink (as in
  the app); 6 faint blue, 7 faint yellow, 8 faint pink; 9 to 11 nothing. Sequence:
  0 blink, 1 long glow, 2 medium blink, 3 quick fade in and out; 4 to 6 look like 0.
  Repeats and gap work (4 × 500 ms gave four blinks). No red and no full-ring colour
  command has been found.
- **E** `02 0f 05 [pattern] [repeats] [gap u16 ms]`: 0 single buzz, 1 long buzz,
  2 softer chained buzz, 3 very short buzz. Repeats and gap work (3 × pattern 3,
  500 ms: an on-off pulse).
- **F** after `02 07 0f 01 00 01 03 00 01 03` and `02 07 0f 03 00 00 18 00`: call
  `02 07 0f 04` → green third and 5 buzzes, the green carrying on about 10 more; text
  `02 07 0f 05` → blue third and three quick high-frequency buzzes.
- **G** `02 07 0e 02 80 01 01 HH MM` + `02 07 0e 05 00 00 03 01 00 01`: fired at the
  minute set (local time), strong buzzing, shows the time. Cleared with `02 07 0e 01`.
- **H** move reminder `02 03 03 01 01 00 03 01 sh sm eh em N`: N is minutes still and
  **any value works** (2 tested; the app offered only 20 to 120). Nudge: a buzz and
  two **red** flares up each side, so the LEDs can show red, though `02 0e 04` can't
  select it. Off: `02 03 03 01 00 00 03 01 00 00 00 00 00`.
- **B** all read back as written and were restored: clock (set and confirmed by the
  app's sync; 10:10 test shown correctly), goal `02 05`, points `02 06` (ring follows:
  half goal = half ring in **red**; full goal = red ring then an **orange chase**),
  clock display `02 07 02 00` (double tap then shows progress only), triple tap
  `02 07 03 00` (triple tap then does nothing), tagging `02 07 09`. So the existing
  `WatchSettings` writes are valid on the Shine 2.
- **I** `02 03 06 01` (running): the triple-tap animation becomes a red chase of about
  8 lights instead of the usual circle. Reset to `02 03 06 04` (walking); the previous
  value can't be read.
- Every command in the plan was tried except 19 and 22 (skipped after 17, 18 and 21)
  and G3, G5 (daily alarm, smart window). No reboot or clock loss at any point.

## 11. Not determined
- Advertised name, company id, real firmware version and file format of the user's unit.
- Meaning of alarm bytes 4, 5, 8, 9 and of the third pattern id; the range of LED, vibration and sound ids.
- Replies to the set commands in section 4 (the app treats most as complete once the write is acknowledged, `uq1.a(int)`) [R], so success cannot be confirmed by read-back.
- Native algorithms (sleep, sessions, swim).
