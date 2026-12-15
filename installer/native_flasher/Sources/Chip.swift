import Foundation

/// The two chips Zitro runs on. Everything that differs between them lives here.
/// Values from esptool v4.7.0, esptool/targets/esp32.py and esp32s3.py.
enum Chip: String {
    /// M5StickC Plus2
    case esp32
    /// M5Stack StickS3
    case esp32s3

    /// What the ROM loader reads at 0x40001000. Only the original ESP32 has 0x00f01d83 there.
    static let magicRegister: UInt32 = 0x4000_1000

    init?(magic: UInt32) {
        switch magic {
        case 0x00f0_1d83: self = .esp32
        case 0x0000_0009: self = .esp32s3
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .esp32: return "ESP32"
        case .esp32s3: return "ESP32-S3"
        }
    }

    /// The stick Zitro's firmware for this chip is built for
    var board: String {
        switch self {
        case .esp32: return "M5StickC Plus2"
        case .esp32s3: return "StickS3"
        }
    }

    /// "an M5StickC Plus2", "a StickS3"
    var aBoard: String {
        switch self {
        case .esp32: return "an M5StickC Plus2"
        case .esp32s3: return "a StickS3"
        }
    }

    /// Chip ID in an app image's extended header (esp_image_header_t, bytes 12-13)
    var imageChipID: UInt16 {
        switch self {
        case .esp32: return 0
        case .esp32s3: return 9
        }
    }

    /// Where the second stage bootloader sits in the flash
    var bootloaderOffset: UInt32 {
        switch self {
        case .esp32: return 0x1000
        case .esp32s3: return 0x0
        }
    }

    struct Stub {
        let textStart: UInt32
        let dataStart: UInt32
        let entry: UInt32
        let text: Data
        let data: Data
    }

    var stub: Stub {
        switch self {
        case .esp32:
            return Stub(textStart: ESP32Stub.textStart, dataStart: ESP32Stub.dataStart, entry: ESP32Stub.entry,
                        text: ESP32Stub.textData, data: ESP32Stub.dataData)
        case .esp32s3:
            return Stub(textStart: ESP32S3Stub.textStart, dataStart: ESP32S3Stub.dataStart, entry: ESP32S3Stub.entry,
                        text: ESP32S3Stub.textData, data: ESP32S3Stub.dataData)
        }
    }

    /// SPI1 registers that read the flash's JEDEC ID
    struct SPIRegisters {
        let base: UInt32
        let usr: UInt32
        let usr2: UInt32
        let mosiLength: UInt32
        let misoLength: UInt32
        let w0: UInt32
    }

    var spi: SPIRegisters {
        switch self {
        case .esp32:
            return SPIRegisters(base: 0x3ff4_2000, usr: 0x1c, usr2: 0x24, mosiLength: 0x28, misoLength: 0x2c, w0: 0x80)
        case .esp32s3:
            return SPIRegisters(base: 0x6000_2000, usr: 0x18, usr2: 0x20, mosiLength: 0x24, misoLength: 0x28, w0: 0x58)
        }
    }
}

/// ESP32-S3 registers for talking to it over its own USB (esptool's esp32s3.py)
enum ESP32S3USB {
    /// A variable in the ROM's .bss: which port the ROM loader talks on
    static let uartNumberRegister: UInt32 = 0x3fce_f14c
    static let usbOTG: UInt32 = 3
    static let usbSerialJTAG: UInt32 = 4
    /// Largest RAM and flash block the ROM takes over USB-OTG
    static let otgBlockSize = 0x800

    static let rtcBase: UInt32 = 0x6000_8000
    static let wdtConfig0 = rtcBase + 0x98
    static let wdtConfig1 = rtcBase + 0x9c
    /// Enabled, first stage "reset system and RTC", with esptool's pulse lengths (its watchdog reset)
    static let wdtResetSystem: UInt32 = 1 << 31 | 5 << 28 | 1 << 8 | 2
    static let wdtWriteProtect = rtcBase + 0xb0
    static let wdtKey: UInt32 = 0x50d8_3aa1
    static let swdConfig = rtcBase + 0xb4
    static let swdAutoFeed: UInt32 = 1 << 31
    static let swdWriteProtect = rtcBase + 0xb8
    static let swdKey: UInt32 = 0x8f1d_312a

    /// The boot pins as they were read at the last reset of the whole system. Bit 3 clear: ROM loader
    static let strapRegister: UInt32 = 0x6000_4038
    static let strapNormalBoot: UInt32 = 1 << 3
    /// Firmware can ask for the ROM loader at the next reset here
    static let option1 = rtcBase + 0x12c
    static let forceDownloadBoot: UInt32 = 1
}
