import Foundation
import IOKit
import IOKit.serial

enum USBVendor {
    /// WCH USB serial chip: the M5StickC Plus2
    static let wch = 0x1A86
    /// Espressif: the ESP32-S3's own USB, the StickS3
    static let espressif = 0x303A
}

/// A serial port of a USB device
struct USBPort {
    let path: String
    let vendor: Int
    /// The USB serial number. An ESP32-S3's USB-Serial/JTAG port gives its MAC address here.
    let serial: String?
    /// Where it's plugged in
    let location: Int?

    /// Whether this is the same device as `other`, wherever it shows up. By serial number when
    /// both have one, else by USB location. A device telling nothing about itself is never the same.
    func isSameDevice(as other: USBPort) -> Bool {
        guard vendor == other.vendor else { return false }
        if let serial = serial, !serial.isEmpty, let otherSerial = other.serial, !otherSerial.isEmpty {
            return serial == otherSerial
        }
        if serial == nil, other.serial == nil, let location = location, let otherLocation = other.location {
            return location == otherLocation
        }
        return false
    }
}

/// The tests can't plug in USB devices: they describe them in a JSON file named by this variable,
/// [{"path": ..., "vendor": ..., "serial": ..., "location": ...}], read anew on every call.
private let testPortsVariable = "ESP32FLASH_TEST_USB_PORTS"

/// Serial ports of USB devices. Ports that aren't USB (Bluetooth, the tests' pseudo-terminals) are left out.
func usbSerialPorts() -> [USBPort] {
    if let file = ProcessInfo.processInfo.environment[testPortsVariable] {
        guard let raw = try? Data(contentsOf: URL(fileURLWithPath: file)),
              let list = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let path = entry["path"] as? String, let vendor = entry["vendor"] as? Int else { return nil }
            return USBPort(path: path, vendor: vendor, serial: entry["serial"] as? String, location: entry["location"] as? Int)
        }
    }

    guard let matching = IOServiceMatching(kIOSerialBSDServiceValue) else { return [] }
    var iterator: io_iterator_t = 0
    // 0 is the default main port (kIOMainPortDefault needs macOS 12)
    guard IOServiceGetMatchingServices(0, matching, &iterator) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iterator) }

    let parents = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
    var ports: [USBPort] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault, parents)
        }
        guard let path = IORegistryEntryCreateCFProperty(service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String,
              let vendor = property("idVendor") as? Int
        else { continue }
        ports.append(USBPort(path: path, vendor: vendor,
                             // The older name, then the newer USB stack's (IOKit's USBSpec.h has both)
                             serial: (property("USB Serial Number") ?? property("kUSBSerialNumberString")) as? String,
                             location: property("locationID") as? Int))
    }
    return ports.sorted { $0.path < $1.path }
}

func usbPort(atPath path: String) -> USBPort? {
    usbSerialPorts().first { $0.path == path }
}

/// USB vendor ID behind a serial port, nil when it isn't a USB device we can see
func usbVendor(ofPort path: String) -> Int? {
    usbPort(atPath: path)?.vendor
}
