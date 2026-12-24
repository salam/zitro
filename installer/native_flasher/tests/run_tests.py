#!/usr/bin/env python3
"""Runs the real esp32flash binary against a simulated ESP32 or ESP32-S3 on a pseudo-terminal.

The stick in front of you can't show what happens with the wrong chip or a bad write.
This can. Needs no hardware. Usage: run_tests.py [path to esp32flash]
"""
import base64
import hashlib
import json
import os
import pty
import re
import select
import struct
import subprocess
import sys
import tempfile
import threading
import time
import tty
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
FLASHER = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "bin", "esp32flash")
STUB_SOURCE = os.path.join(HERE, "..", "Sources", "StubLoader.swift")

# esptool v4.7.0 stub_flasher_32.json and stub_flasher_32s3.json. A single wrong byte here once crept in unnoticed.
STUBS = {
    "ESP32Stub": {"text_start": 0x400BE000, "data_start": 0x3FFDEBA8, "entry": 0x400BE5EC,
                  "text": "c3d3ddfa74e6b41710863f07a2d0496bb6f758a2011bf1d9cdd5b280479db6b9",
                  "data": "d28a40ec32f40afd656ddbc1a89b0cc042203548dfa255617b55067d80350f2f"},
    "ESP32S3Stub": {"text_start": 0x40378000, "data_start": 0x3FCB2BF8, "entry": 0x40378A50,
                    "text": "1312e30abc10f7cb2cb040a5c55ca346a1f8a80ec1e1504d21748aabb2d257e2",
                    "data": "72fa135e30e514bd723da3e075576d31de0ee5179d64458e39bd3917a3140c8a"},
}

# What each chip's ROM shows the flasher (esptool v4.7.0 targets/esp32.py and esp32s3.py)
CHIPS = {
    "esp32": {"magic": 0x00F01D83, "spi_base": 0x3FF42000, "spi_w0": 0x80, "image_id": 0,
              "bootloader": 0x1000, "stub": "ESP32Stub"},
    "esp32s3": {"magic": 0x00000009, "spi_base": 0x60002000, "spi_w0": 0x58, "image_id": 9,
                "bootloader": 0x0, "stub": "ESP32S3Stub"},
}
ESP32C3_MAGIC = 0x1B31506F
S3_UART_REG = 0x3FCEF14C
S3_WDT_CONFIG0 = 0x60008098
S3_WDT_CONFIG1 = 0x6000809C
S3_WDT_PROTECT = 0x600080B0
S3_WDT_KEY = 0x50D83AA1
S3_SWD_CONF = 0x600080B4
S3_STRAP = 0x60004038
S3_OPTION1 = 0x6000812C
FLASH_SIZE = 8 * 1024 * 1024
SECRET_KEY = "sk-test-DO-NOT-LEAK-0123456789"
SECRET_PASS = "wifi-pass-DO-NOT-LEAK"


def slip(frame):
    return b"\xc0" + frame.replace(b"\xdb", b"\xdb\xdd").replace(b"\xc0", b"\xdb\xdc") + b"\xc0"


class FakeESP32(threading.Thread):
    """ROM loader, stub and running firmware, as far as the flasher can tell."""

    def __init__(self, master, link, chip="esp32", magic=None, capacity=0x17, flip_byte_times=0, silent=False,
                 provision_reply=b"@@PROVISION OK", firmware_answers=True, deaf=False, uart_no=4,
                 vanish_on_sync=0, vanish_after_flash=False, vanish_for=1.0, usb_serial=None, return_as=None,
                 by_hand=False, force_download=False):
        super().__init__(daemon=True)
        self.master = master
        # The port's path is a symlink to the pseudo-terminal, so the port can go away and come back
        # under the same name, as a StickS3's does when it resets
        self.link = link
        self.chip = CHIPS[chip]
        self.magic = self.chip["magic"] if magic is None else magic
        self.capacity = capacity
        self.uart_no = uart_no
        self.vanish_on_sync = vanish_on_sync
        self.vanish_after_flash = vanish_after_flash
        # None: never comes back
        self.vanish_for = vanish_for
        # As what USB device the port shows up (vendor Espressif, this serial number). None: no USB
        # device at all, like a pseudo-terminal. return_as: (port name, serial) it comes back as.
        self.usb_file = os.path.join(PORTS, "usb.json") if usb_serial else None
        self.return_as = return_as
        if self.usb_file:
            self.describe_usb(link, usb_serial)
        self.vanished = 0
        self.segments = {}
        self.segment = None
        self.entry = None
        self.reg_writes = []
        self.ops = set()
        self.flip_byte_times = flip_byte_times
        self.silent = silent
        # Takes no data at all, like a board whose firmware doesn't read its USB port (a StickS3 with UiFlow2)
        self.deaf = deaf
        self.provision_reply = provision_reply
        self.firmware_answers = firmware_answers
        self.flash = bytearray(b"\xff" * FLASH_SIZE)
        self.flash[0x9000:0xE000] = b"NVS!" * (0x5000 // 4)
        # Put into download mode with the power button. The boot pins stay as they were read then, so the reset
        # line only brings the ROM loader back; a reset of the whole system reads them anew. Seen on a real StickS3.
        self.by_hand = by_hand
        self.regs = {S3_STRAP: 0x3 if by_hand else 0xB, S3_OPTION1: 1 if force_download else 0}
        self.system_resets = 0
        self.stub = False
        self.writes = 0
        self.provisioned = None
        self.inflater = None
        self.offset = 0
        self.running = True
        self.raw = bytearray()
        self.frame = None
        self.esc = False

    def vanish(self):
        """The port disappears like a resetting StickS3's, and comes back after a while."""
        self.vanished += 1
        os.unlink(self.link)
        os.close(self.master)
        self.master = None
        self.stub = False
        self.frame = None
        if self.vanish_for is None:
            return
        time.sleep(self.vanish_for)
        if self.return_as:
            name, serial = self.return_as
            self.link = os.path.join(PORTS, name)
            self.describe_usb(self.link, serial)
        self.master = new_port(self.link)

    def describe_usb(self, path, serial):
        with open(self.usb_file, "w") as handle:
            json.dump([{"path": path, "vendor": 0x303A, "serial": serial, "location": 0x01100000}], handle)

    def run(self):
        while self.running:
            if self.deaf or self.master is None:
                time.sleep(0.05)
                continue
            ready, _, _ = select.select([self.master], [], [], 0.05)
            if not ready:
                continue
            try:
                data = os.read(self.master, 65536)
            except OSError:
                time.sleep(0.01)
                continue
            if not self.silent:
                self.feed(data)

    def feed(self, data):
        for byte in data:
            if self.frame is None:
                if byte == 0xC0:
                    self.frame = bytearray()
                    self.raw.clear()
                else:
                    self.raw.append(byte)
                    if byte == 0x0A:
                        self.line(bytes(self.raw[:-1]))
                        self.raw.clear()
                continue
            if self.esc:
                self.frame.append(0xC0 if byte == 0xDC else 0xDB)
                self.esc = False
            elif byte == 0xDB:
                self.esc = True
            elif byte == 0xC0:
                frame, self.frame = bytes(self.frame), None
                if frame:
                    self.command(frame)
                else:
                    self.frame = bytearray()
            else:
                self.frame.append(byte)

    def line(self, line):
        if not self.firmware_answers or self.by_hand or self.regs[S3_OPTION1] & 1:
            return
        if line == b"zitro-ping":
            os.write(self.master, b"some boot log\r\n@@ZITRO READY\r\n")
        elif line.startswith(b"provision "):
            self.provisioned = line[10:]
            os.write(self.master, self.provision_reply + b"\r\n")

    def reply(self, op, value=0, data=b""):
        status = b"\0\0" if self.stub else b"\0\0\0\0"
        body = data + status
        os.write(self.master, slip(struct.pack("<BBHI", 1, op, len(body), value) + body))

    def command(self, frame):
        _, op, size, _ = struct.unpack("<BBHI", frame[:8])
        data = frame[8 : 8 + size]
        self.ops.add(op)
        if op == 0x08:
            if self.vanish_on_sync > 0:
                self.vanish_on_sync -= 1
                self.vanish()
                return
            # Only the ROM loader answers sync: the reset line this can't see has brought it back
            self.stub = False
            for _ in range(8):
                self.reply(op, 0x07071220)
        elif op == 0x0A:
            address = struct.unpack("<I", data[:4])[0]
            if address == 0x40001000:
                value = self.magic
            elif address == S3_UART_REG and self.chip is CHIPS["esp32s3"]:
                value = 0xAB00 | self.uart_no
            else:
                value = self.regs.get(address, 0)
            self.reply(op, value)
        elif op == 0x09:
            address, value, mask = struct.unpack("<III", data[:12])
            value = (self.regs.get(address, 0) & ~mask) | (value & mask)
            self.reg_writes.append((address, value))
            if address == self.chip["spi_base"]:
                self.regs[self.chip["spi_base"] + self.chip["spi_w0"]] = (self.capacity << 16) | 0x4020
                value = 0
            if address in (S3_WDT_CONFIG0, S3_WDT_CONFIG1) and self.regs.get(S3_WDT_PROTECT) != S3_WDT_KEY:
                self.reply(op)  # Locked: the chip ignores it
                return
            self.regs[address] = value
            self.reply(op)
            # The RTC watchdog, enabled with a time limit and "reset system and RTC" as its first stage
            if address == S3_WDT_CONFIG0 and value >> 31 and value >> 28 & 7 == 5 and self.regs.get(S3_WDT_CONFIG1):
                self.system_resets += 1
                self.stub = self.by_hand = False
                self.regs = {S3_STRAP: 0xB, S3_OPTION1: 0}
                if self.vanish_after_flash:
                    self.vanish()
        elif op == 0x05:
            size, _, _, address = struct.unpack("<IIII", data[:16])
            self.segment = address
            self.segments[address] = bytearray()
            self.reply(op)
        elif op == 0x07:
            length = struct.unpack("<I", data[:4])[0]
            self.segments[self.segment] += data[16 : 16 + length]
            self.reply(op)
        elif op in (0x0B, 0x0D, 0x02):
            self.reply(op)
        elif op == 0x06:
            self.entry = struct.unpack("<II", data[:8])[1]
            self.reply(op)
            os.write(self.master, b"OHAI")
            self.stub = True
        elif op == 0x0F:
            self.reply(op)
        elif op == 0x10:
            _, _, _, self.offset = struct.unpack("<IIII", data[:16])
            self.inflater = zlib.decompressobj()
            self.reply(op)
        elif op == 0x11:
            length = struct.unpack("<I", data[:4])[0]
            out = self.inflater.decompress(data[16 : 16 + length])
            self.flash[self.offset : self.offset + len(out)] = out
            self.offset += len(out)
            self.writes += 1
            self.reply(op)
        elif op == 0x13:
            offset, length = struct.unpack("<II", data[:8])
            digest = bytearray(hashlib.md5(self.flash[offset : offset + length]).digest())
            if self.flip_byte_times > 0:
                self.flip_byte_times -= 1
                digest[0] ^= 0xFF
            self.reply(op, 0, bytes(digest))
        elif op == 0x12:
            self.reply(op)
            if self.vanish_after_flash and not self.by_hand:
                # The restart into the firmware takes the port along
                time.sleep(0.2)
                self.vanish()
        else:
            self.reply(op)


def new_port(link):
    """A new pseudo-terminal behind `link`. Returns its master end."""
    master, slave = pty.openpty()
    tty.setraw(master)
    name = os.ttyname(slave)
    # The flasher is the port's only user, as with a real stick. Its close() at exit is then the last
    # one, which waits for unsent data: an old flasher hung there for good on a board that didn't read.
    os.close(slave)
    if os.path.lexists(link):
        os.unlink(link)
    os.symlink(name, link)
    return master


def image_header(chip):
    """An app image header (esp_image_header_t) as the ROM and the flasher see it: magic and chip ID."""
    return bytes([0xE9, 4, 2, 0x2F]) + b"\0" * 8 + struct.pack("<H", CHIPS[chip]["image_id"]) + b"\0" * 2


def make_package(directory, chip="esp32"):
    for name in os.listdir(directory):
        os.remove(os.path.join(directory, name))
    parts = []
    for name, offset, size in [("bootloader.bin", CHIPS[chip]["bootloader"], 25184), ("partitions.bin", 0x8000, 3072),
                               ("boot_app0.bin", 0xE000, 8192), ("application.bin", 0x10000, 400000)]:
        # Both compressible and random-looking content, with bytes SLIP has to escape
        data = (hashlib.sha256(name.encode()).digest() * (size // 32 + 1))[: size // 2] + os.urandom(size - size // 2)
        if name in ("bootloader.bin", "application.bin"):
            data = image_header(chip) + data[16:]
        with open(os.path.join(directory, name), "wb") as handle:
            handle.write(data)
        parts.append({"name": name, "file": name, "offset": offset, "size": size,
                      "sha256": hashlib.sha256(data).hexdigest()})
    # Only Plus2s ever ran the old installers that left settings in plain text there
    wipes = [{"name": "Old installer settings", "offset": 0x670000, "size": 0x1000}] if chip == "esp32" else []
    manifest = {"firmware": "test", "chip": chip, "minFlashBytes": FLASH_SIZE, "parts": parts, "wipes": wipes}
    with open(os.path.join(directory, "manifest.json"), "w") as handle:
        json.dump(manifest, handle)
    return manifest


class Finished:
    def __init__(self, returncode, stdout, stderr, seconds, hung):
        self.returncode, self.stdout, self.stderr, self.seconds, self.hung = returncode, stdout, stderr, seconds, hung


PORTS = tempfile.mkdtemp(prefix="esp32flash-ports-")


def run_flasher(fake_options, args, stdin=b"", timeout=120):
    port = os.path.join(PORTS, "cu.usbmodem-test")
    master = new_port(port)
    fake = FakeESP32(master, port, **fake_options)
    fake.start()
    started = time.monotonic()
    env = dict(os.environ)
    env.pop("ESP32FLASH_TEST_USB_PORTS", None)
    if fake.usb_file:
        env["ESP32FLASH_TEST_USB_PORTS"] = fake.usb_file
    process = subprocess.Popen([FLASHER, "--port", port] + args, stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    hung = False
    try:
        stdout, stderr = process.communicate(stdin, timeout=timeout)
    except subprocess.TimeoutExpired:
        # A flasher stuck in the kernel can't be killed while the port waits for data to leave.
        # Closing the other end releases it, as unplugging does on a real stick.
        hung = True
        fake.running = False
        if fake.master is not None:
            os.close(fake.master)
            fake.master = None
        process.kill()
        stdout, stderr = process.communicate()
    finally:
        fake.running = False
        fake.join(1)
        if fake.master is not None:
            os.close(fake.master)
        for name in os.listdir(PORTS):
            os.unlink(os.path.join(PORTS, name))
    return Finished(process.returncode, stdout, stderr, time.monotonic() - started, hung), fake


results = []


def check(name, condition, detail=""):
    results.append(condition)
    print(f"  {'ok  ' if condition else 'FAIL'} {name}{'' if condition else ': ' + str(detail)}")


def error_code(done):
    match = re.search(rb"@@ERROR (\S+)", done.stdout)
    return match.group(1).decode() if match else None


def check_stub(fake, name):
    pinned = STUBS[name]
    text = bytes(fake.segments.get(pinned["text_start"], b""))
    data = bytes(fake.segments.get(pinned["data_start"], b""))
    check(f"uploaded the {name} to its addresses and started it", hashlib.sha256(text).hexdigest() == pinned["text"]
          and hashlib.sha256(data).hexdigest() == pinned["data"] and fake.entry == pinned["entry"],
          f"segments {[hex(a) for a in fake.segments]}, entry {fake.entry}")


def main():
    print("Embedded stubs")
    source = open(STUB_SOURCE).read()
    structs = dict(re.findall(r"struct (\w+) \{(.*?)\n\}", source, re.S))
    check("exactly the ESP32 and ESP32-S3 stubs", sorted(structs) == sorted(STUBS), sorted(structs))
    for name, pinned in STUBS.items():
        body = structs.get(name, "")
        field = lambda key: re.search(key + r'(?:: \w+)? = "?([^"\n]+)"?', body)
        try:
            text = base64.b64decode(field("textBase64").group(1))
            data = base64.b64decode(field("dataBase64").group(1))
            numbers = [int(field(key).group(1), 16) for key in ("textStart", "dataStart", "entry")]
        except (AttributeError, ValueError):
            check(f"{name} is readable", False)
            continue
        check(f"{name} is esptool's, byte for byte", hashlib.sha256(text).hexdigest() == pinned["text"]
              and hashlib.sha256(data).hexdigest() == pinned["data"])
        check(f"{name} loads where esptool loads it",
              numbers == [pinned["text_start"], pinned["data_start"], pinned["entry"]], [hex(n) for n in numbers])

    with tempfile.TemporaryDirectory() as package:
        manifest = make_package(package)
        install = ["--install", package, "--baud", "115200"]

        print("Normal install")
        done, fake = run_flasher({}, install)
        check("succeeds", done.returncode == 0, done.stdout[-300:])
        for part in manifest["parts"]:
            expected = open(os.path.join(package, part["file"]), "rb").read()
            actual = bytes(fake.flash[part["offset"] : part["offset"] + part["size"]])
            check(f"wrote {part['file']} at {part['offset']:#x}", actual == expected)
        check("left the stored settings alone", fake.flash[0x9000:0xE000] == b"NVS!" * (0x5000 // 4))
        progress = [int(x) for x in re.findall(rb"@@PROGRESS (\d+)", done.stdout)]
        check("progress only moves forward, to 100", progress == sorted(progress) and progress[-1] == 100)
        check("sent nothing to the firmware", fake.provisioned is None)
        check_stub(fake, "ESP32Stub")
        check("left the ESP32's watchdogs alone", not any(a >= 0x60008000 for a, _ in fake.reg_writes))

        print("Old installer's leftovers")
        done, fake = run_flasher({}, install)
        check("wiped the sector with the old plain-text config", set(fake.flash[0x670000:0x671000]) == {0xFF})

        print("Settings")
        settings = json.dumps({"provider": "openai", "apiKey": SECRET_KEY, "ssid": "Café Wifi", "password": SECRET_PASS}).encode()
        done, fake = run_flasher({}, install + ["--provision"], settings)
        check("succeeds", done.returncode == 0, done.stdout[-300:])
        check("reached the firmware intact", json.loads(fake.provisioned) == json.loads(settings))
        everything = done.stdout + done.stderr
        check("no secret in the flasher's output", SECRET_KEY.encode() not in everything and SECRET_PASS.encode() not in everything)
        check("no device log in the flasher's output", b"some boot log" not in everything)

        done, fake = run_flasher({"provision_reply": b"@@PROVISION FAIL password"}, install + ["--provision"], settings)
        check("rejection: exit 3 and its own code", done.returncode == 3 and error_code(done) == "settings-rejected", done.stdout[-200:])
        check("rejection names the field", b"WiFi password" in done.stdout)
        check("rejection: firmware is still reported as written", b"@@PROGRESS 94" in done.stdout)

        done, fake = run_flasher({}, ["--provision"], b"not json")
        check("bad settings stop before the port is used", done.returncode == 3 and fake.writes == 0)

        print("Wrong device: nothing may be written")
        done, fake = run_flasher({"magic": ESP32C3_MAGIC}, install)
        check("other chip refused", error_code(done) == "wrong-board" and fake.writes == 0, done.stdout[-200:])
        check("  and flash is untouched", set(fake.flash[0x10000:0x20000]) == {0xFF})
        done, fake = run_flasher({"capacity": 0x16}, install)
        check("4 MB flash refused", error_code(done) == "wrong-board" and fake.writes == 0, done.stdout[-200:])
        done, fake = run_flasher({"capacity": 0x00}, install)
        check("unreadable flash refused", error_code(done) == "wrong-board" and fake.writes == 0, done.stdout[-200:])

        print("Failures")
        done, fake = run_flasher({"flip_byte_times": 99}, install)
        check("checksum mismatch is an error, never success", done.returncode == 1 and error_code(done) == "verify-failed", done.stdout[-200:])
        done, fake = run_flasher({"flip_byte_times": 1}, ["--install", package])
        check("fast write fails once: retried slowly, then succeeds", done.returncode == 0 and b"more slowly" in done.stdout, done.stdout[-300:])
        done, fake = run_flasher({"silent": True}, install)
        check("silent device: clear error", error_code(done) == "no-answer", done.stdout[-200:])
        done, fake = run_flasher({"deaf": True}, install + ["--provision"], settings, timeout=40)
        check("device that takes no data: gives up instead of hanging", not done.hung and done.seconds < 25,
              f"hung={done.hung} after {done.seconds:.0f} s")
        check("  with its own error and nothing written", error_code(done) == "stalled" and fake.writes == 0,
              done.stdout[-200:])

        print("Damaged firmware package: refused before touching the stick")
        manifest_path = os.path.join(package, "manifest.json")
        original_manifest = open(manifest_path).read()
        with open(manifest_path, "w") as handle:
            handle.write(original_manifest.replace('"chip": "esp32"', '"chip": "esp32s3"'))
        done, fake = run_flasher({"chip": "esp32s3"}, install)
        check("Plus2 files labelled as StickS3 firmware", error_code(done) == "firmware-corrupt" and not fake.ops, done.stdout[-200:])
        with open(manifest_path, "w") as handle:
            handle.write(original_manifest.replace('"chip": "esp32"', '"chip": "esp8266"'))
        done, fake = run_flasher({}, install)
        check("unknown chip in the manifest", error_code(done) == "firmware-corrupt" and not fake.ops, done.stdout[-200:])
        with open(manifest_path, "w") as handle:
            handle.write(original_manifest)

        path = os.path.join(package, "application.bin")
        original = open(path, "rb").read()
        with open(path, "wb") as handle:
            handle.write(original[:-1] + bytes([original[-1] ^ 1]))
        done, fake = run_flasher({}, install)
        check("one flipped bit", error_code(done) == "firmware-corrupt" and fake.writes == 0 and not fake.reg_writes, done.stdout[-200:])
        with open(path, "wb") as handle:
            handle.write(original[:-16])
        done, fake = run_flasher({}, install)
        check("truncated file", error_code(done) == "firmware-corrupt" and fake.writes == 0)
        os.remove(path)
        done, fake = run_flasher({}, install)
        check("missing file", error_code(done) == "firmware-corrupt" and fake.writes == 0)

    with tempfile.TemporaryDirectory() as plus2, tempfile.TemporaryDirectory() as sticks3:
        make_package(plus2, "esp32")
        manifest = make_package(sticks3, "esp32s3")
        install = ["--install", sticks3]

        print("StickS3 (ESP32-S3 on its own USB)")
        done, fake = run_flasher({"chip": "esp32s3"}, install)
        check("succeeds", done.returncode == 0, done.stdout[-300:])
        for part in manifest["parts"]:
            expected = open(os.path.join(sticks3, part["file"]), "rb").read()
            actual = bytes(fake.flash[part["offset"] : part["offset"] + part["size"]])
            check(f"wrote {part['file']} at {part['offset']:#x}", actual == expected)
        check("bootloader at 0x0, where the ESP32-S3 looks", manifest["parts"][0]["offset"] == 0)
        check("left the stored settings alone", fake.flash[0x9000:0xE000] == b"NVS!" * (0x5000 // 4))
        check("no old-installer wipe on a StickS3", fake.flash[0x670000:0x671000] == b"\xff" * 0x1000
              and not manifest["wipes"])
        check_stub(fake, "ESP32S3Stub")
        check("found its 8 MB through the ESP32-S3's SPI registers", b"ESP32-S3 with 8 MB flash" in done.stdout, done.stdout[-300:])
        check("switched off the RTC watchdog like esptool", (S3_WDT_CONFIG0, 0) in fake.reg_writes)
        check("  and has the super watchdog feed itself", any(a == S3_SWD_CONF and v & (1 << 31) for a, v in fake.reg_writes))
        check("asked for no baud rate: native USB has none", 0x0F not in fake.ops)
        progress = [int(x) for x in re.findall(rb"@@PROGRESS (\d+)", done.stdout)]
        check("progress only moves forward, to 100", progress == sorted(progress) and progress[-1] == 100)

        done, fake = run_flasher({"chip": "esp32s3", "uart_no": 1}, install)
        check("over a UART: no watchdog changes", done.returncode == 0 and (S3_WDT_CONFIG0, 0) not in fake.reg_writes,
              done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "uart_no": 3}, install)
        check("over USB-OTG: small blocks, as the ROM needs", done.returncode == 0 and fake.writes > 100, fake.writes)

        check("restarted with the reset line, no watchdog", fake.system_resets == 0)
        check("heard from Zitro before saying it's done", b"Zitro is running" in done.stdout, done.stdout[-300:])

        print("StickS3 put into download mode by hand")
        done, fake = run_flasher({"chip": "esp32s3", "by_hand": True}, install)
        check("starts Zitro: the watchdog resets the whole chip", done.returncode == 0 and fake.system_resets == 1
              and not fake.by_hand, done.stdout[-300:])
        check("  and heard from it", b"Zitro is running" in done.stdout and b"@@NOT-STARTED" not in done.stdout, done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "by_hand": True}, install + ["--provision"], settings)
        check("the settings arrive", done.returncode == 0 and fake.provisioned is not None
              and json.loads(fake.provisioned) == json.loads(settings), done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "by_hand": True, "vanish_after_flash": True}, install)
        check("its port goes away with the reset: waits for it and hears from Zitro", done.returncode == 0
              and fake.vanished == 1 and b"Zitro is running" in done.stdout, done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "by_hand": True}, ["--info"])
        check("--info starts the firmware again too", done.returncode == 0 and fake.system_resets == 1, done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "force_download": True}, install)
        check("sent there by its old firmware: that request is cleared", done.returncode == 0 and fake.regs[S3_OPTION1] == 0
              and fake.system_resets == 0 and b"Zitro is running" in done.stdout, done.stdout[-300:])

        print("StickS3 that doesn't start after the install")
        done, fake = run_flasher({"chip": "esp32s3", "firmware_answers": False}, install, timeout=60)
        check("says so, though the firmware is written", done.returncode == 0 and b"@@NOT-STARTED" in done.stdout
              and b"Zitro is running" not in done.stdout and b"@@PROGRESS 100" in done.stdout, done.stdout[-300:])
        check("  without waiting long", done.seconds < 40, f"{done.seconds:.0f} s")
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True, "vanish_for": None}, install, timeout=60)
        check("its port never comes back: the same", done.returncode == 0 and b"@@NOT-STARTED" in done.stdout
              and done.seconds < 40, f"{done.returncode} after {done.seconds:.0f} s: {done.stdout[-200:]}")

        print("StickS3 port going away")
        done, fake = run_flasher({"chip": "esp32s3", "vanish_on_sync": 1}, install)
        check("gone at the reset into the loader: waits for it and writes", done.returncode == 0 and fake.vanished == 1
              and fake.writes > 0, done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True}, install + ["--provision"], settings)
        check("gone while the firmware starts: the settings still arrive", done.returncode == 0 and fake.vanished == 1
              and fake.provisioned is not None and json.loads(fake.provisioned) == json.loads(settings), done.stdout[-300:])
        everything = done.stdout + done.stderr
        check("  and no secret in the output", SECRET_KEY.encode() not in everything and SECRET_PASS.encode() not in everything)
        done, fake = run_flasher({"chip": "esp32s3", "vanish_on_sync": 1, "vanish_for": None}, install, timeout=60)
        check("never comes back: its own error, nothing written", error_code(done) == "port-gone" and fake.writes == 0
              and done.seconds < 40, f"{error_code(done)} after {done.seconds:.0f} s")
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True, "vanish_for": None},
                                 install + ["--provision"], settings, timeout=60)
        check("never comes back after the install: firmware written, settings not",
              done.returncode == 3 and error_code(done) == "settings-failed" and b"@@PROGRESS 94" in done.stdout,
              done.stdout[-300:])

        print("StickS3 port coming back: the settings only go to the same stick")
        mac, other_mac = "7C:E8:B1:00:00:01", "7C:E8:B1:00:00:02"
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True, "usb_serial": mac,
                                  "return_as": ("cu.usbmodem-renamed", mac)}, install + ["--provision"], settings)
        check("same stick under a new name: the settings arrive", done.returncode == 0 and fake.provisioned is not None
              and b"cu.usbmodem-renamed" in done.stdout, done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True, "usb_serial": mac,
                                  "return_as": ("cu.usbmodem-other", other_mac)}, install + ["--provision"], settings, timeout=60)
        check("another StickS3 shows up instead: nothing sent to it", fake.provisioned is None
              and error_code(done) == "settings-failed", done.stdout[-300:])
        done, fake = run_flasher({"chip": "esp32s3", "vanish_after_flash": True, "usb_serial": mac,
                                  "return_as": ("cu.usbmodem-test", other_mac)}, install + ["--provision"], settings, timeout=60)
        check("another StickS3 under the old name: nothing sent to it either", fake.provisioned is None
              and error_code(done) == "settings-failed", done.stdout[-300:])

        print("Firmware for the other stick: nothing may be written")
        done, fake = run_flasher({"chip": "esp32s3"}, ["--install", plus2, "--baud", "115200"])
        check("Plus2 firmware on a StickS3 refused", error_code(done) == "wrong-board" and fake.writes == 0
              and b"not an M5StickC Plus2" in done.stdout, done.stdout[-200:])
        check("  before the stub is even loaded", fake.entry is None)
        done, fake = run_flasher({"chip": "esp32"}, install)
        check("StickS3 firmware on a Plus2 refused", error_code(done) == "wrong-board" and fake.writes == 0
              and b"not a StickS3" in done.stdout, done.stdout[-200:])
        done, fake = run_flasher({"chip": "esp32s3", "capacity": 0x16}, install)
        check("ESP32-S3 with 4 MB flash refused", error_code(done) == "wrong-board" and fake.writes == 0, done.stdout[-200:])

    print("Secret scanner")
    scanner = os.path.join(HERE, "..", "..", "scripts", "scan_secrets.py")
    with tempfile.TemporaryDirectory() as folder:
        secret = "sk-proj-" + "a1B2" * 20
        with open(os.path.join(folder, "firmware.bin"), "wb") as handle:
            handle.write(b"\0\0" + secret.encode() + b"\0")
        done = subprocess.run([sys.executable, scanner, folder], capture_output=True)
        check("finds a key inside a binary", done.returncode == 1)
        check("doesn't print the key", secret.encode() not in done.stdout)
        with open(os.path.join(folder, "firmware.bin"), "wb") as handle:
            handle.write(b"-----BEGIN PRIVATE KEY-----\n" + b"MIIEvQIBADANBgkqhkiG9w0BAQEFAASC" * 3)
        check("finds a private key", subprocess.run([sys.executable, scanner, folder], capture_output=True).returncode == 1)
        with open(os.path.join(folder, "firmware.bin"), "wb") as handle:
            handle.write(b"\0-----BEGIN PRIVATE KEY-----\0-----END PRIVATE KEY-----\0")
        check("ignores a TLS library's bare header text", subprocess.run([sys.executable, scanner, folder], capture_output=True).returncode == 0)

    failed = results.count(False)
    print(f"{len(results)} checks, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
