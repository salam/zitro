#!/usr/bin/env python3
"""Turn a fresh arduino-cli build into the installer's firmware package for one stick.

usage: package_firmware.py <plus2|sticks3> <arduino output dir> <firmware dir> <label>

The merged image from the same build is the reference: every part must sit in it at the
offset we flash it to, so a wrong offset or a stale file stops the release here. The
bootloader and the app must be built for the stick's chip, so a package from the other
stick's build stops here too.
"""
import hashlib
import json
import os
import struct
import sys

SKETCH = "sketch_jan12a.ino"
# chip: the flasher's name for it; image_id: the chip ID in an app image header (esp_image_header_t);
# bootloader: where the chip's ROM looks for the second stage bootloader
BOARDS = {
    "plus2": {"chip": "esp32", "image_id": 0, "bootloader": 0x1000, "wipe_old_settings": True},
    # Old installers never ran on a StickS3, so there's nothing of theirs to wipe
    "sticks3": {"chip": "esp32s3", "image_id": 9, "bootloader": 0x0, "wipe_old_settings": False},
}
BOOT_APP0_SIZE = 0x2000
FLASH_SIZE = 8 * 1024 * 1024
SPIFFS_OFFSET = 0x670000


def die(message):
    sys.exit(f"Error: {message}")


def partition_table(data):
    table = {}
    for i in range(0, len(data), 32):
        entry = data[i : i + 32]
        if entry[:2] != b"\xaa\x50":
            break
        offset, size = struct.unpack("<II", entry[4:12])
        table[entry[12:28].rstrip(b"\0").decode()] = (offset, size)
    return table


def parts_for(board):
    return [
        ("Bootloader", "bootloader.bin", board["bootloader"], f"{SKETCH}.bootloader.bin"),
        ("Partition table", "partitions.bin", 0x8000, f"{SKETCH}.partitions.bin"),
        ("Boot selector", "boot_app0.bin", 0xE000, None),
        ("Zitro app", "application.bin", 0x10000, f"{SKETCH}.bin"),
    ]


def check_image(name, data, board):
    if len(data) < 16 or data[0] != 0xE9:
        die(f"{name} is not an ESP image")
    chip_id = struct.unpack("<H", data[12:14])[0]
    if chip_id != board["image_id"]:
        die(f"{name} is built for chip ID {chip_id}, expected {board['image_id']} ({board['chip']})")


def main():
    if len(sys.argv) != 5 or sys.argv[1] not in BOARDS:
        die(__doc__)
    board_name, build, target, label = sys.argv[1:]
    board = BOARDS[board_name]
    merged_path = os.path.join(build, f"{SKETCH}.merged.bin")
    if not os.path.exists(merged_path):
        die(f"no merged image in {build}")
    merged = open(merged_path, "rb").read()
    if len(merged) != FLASH_SIZE:
        die(f"merged image is {len(merged)} bytes, expected {FLASH_SIZE}")

    # Nothing from an earlier build may survive
    os.makedirs(target, exist_ok=True)
    for name in os.listdir(target):
        if name.endswith(".bin") or name == "manifest.json":
            os.remove(os.path.join(target, name))

    parts = []
    for name, filename, offset, source in parts_for(board):
        if source:
            data = open(os.path.join(build, source), "rb").read()
            if merged[offset : offset + len(data)] != data:
                die(f"{source} doesn't match the merged image at {offset:#x}")
        else:
            data = merged[offset : offset + BOOT_APP0_SIZE]
        if filename in ("bootloader.bin", "application.bin"):
            check_image(filename, data, board)
        open(os.path.join(target, filename), "wb").write(data)
        parts.append(
            {
                "name": name,
                "file": filename,
                "offset": offset,
                "size": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            }
        )

    table = partition_table(merged[0x8000 : 0x8000 + 0xC00])
    expected = {"nvs": (0x9000, 0x5000), "otadata": (0xE000, 0x2000), "spiffs": (SPIFFS_OFFSET, 0x180000)}
    for name, value in expected.items():
        if table.get(name) != value:
            die(f"partition {name} is {table.get(name)}, expected {value}")
    app_offset, app_size = table["app0"]
    app_bytes = parts[-1]["size"]
    if app_offset != 0x10000 or app_bytes > app_size:
        die(f"the app ({app_bytes} bytes) doesn't fit app0 {table['app0']}")
    # The settings must stay out of reach of everything we write
    nvs_end = table["nvs"][0] + table["nvs"][1]
    for part in parts:
        if part["offset"] < nvs_end and part["offset"] + part["size"] > table["nvs"][0]:
            die(f"{part['name']} would overwrite the stored settings")

    manifest = {
        "firmware": label,
        "board": board_name,
        "chip": board["chip"],
        "minFlashBytes": FLASH_SIZE,
        "parts": parts,
        # Installers before 1.1 left API keys and WiFi passwords in plain text here
        "wipes": [{"name": "Old installer settings", "offset": SPIFFS_OFFSET, "size": 0x1000}]
        if board["wipe_old_settings"]
        else [],
    }
    with open(os.path.join(target, "manifest.json"), "w") as handle:
        json.dump(manifest, handle, indent=2)
        handle.write("\n")
    print(f"Packaged {board_name} firmware {label}: app {app_bytes} bytes, {app_bytes * 100 // app_size}% of its partition")


if __name__ == "__main__":
    main()
