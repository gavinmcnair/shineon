import CoreBluetooth
import Foundation
import ShineKit

let usage = """
usage: shined discover|sync|time|lights|erase [--count n] [--set HH:MM] [--timeout seconds] [--all]
  sync       register the next Shine, set its time and download its data; once 10
             files have built up, erase all but one after storing them
  time       read the clock of the next Shine without changing it
  erase      ERASE activity from the next registered Shine, after storing every file
  --count    with erase: send at most n erase commands (default 1)
  lights     play each light pattern on the next Shine and report which it accepts
  export <folder>  write each registered Shine's history to a CSV file
  --set      with time: set the clock to HH:MM today, to test the display
  discover   wait for a Shine (tap it), dump its services and values, disconnect
  --timeout  how long to wait for it to advertise (default 120)
  --all      also log every other advertising device, for troubleshooting
"""

var arguments = Array(CommandLine.arguments.dropFirst())

// Export needs only the database, not the radio.
if arguments.first == "export" {
    guard arguments.count == 2 else {
        print(usage)
        exit(2)
    }
    do {
        let database = try ShineDatabase()
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for device in try database.devices() {
            let file = folder.appendingPathComponent("\(device.serial).csv")
            try database.csv(serial: device.serial)
                .write(to: file, atomically: true, encoding: .utf8)
            print("Wrote \(file.path)")
        }
        exit(0)
    } catch {
        print("FAILED: \(error)")
        exit(1)
    }
}
guard let mode = arguments.first, ["discover", "sync", "time", "erase", "lights"].contains(mode) else {
    print(usage)
    exit(2)
}
arguments.removeFirst()

var timeout: TimeInterval = 120
var logAll = false
var testTime: Date?
var eraseLimit = 1
while !arguments.isEmpty {
    switch arguments.removeFirst() {
    case "--timeout":
        guard !arguments.isEmpty, let value = TimeInterval(arguments.removeFirst()) else {
            print(usage)
            exit(2)
        }
        timeout = value
    case "--count":
        guard mode == "erase", !arguments.isEmpty, let value = Int(arguments.removeFirst()),
              value > 0 else {
            print(usage)
            exit(2)
        }
        eraseLimit = value
    case "--set":
        let parts = (arguments.isEmpty ? "" : arguments.removeFirst())
            .split(separator: ":").compactMap { Int($0) }
        guard mode == "time", parts.count == 2, (0..<24).contains(parts[0]),
              (0..<60).contains(parts[1]),
              let date = Calendar.current.date(
                bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
        else {
            print(usage)
            exit(2)
        }
        testTime = date
    case "--all":
        logAll = true
    default:
        print(usage)
        exit(2)
    }
}

let logURL = ShineDatabase.dataDirectory.appendingPathComponent("logs/\(mode)-\(Int(Date().timeIntervalSince1970)).log")

Task {
    do {
        try Log.shared.open(logURL)
        log("Log file: \(logURL.path)")
        let manager = ShineBLEManager()
        manager.logAllAdvertisements = logAll
        try await manager.waitUntilPoweredOn()
        log("Scanning for up to \(Int(timeout))s. Tap or triple-tap the Shine now.")
        let (peripheral, sighting) = try await manager.scanForShine(timeout: timeout)
        try await manager.connect(peripheral)
        log("Connected to \(peripheral.name ?? "?")")
        do {
            if mode == "sync" {
                guard let serial = sighting.serial else {
                    throw ProtocolError.unexpectedReply("no serial in advertisement")
                }
                let database = try ShineDatabase()
                var record = try database.devices().first { $0.serial == serial }
                    ?? DeviceRecord(serial: serial) // syncing also registers it
                try await manager.sync(peripheral, record: &record, database: database, animate: true)
                try database.save(record)
                log("Result: \(record)")
            } else if mode == "time" {
                let session = try await ShineSession.open(manager, peripheral)
                if let testTime {
                    try await session.setClock(
                        timeZone: .current, shift: testTime.timeIntervalSinceNow)
                }
                for (name, request) in [
                    ("triple tap setting", ShineCommand.getTripleTap),
                    ("tagging state", ShineCommand.getTaggingState),
                    ("current points", ShineCommand.getPoints),
                ] {
                    log("\(name): \(try await session.get(request).hex)")
                }
                log("files waiting: \(try await session.fileCount())")
                let time = try await session.time()
                log("Watch: \(time.date), offset \(time.offsetMinutes) min, "
                    + "\(String(format: "%.1f", time.date.timeIntervalSinceNow))s from this Mac")
            } else if mode == "erase" {
                let database = try ShineDatabase()
                guard let serial = sighting.serial,
                      try database.devices().contains(where: { $0.serial == serial }) else {
                    throw ProtocolError.unexpectedReply("not a registered Shine")
                }
                try await manager.drain(
                    peripheral, serial: serial, database: database, limit: eraseLimit)
            } else if mode == "lights" {
                let session = try await ShineSession.open(manager, peripheral)
                for (index, effect) in LightEffect.all.enumerated() {
                    do {
                        try await session.play(effect)
                        log("LIGHT \(index + 1) \(effect.name): accepted")
                        try await Task.sleep(nanoseconds: 5_000_000_000)
                    } catch let error as NSError where error.domain == CBATTErrorDomain {
                        log("LIGHT \(index + 1) \(effect.name): rejected")
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                }
            } else {
                try await manager.dumpGATT(of: peripheral)
            }
        } catch {
            await manager.disconnect(peripheral)
            throw error
        }
        await manager.disconnect(peripheral)
        log("Done")
        exit(0)
    } catch {
        log("FAILED: \(error)")
        exit(1)
    }
}
dispatchMain()
