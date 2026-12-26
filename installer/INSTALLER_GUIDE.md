# Zitro installer: developer guide

End-user instructions are in [README.txt](README.txt), which ships inside the DMG.

## Building a release

```bash
cd installer
NOTARY_PROFILE=<keychain profile> ./rebuild_installer.sh   # or NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER
./publish.sh                                               # uploads the DMG to zitro.spot
```

`./rebuild_installer.sh --no-notarize` makes a local test build. Do not publish those.

The script stops at the first problem. An earlier DMG stays in place until the new one has passed every check.

| Step | What it does | What it protects against |
|---|---|---|
| Compile | Both sticks, each in a fresh build folder, from the sketch as it is now (StickS3: `scripts/sticks3_libraries.sh`) | Shipping old firmware |
| Package | One package per stick, `firmware/plus2` and `firmware/sticks3`. Each part must match its build's merged image at its offset; the partition table must match; nothing may overlap the settings; bootloader and app must carry the stick's chip ID | Wrong offsets, stale files, one stick's firmware in the other's package |
| Scan | No credentials in the firmware | Keys compiled in |
| Test | The real flasher against a simulated ESP32 and ESP32-S3 | Regressions, including failures a real stick can't produce |
| Sign, notarize | Developer ID, hardened runtime, Apple's notary | Gatekeeper blocking the app |
| Check | Opens the final DMG and checks what's really inside: both packages, each for its chip, from the same build | Everything above going wrong anyway |

Output goes to ignored folders. Nothing built is checked into git: an old build in git is how an API key spread.

## The installer page for Linux

`https://zitro.spot/install.html` (`webpage2/install.html`, `install.js`, `flasher.js`) installs the same packages from the browser. After `./publish.sh`, run `./publish_web.sh`: it checks both packages again, uploads them to a folder of their own and prints its name for `FIRMWARE` in `install.js`. Change that line and upload the page only after the folder is online. `tests/web-installer` runs the page's flasher against simulated sticks.

## How an install works

The app offers only USB serial ports with a known USB vendor ID: WCH (`0x1A86`) is an M5StickC Plus2, Espressif (`0x303A`) a StickS3. Everything else is left out, because a device that never reads its port is exactly what once made the installer hang. The app picks the firmware package by that vendor ID: `firmware/plus2` or `firmware/sticks3`.

| | M5StickC Plus2 | StickS3 |
|---|---|---|
| Chip | ESP32 | ESP32-S3 |
| USB | WCH USB serial chip | The chip's own USB-Serial/JTAG port |
| Into the ROM loader | Classic DTR/RTS sequence | esptool's USB-JTAG sequence |
| Bootloader at | `0x1000` | `0x0` |
| Partitions, boot selector, app | `0x8000`, `0xe000`, `0x10000` | the same |
| Speed | 460800 baud, retry at 115200 | USB speed, no baud rate |
| Old installer's SPIFFS wipe | yes | no (none ever ran on it) |

1. `esp32flash` checks every firmware file against `manifest.json`, and that the bootloader and the app are built for the chip the manifest names (`"chip": "esp32"` or `"esp32s3"`). A mismatch stops here, before the stick is touched.
2. It resets the stick into the ROM loader (the reset style comes from the port's USB vendor) and reads the chip's magic value. Anything but the manifest's chip stops here: an ESP32-S3 doesn't take the Plus2's firmware and an ESP32 doesn't take the StickS3's.
3. On an ESP32-S3 it does what esptool does over USB-Serial/JTAG: switches off the RTC watchdog and lets the super watchdog feed itself, or else nothing feeds them during the write and they reset the chip.
4. It uploads the chip's esptool stub (v4.7.0, the tests pin both hashes) and reads the flash size. Under 8 MB stops here.
5. It writes each region, compressed. On the Plus2 at 460800 baud with one retry at 115200; 921600 loses data on this board. The chip then computes an MD5 from its flash and it must match.
6. It restarts the stick with a pulse on the reset line. A StickS3 that was put into download mode by hand would only come back in its ROM loader: the pulse doesn't read the boot pins again (bit 3 of `GPIO_STRAP`, `0x60004038`, stays clear). There the RTC watchdog resets the whole system, like esptool's watchdog reset. Installer 1.3 didn't do this and said "Zitro is installed!" over a stick that wasn't running.
7. On a StickS3 without settings to send: it asks `zitro-ping` for up to 20 s. Without an answer it prints `@@NOT-STARTED`: the firmware is written and verified, so the app still says "installed", but adds to press the power button once.
8. With settings: it waits for the firmware to answer, then sends them, and waits for its answer. The StickS3's firmware reads them on its USB CDC serial (`USBMode=hwcdc`), the same commands as on the Plus2.

The StickS3's port belongs to the chip, so a reset can take it away for a moment, and it can come back under another name. `esp32flash` waits up to 15 s for it, while connecting and before sending settings, and prints a line every few seconds so the app's watchdog stays quiet. It only takes the same device back: same USB serial number (the chip's MAC), or the same USB location if it has none. Settings never go to another device that shows up meanwhile. If it doesn't come back: `@@ERROR port-gone`, or `settings-failed` once the firmware is written.

A StickS3 in deep sleep isn't on USB at all, and in light sleep its port is listed but doesn't answer. The app says to press the power button once. If the USB reset still can't reach the ROM loader (asleep, or firmware such as UiFlow2 that took over the USB port), the app shows M5Stack's manual way into download mode: hold the power button for about 2 seconds until the green LED blinks, let go, and try again. "Try again" takes the StickS3's new port when its name changed.

Nothing waits forever. The port stays non-blocking. If the device takes no data for 5 s, `esp32flash` ends with `@@ERROR stalled`, and its exit doesn't wait for unsent data either. On a blocking port, a StickS3 running UiFlow2 left the flasher stuck for good in its exit. It still held the port, so the next install hung in `open()`, which no time limit inside `esp32flash` can catch. That's why the app also gives up: when there's no line within 20 s before the port is open, or 150 s of silence after that. It then shows `not-responding` and doesn't wait for the flasher to end.

`0x9000-0xDFFF` (settings) is never written, so an update keeps the keys and WiFi networks. On the Plus2 the first sector of the unused SPIFFS partition is wiped, because installers before 1.1 left credentials there in plain text.

## Settings over USB

The installer page (`webpage2/install.js`) sends the same settings over Web Serial. The app passes settings to `esp32flash` on stdin, never as arguments or files. `esp32flash` never prints the stick's serial output, because it can name WiFi networks.

```
> zitro-ping
< @@ZITRO READY
> provision {"provider":"openai","apiKey":"...","ssid":"...","password":"..."}
< @@PROVISION OK                  (then the stick restarts)
< @@PROVISION FAIL <kind>         (json, provider, ssid, password, key, text, unknown)
```

All or nothing, and fields left out keep what's stored. The firmware checks with the same functions as the setup page (`ai_payload.ino`). There is no command to read a key back. Details: [docs/CONFIG_HANDOVER.md](../docs/CONFIG_HANDOVER.md).

## Tests

```bash
python3 native_flasher/tests/run_tests.py    # no hardware needed
../test/host/run_tests.sh                    # firmware's settings rules
```

The simulated stick can't show real USB timing. Checked on a real StickS3 on 2026-12-15 with installer 1.3: writing from manual download mode, the watchdog writes, the stub, `zitro-ping` over its USB, and the watchdog reset out of manual download mode (sent by hand with esptool's library). With UiFlow2 on it, the first try ends in `stalled` and the stick needs manual download mode. On 2026-12-24 1.4's flasher installed the release firmware on a real StickS3 running Zitro, restarted it and got `zitro-ping` back. Not checked yet: 1.4's restart out of manual download mode on a real stick, real settings sent to a StickS3, and 1.3 or later on a Plus2.

Testing on a real stick overwrites its firmware. Back up its settings first if they matter:

```bash
esptool.py --chip esp32 --port <port> --baud 115200 read_flash 0x9000 0x5000 nvs.bin     # Plus2
esptool.py --chip esp32s3 --port <port> read_flash 0x9000 0x5000 nvs.bin                 # StickS3
```

That file holds API keys and WiFi passwords in plain text: `chmod 600` it and delete it afterwards.
