import Compression
import CryptoKit
import Foundation

/// Failures the installer app shows in plain words. `code` is stable; the app switches on it.
struct FlashFailure: Error {
    let code: String
    let message: String
}

// MARK: - Firmware package

struct FirmwareManifest: Decodable {
    struct Part: Decodable {
        let name: String
        let file: String
        let offset: UInt32
        let size: Int
        let sha256: String
    }
    /// Flash regions overwritten with 0xFF, e.g. the spot where old installers left a config file.
    struct Wipe: Decodable {
        let name: String
        let offset: UInt32
        let size: Int
    }
    let firmware: String
    /// "esp32" (M5StickC Plus2) or "esp32s3" (StickS3): the flasher refuses any other chip
    let chip: String
    let minFlashBytes: Int
    let parts: [Part]
    let wipes: [Wipe]
}

/// One region to put into the flash, ready to send.
struct FlashImage {
    let name: String
    let offset: UInt32
    let data: Data
    let compressed: Data
    let md5: Data
}

/// Reads the package and refuses it if anything doesn't match the manifest. Runs before the stick is touched.
func loadFirmwarePackage(directory: String) throws -> (manifest: FirmwareManifest, chip: Chip, images: [FlashImage]) {
    let corrupt = { (detail: String) in
        FlashFailure(code: "firmware-corrupt", message: "The installer's firmware files are damaged (\(detail)). Please download the installer again.")
    }

    let manifestURL = URL(fileURLWithPath: directory).appendingPathComponent("manifest.json")
    guard let raw = try? Data(contentsOf: manifestURL),
          let manifest = try? JSONDecoder().decode(FirmwareManifest.self, from: raw) else {
        throw corrupt("manifest.json")
    }
    guard !manifest.parts.isEmpty, manifest.minFlashBytes > 0 else { throw corrupt("empty manifest") }
    guard let chip = Chip(rawValue: manifest.chip) else { throw corrupt("unknown chip \(manifest.chip)") }

    var images: [FlashImage] = []
    for part in manifest.parts {
        guard !part.file.contains("/"), !part.file.contains("..") else { throw corrupt(part.file) }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(part.file)
        guard let data = try? Data(contentsOf: url), data.count == part.size else { throw corrupt(part.file) }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == part.sha256.lowercased() else { throw corrupt(part.file) }
        images.append(try makeImage(name: part.name, offset: part.offset, data: data))
    }

    // The bootloader and the app must be built for this chip and sit where it looks for them.
    // Catches a package put together from the other stick's build.
    for offset in [chip.bootloaderOffset, 0x10000] {
        guard let image = images.first(where: { $0.offset == offset }) else {
            throw corrupt(String(format: "nothing at 0x%x for the %@", offset, chip.name))
        }
        let header = [UInt8](image.data.prefix(16))
        guard header.count == 16, header[0] == 0xe9,
              UInt16(header[12]) | UInt16(header[13]) << 8 == chip.imageChipID else {
            throw corrupt("\(image.name) is not built for the \(chip.name)")
        }
    }
    for wipe in manifest.wipes {
        images.append(try makeImage(name: wipe.name, offset: wipe.offset, data: Data(repeating: 0xff, count: wipe.size)))
    }

    // No region may overlap another or run off the end of the flash
    let sorted = images.sorted { $0.offset < $1.offset }
    for (i, image) in sorted.enumerated() {
        let end = Int(image.offset) + image.data.count
        guard image.offset % 4096 == 0, !image.data.isEmpty, end <= manifest.minFlashBytes else { throw corrupt(image.name) }
        if i + 1 < sorted.count, end > Int(sorted[i + 1].offset) { throw corrupt(image.name) }
    }
    return (manifest, chip, images)
}

private func makeImage(name: String, offset: UInt32, data: Data) throws -> FlashImage {
    FlashImage(
        name: name,
        offset: offset,
        data: data,
        compressed: try zlibCompress(data),
        md5: Data(Insecure.MD5.hash(data: data))  // Only to compare with what the chip reports
    )
}

/// A zlib stream (RFC 1950), which is what the stub inflates. COMPRESSION_ZLIB alone gives raw deflate.
func zlibCompress(_ data: Data) throws -> Data {
    let capacity = data.count + data.count / 16 + 1024
    var raw = Data(count: capacity)
    let written = raw.withUnsafeMutableBytes { dst in
        data.withUnsafeBytes { src in
            compression_encode_buffer(
                dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                nil, COMPRESSION_ZLIB)
        }
    }
    guard written > 0 else { throw FlashFailure(code: "firmware-corrupt", message: "Could not compress the firmware.") }

    var a: UInt32 = 1, b: UInt32 = 0
    for byte in data {
        a = (a + UInt32(byte)) % 65521
        b = (b + a) % 65521
    }
    let adler = (b << 16) | a

    var stream = Data([0x78, 0x9c])
    stream.append(raw.prefix(written))
    stream.append(contentsOf: [UInt8(adler >> 24), UInt8((adler >> 16) & 0xff), UInt8((adler >> 8) & 0xff), UInt8(adler & 0xff)])
    return stream
}

// MARK: - Flasher

final class Flasher {
    private static let romBaud = 115200
    /// A StickS3 is back on USB within a few seconds of a reset
    private static let reconnectSeconds: TimeInterval = 15

    private let port: SerialPort
    private let esp32: ESP32Protocol
    private let resetStyle: ResetStyle
    /// The USB device we opened, nil when it isn't one (the tests' pseudo-terminal). After a reset,
    /// the settings may only go to a port that is this same device: same serial number (the chip's MAC).
    private let device: USBPort?
    /// Tells the user what's going on during long waits. Any line also keeps the app's watchdog quiet.
    var note: (String) -> Void = { print($0) }

    /// On the StickS3 the port belongs to the chip: it can't drop the chip into its loader just by being opened
    var isNativeUSB: Bool { resetStyle == .usbJTAG }

    init(portPath: String, resetStyle: ResetStyle) throws {
        port = SerialPort(path: portPath)
        esp32 = ESP32Protocol(port: port)
        esp32.resetStyle = resetStyle
        self.resetStyle = resetStyle
        device = usbPort(atPath: portPath)
        try port.open()
    }

    func disconnect() {
        port.close()
    }

    /// Everything here only reads from the chip (and, on an ESP32-S3, calms its watchdogs).
    /// Refuses the wrong board before any write. `expected` nil takes either chip.
    func connect(expected: Chip?, minFlashBytes: Int, baud: Int) throws -> (chip: Chip, flashSize: Int) {
        try port.setBaud(Flasher.romBaud)
        try esp32.enterBootloader()
        try syncAcrossReconnects()

        let chip = try esp32.detectChip()
        if let expected = expected, chip != expected {
            throw ESP32Error.chipMismatch(found: chip, expected: expected)
        }
        try esp32.prepareChip()
        try esp32.spiAttach()
        try esp32.uploadStub()

        let flashSize = try esp32.flashSizeBytes()
        guard flashSize >= minFlashBytes else { throw ESP32Error.flashTooSmall(flashSize) }
        try esp32.setFlashSize(flashSize)

        // Native USB has no baud rate: the data always goes at USB speed
        if baud != Flasher.romBaud && !isNativeUSB {
            try esp32.changeBaud(to: baud, from: Flasher.romBaud)
        }
        return (chip, flashSize)
    }

    /// The reset into the ROM loader can take a StickS3's port away for a moment. Then the loader
    /// is waiting on the port that comes back, and a sync without another reset finds it.
    private func syncAcrossReconnects() throws {
        var reconnects = 0
        while true {
            do {
                try esp32.sync()
                return
            } catch let error as SerialPortError where isNativeUSB && reconnects < 2 && Flasher.isDisconnect(error) {
                reconnects += 1
                try reconnect(until: Date().addingTimeInterval(Flasher.reconnectSeconds))
            }
        }
    }

    private static func isDisconnect(_ error: SerialPortError) -> Bool {
        switch error {
        case .readFailed, .writeFailed, .configFailed: return true
        default: return false
        }
    }

    /// Waits for the StickS3's port to come back. Only the same device counts: the settings sent next
    /// hold WiFi passwords and keys, and must never go to another device that shows up meanwhile.
    private func reconnect(until deadline: Date) throws {
        port.close()
        var lastNote = Date.distantPast
        while Date() < deadline {
            if Date().timeIntervalSince(lastNote) >= 3 {
                note("Waiting for the stick's USB port to come back")
                lastNote = Date()
            }
            if let path = returningPort() {
                // A port that's just appearing may not open at once
                usleep(300_000)
                port.path = path
                do {
                    try port.open()
                    // Still our device now that it's open: nothing else took the name in between
                    if returningPort() == path {
                        note("Back on \((path as NSString).lastPathComponent)")
                        return
                    }
                    port.close()
                } catch SerialPortError.busy(let detail) {
                    throw SerialPortError.busy(detail)
                } catch {
                    port.close()
                }
            }
            usleep(250_000)
        }
        throw SerialPortError.gone
    }

    /// Our device's port, if it's back. A USB device must show the same serial number (or, without
    /// one, sit at the same USB location), under its old name or a new one. A port we can't identify
    /// only counts under its old name, and only if what we opened couldn't be identified either.
    private func returningPort() -> String? {
        guard let device = device else {
            return FileManager.default.fileExists(atPath: port.path) && usbPort(atPath: port.path) == nil ? port.path : nil
        }
        let ports = usbSerialPorts().filter { $0.isSameDevice(as: device) }
        if ports.contains(where: { $0.path == port.path }) { return port.path }
        return ports.count == 1 ? ports[0].path : nil
    }

    /// Writes all images and has the chip confirm each one from its flash.
    func write(_ images: [FlashImage], progress: (Int, String) -> Void) throws {
        let total = images.reduce(0) { $0 + $1.compressed.count }
        var sent = 0

        let blockSize = esp32.flashWriteSize
        for image in images {
            let compressed = image.compressed
            let blocks = (compressed.count + blockSize - 1) / blockSize
            try esp32.deflateBegin(
                uncompressedSize: UInt32(image.data.count),
                blocks: UInt32(blocks),
                blockSize: UInt32(blockSize),
                offset: image.offset)

            for block in 0..<blocks {
                let start = compressed.startIndex + block * blockSize
                let chunk = compressed.subdata(in: start..<min(start + blockSize, compressed.endIndex))
                try esp32.deflateData(chunk, sequence: UInt32(block))
                sent += chunk.count
                progress(sent * 100 / max(total, 1), image.name)
            }

            try esp32.waitForWrites(timeout: max(10, Double(image.data.count) / 1_048_576 * 40))
            let actual = try esp32.flashMD5(offset: image.offset, size: UInt32(image.data.count))
            guard actual == image.md5 else { throw ESP32Error.verifyFailed(image.name) }
        }
        try esp32.finishFlashing()
    }

    /// Starts the firmware. The port stays at 115200 for provisioning.
    func restartStick() throws {
        do {
            try port.setBaud(Flasher.romBaud)
            try esp32.startFirmware()
        } catch let error as SerialPortError where isNativeUSB && Flasher.isDisconnect(error) {
            // The StickS3 took its port along into the reset. waitUntilRunning() waits for it to come back.
        }
    }

    /// Asks the firmware until it answers. False when it doesn't in time.
    /// A StickS3's port may go away while it restarts: it's waited for, within the same time.
    func waitUntilRunning(timeout: TimeInterval) throws -> Bool {
        port.flush()
        let ready = Data("@@ZITRO READY".utf8)
        var seen = Data()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            do {
                try port.write(Data("zitro-ping\n".utf8))
                let waitUntil = Date().addingTimeInterval(1)
                while Date() < waitUntil {
                    seen.append(try port.readAvailable(timeout: 0.1))
                    if seen.range(of: ready) != nil { return true }
                    if seen.count > 8192 { seen = Data(seen.suffix(64)) }
                }
            } catch let error as SerialPortError where isNativeUSB && Flasher.isDisconnect(error) {
                // The port is the chip's own: it's back as soon as the chip runs, long before Zitro is ready
                try reconnect(until: min(deadline, Date().addingTimeInterval(Flasher.reconnectSeconds)))
            }
        }
        return false
    }

    // MARK: Provisioning

    /// Hands settings to the running firmware. It validates them, stores them and restarts.
    /// The device's serial output is never printed: its log can name the WiFi network.
    func provision(settings: Data, bootTimeout: TimeInterval = 120) throws {
        guard !settings.contains(0x0a), !settings.contains(0x0d) else {
            throw FlashFailure(code: "settings-failed", message: "The settings could not be prepared.")
        }
        guard try waitUntilRunning(timeout: bootTimeout) else {
            throw FlashFailure(code: "settings-failed", message: "The stick did not answer after restarting.")
        }

        usleep(100_000)
        port.flush()
        try port.write(Data("provision ".utf8) + settings + Data("\n".utf8))

        let ok = Data("@@PROVISION OK".utf8)
        let fail = Data("@@PROVISION FAIL".utf8)
        var reply = Data()
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            reply.append(try port.readAvailable(timeout: 0.1))
            if reply.range(of: ok) != nil { return }
            if let range = reply.range(of: fail) {
                usleep(100_000)
                reply.append(try port.readAvailable(timeout: 0.1))
                let tail = reply[range.upperBound...].prefix { $0 != 0x0a && $0 != 0x0d }
                let reason = String(decoding: tail, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                throw FlashFailure(code: "settings-rejected", message: Flasher.explain(rejection: reason))
            }
        }
        throw FlashFailure(code: "settings-failed", message: "The stick did not confirm the settings.")
    }

    private static func explain(rejection reason: String) -> String {
        switch reason {
        case "ssid": return "The stick rejected the WiFi name (1 to 32 bytes)."
        case "password": return "The stick rejected the WiFi password (empty, or 8 to 63 characters)."
        case "provider": return "The stick does not know this AI service."
        case "key": return "The stick rejected the API key (8 to 300 characters, no spaces)."
        case "text": return "The stick rejected the AI service details. A custom address must start with https://."
        default: return "The stick rejected the settings."
        }
    }
}

func findSerialPorts() -> [String] {
    let prefixes = ["cu.usbserial", "cu.wchusbserial", "cu.SLAB_USBtoUART", "cu.usbmodem"]
    let files = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
    return files
        .filter { name in prefixes.contains { name.hasPrefix($0) } }
        .map { "/dev/\($0)" }
        .sorted()
}
