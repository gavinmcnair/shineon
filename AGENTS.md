# AGENTS.md — Misfit Shine Local Sync Companion (macOS / Swift)

## Project Overview
This project is a native macOS Swift utility using Apple's `CoreBluetooth` framework to communicate directly over Bluetooth Low Energy (BLE) with legacy **Misfit Shine** (and compatible Misfit Flash) activity trackers. Because Fossil/Misfit shut down their cloud servers and deprecated the official mobile apps, this tool bypasses vendor cloud dependencies to:
1. Discover and connect to Misfit Shine trackers over BLE.
2. Sync the current local time, timezone offset, and daily activity point/step goals so the 12-LED clock face and progress ring work offline.
3. Read/subscribe to the tracker's proprietary BLE characteristics to download stored activity/step logs locally.

## Tech Stack & Environment
- **Language:** Swift 5.9+
- **Platform:** macOS (Sonoma / Sequoia or later), structured so the `CoreBluetooth` manager can also be reused on iOS.
- **Frameworks:** `Foundation`, `CoreBluetooth`, `SwiftUI` (if building a menu bar or window UI). Avoid third-party BLE dependencies.
- **Permissions & Entitlements:**
  - Any app bundle or CLI target using `CoreBluetooth` on macOS must include `NSBluetoothAlwaysUsageDescription` in `Info.plist`.
  - If sandboxed, enable `com.apple.security.device.bluetooth` in the `.entitlements` file.

## Architecture & Coding Conventions
- **Separation of Concerns:** Keep all `CBCentralManagerDelegate` and `CBPeripheralDelegate` logic isolated in a dedicated `ShineBLEManager` class/actor, separate from CLI output or SwiftUI views.
- **Byte-Level Clarity:** BLE payloads on Misfit hardware use packed little-endian binary structs (e.g., 4-byte Unix timestamps, timezone offsets, command opcodes). Always document byte layouts with inline bit/byte offset comments and log raw hex strings (`%02x`) during protocol discovery and debugging.
- **Power & Connection Hygiene:** The Shine uses a CR2032 coin-cell battery and only advertises briefly after a physical tap. Always stop scanning immediately upon discovery, disconnect cleanly after syncing, and never poll continuously in the background.
- **Error Handling:** Gracefully handle Bluetooth state transitions (`.poweredOff`, `.unauthorized`, `.unsupported`), connection timeouts, and unexpected peripheral disconnects.

## Domain & Hardware Context
- **Hardware:** EFM32 Gecko MCU + TI CC2541 BLE SoC (Shine 1) or updated BLE SoC (Shine 2).
- **Standard BLE Services Exposed:**
  - Generic Access (`0x1800`) — Device Name (`0x2A00`, typically `"Shine"`), Appearance (`0x2A01`).
  - Generic Attribute (`0x1801`).
  - Device Information (`0x180A`) — Firmware Revision (`0x2A26`), Serial Number (`0x2A25`), Hardware/Software revisions.
  - Battery Service (`0x180F`) — Battery Level (`0x2A19`), if exposed by firmware revision.
- **Proprietary Misfit Service:** Exposes custom 128-bit UUIDs for command writes (time sync, goal config, LED animations) and data notifications/indications (activity/step file transfers).
- **Protocol Discovery Workflow:**
  1. Scan without service UUID filters (`scanForPeripherals(withServices: nil)`) while tapping the Shine, matching local names containing `"Shine"`, `"Misfit"`, or `"MFL"`.
  2. Enumerate all services, characteristics, descriptors, and `CBCharacteristicProperties` (`.read`, `.write`, `.writeWithoutResponse`, `.notify`, `.indicate`).
  3. Log readable values and subscribe to notifiable characteristics before testing command writes.

## Reference Links & Prior Art
Use these community reverse-engineering resources and open-source implementations when researching GATT UUIDs, packet structures, or BLE behavior:
- **SparkFun Misfit Shine Teardown & BLE Inspection:** https://learn.sparkfun.com/tutorials/teardown-misfit-shine/the-unexplained (Documents the hardware architecture, standard GATT services, firmware revision `0.0.50r`, and proprietary BLE service overview).
- **Gadgetbridge Repository (Codeberg):** https://codeberg.org/Freeyourgadget/Gadgetbridge (Open-source, cloudless wearable companion; check existing Fossil/Misfit hybrid device implementations and BLE profile helpers for time-sync patterns).
- **Gadgetbridge Misfit Shine / Flash Issue Tracker:** https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/4705 (Community notes and discussion around adding native Misfit Shine/Flash support).
- **Gadgetbridge Fossil / Misfit Hybrid BLE Discussion:** https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/965 (Notes on reverse-engineering Misfit/Fossil proprietary BLE characteristics).
- **Misfit Developers GitHub Organization:** https://github.com/Misfit-Developers (Archived official SDK resources and reference repositories).
- **Node Misfit Reverse-Engineering Repo:** https://github.com/ArminTamzarian/node-misfit (Community JavaScript exploration of Misfit's BLE protocol).
- **AGENTS.md Specification:** https://agents.md/ (Format specification for this instruction file).

## Installing the Menu Bar App
Run `./scripts/install.sh` (with `OPEN_AT_LOGIN=1` if the user wants that). It creates the local signing identity if needed, builds
`Shine.app`, installs it in `/Applications` and starts it. It is a menu bar app
(`LSUIElement`), so look for the ring-of-dots icon; there is no Dock icon or window.
Then ask the user to turn on **Settings > Open at login** in the panel.

## Bluetooth Permission Prompts
- macOS ties the Bluetooth permission to the app's code signature. An ad-hoc signature
  (`codesign --sign -`) changes on every build, so the user is asked again each time.
- `scripts/make-signing-identity.sh` creates a self-signed identity, `shineon local
  signing`, in the login keychain, and `scripts/build-app.sh` uses it (or an Apple
  Development identity if there is one). Xcode is not needed. It changes the user's
  keychain, so tell them; remove it with `security delete-identity -c "shineon local signing"`.
- After the first signed build, or a change of identity, expect one prompt. The user
  clicks **Allow**. Do not click it for them, reset or edit the TCC database, or change
  certificate trust settings.
- If `scripts/build-app.sh` seems to hang at `codesign`, a keychain dialog is waiting
  on screen. The user answers it; do not retry in a loop or work around it.
- If prompts continue, check `codesign -d -r- /Applications/Shine.app`: the requirement
  should name a certificate, not a `cdhash`.
- The `shined` command-line tool is covered by the terminal's Bluetooth permission.
  Quit the menu bar app before using it, so the two don't compete for the tracker.
- The Shine is never paired in System Settings. A "Bluetooth Pairing Request" dialog
  is a different problem; ask the user for its exact wording.

## Agent Workflow Instructions
- A Shine 2 must be paired with macOS and is then reached by its stored identifier, not
  by scanning (`connectedShines`, `shined --id`). Its format 0x13 is verified; read
  `docs/shine2-notes.md` before adding anything else for it. Never send reset, OTA or
  licence commands, and erase only through the guarded sync path.
- Before modifying BLE command payloads, verify the target device's discovered Service and Characteristic UUIDs from the user's hardware logs, as Shine 1 and Shine 2 firmware revisions may differ.
- Provide copy-pasteable Swift code with clear instructions for running via Xcode (`Command Line Tool` or `macOS App`) or `swift build`.
- Never store or transmit user health/step data to external servers; keep all synced logs local (e.g., JSON or CSV on disk).
- Sleep and step rules to keep in mind: still sleepers are kept unless the readings look like a tracker on a table (`Sleep.swift`); steps inside a sleep session are left out of step and point totals unless 20+ come within 3 minutes (`Database+Asleep.swift`, a rebuildable cache table `asleep`); a night is not ended by up to 90 minutes awake with under 100 steps between two good stretches; rest under 75 minutes counts half; the night starts after the last bout of movement before 02:00 and ends at a morning walk; time off the wrist (`Wear.swift`) is greyed and never sleep. See docs/coverage.md.
