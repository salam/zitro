import Foundation
import IOKit
import IOKit.serial

enum USBVendor {
    /// WCH USB serial chip: the M5StickC Plus2
    static let wch = 0x1A86
    /// Espressif: the ESP32-S3's own USB, the StickS3
    static let espressif = 0x303A
}

/// Serial ports of USB devices with their vendor ID. Ports that aren't USB (Bluetooth, the tests'
/// pseudo-terminals) are left out.
func usbSerialPorts() -> [(path: String, vendor: Int)] {
    guard let matching = IOServiceMatching(kIOSerialBSDServiceValue) else { return [] }
    var iterator: io_iterator_t = 0
    // 0 is the default main port (kIOMainPortDefault needs macOS 12)
    guard IOServiceGetMatchingServices(0, matching, &iterator) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iterator) }

    var ports: [(path: String, vendor: Int)] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        guard let path = IORegistryEntryCreateCFProperty(service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String,
              let vendor = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "idVendor" as CFString, kCFAllocatorDefault,
                                                           IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
        else { continue }
        ports.append((path, vendor))
    }
    return ports.sorted { $0.path < $1.path }
}

/// USB vendor ID behind a serial port, nil when it isn't a USB device we can see
func usbVendor(ofPort path: String) -> Int? {
    usbSerialPorts().first { $0.path == path }?.vendor
}
