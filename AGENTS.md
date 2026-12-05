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

## Agent Workflow Instructions
- Before modifying BLE command payloads, verify the target device's discovered Service and Characteristic UUIDs from the user's hardware logs, as Shine 1 and Shine 2 firmware revisions may differ.
- Provide copy-pasteable Swift code with clear instructions for running via Xcode (`Command Line Tool` or `macOS App`) or `swift build`.
- Never store or transmit user health/step data to external servers; keep all synced logs local (e.g., JSON or CSV on disk).

