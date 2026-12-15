# esp32flash

The command line flasher inside the Zitro installer. Swift, no dependencies, universal binary.

```bash
./build.sh
bin/esp32flash --detect
bin/esp32flash --port /dev/cu.usbserial-XXXX --info                         # Identifies the board, changes nothing
bin/esp32flash --port /dev/cu.usbserial-XXXX --install ../firmware/plus2    # M5StickC Plus2, keeps stored settings
bin/esp32flash --port /dev/cu.usbmodemXXXX --install ../firmware/sticks3    # StickS3, keeps stored settings
echo '{"ssid":"Home","password":"secret123"}' | bin/esp32flash --port /dev/cu.usbserial-XXXX --provision
```

It only writes what a verified firmware package lists, only to the chip the package's manifest names (ESP32 for the Plus2, ESP32-S3 for the StickS3), and only with at least 8 MB of flash. There's no option to erase the chip or write an arbitrary file.

The stub flashers in `Sources/StubLoader.swift` are esptool v4.7.0's, unchanged; `tests/run_tests.py` pins their hashes.

See [../INSTALLER_GUIDE.md](../INSTALLER_GUIDE.md).
