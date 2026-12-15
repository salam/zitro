#!/bin/bash
# Build the release from the sketch as it is now: firmware for both sticks, tests, app, signed and notarized DMG.
#
#   ./rebuild_installer.sh                 Full release (needs notary credentials, see below)
#   ./rebuild_installer.sh --no-notarize   Local test build; macOS warns on other Macs
#
# Notary credentials, either:  NOTARY_PROFILE=<keychain profile>
#                         or:  NOTARY_KEY=<AuthKey.p8> NOTARY_KEY_ID=<id> NOTARY_ISSUER=<uuid>
set -euo pipefail

# Wolfram answers need the AppID, which isn't in git
if ! grep -q 'WOLFRAM_APPID "[A-Z0-9-]\{6,\}"' "$(dirname "$0")/../sketch/sketch_jan12a/local_secrets.h" 2>/dev/null; then
  echo "Error: sketch/sketch_jan12a/local_secrets.h with the Wolfram AppID is missing (see local_secrets.h.example)" >&2
  exit 1
fi

INSTALLER_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(dirname "$INSTALLER_DIR")"
SKETCH="$PROJECT_ROOT/sketch/sketch_jan12a/sketch_jan12a.ino"
# The same boards verify.sh builds: the M5StickC Plus2, and the StickS3 as a generic ESP32-S3
# (the core has no StickS3 entry) with newer M5Stack libraries
FQBN_PLUS2="esp32:esp32:m5stack_stickc_plus2"
FQBN_STICKS3="esp32:esp32:esp32s3:PSRAM=opi,FlashSize=8M,FlashMode=qio,PartitionScheme=default_8MB,CDCOnBoot=cdc,USBMode=hwcdc"
export INSTALLER_VERSION="1.3"

# Release firmware shows the logo alone: no development build info on the splash
# (scripts/zitro_build_info.sh, run by a hook inside every compile on this Mac)
export ZITRO_RELEASE=1

BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT

STICKS3_LIBRARIES=$("$PROJECT_ROOT/scripts/sticks3_libraries.sh")

echo "== 1/6 Compiling the firmware for both sticks from scratch"
# Always a new build folder. Copying from an old one is how January's firmware,
# with an API key in it, kept shipping in the February installers.
compile() {  # <board> <fqbn> [library flags...]
  local board="$1" fqbn="$2"
  shift 2
  echo "-- $board"
  arduino-cli compile --fqbn "$fqbn" "$@" \
      --build-property "compiler.c.elf.extra_flags=-Wl,--allow-multiple-definition" \
      --build-path "$BUILD/build-$board" --output-dir "$BUILD/out-$board" "$SKETCH" | tail -2
  if [ -f "$BUILD/build-$board/sketch/zitro_build_info.cpp" ]; then
    echo "Error: the $board firmware has development build info on its splash; it must not ship." >&2
    exit 1
  fi
}
compile plus2 "$FQBN_PLUS2"
# shellcheck disable=SC2086  # STICKS3_LIBRARIES is a list of flags
compile sticks3 "$FQBN_STICKS3" $STICKS3_LIBRARIES

COMMIT=$(git -C "$PROJECT_ROOT" rev-parse --short HEAD)
DIRTY=""
git -C "$PROJECT_ROOT" diff --quiet HEAD -- sketch/sketch_jan12a ':!sketch/sketch_jan12a/build' || DIRTY="+local"
[ -z "$(git -C "$PROJECT_ROOT" ls-files --others --exclude-standard sketch/sketch_jan12a)" ] || DIRTY="+local"
LABEL="$(date +%Y-%m-%d) ($COMMIT$DIRTY)"

echo "== 2/6 Packaging and checking the firmware"
# Nothing of an earlier package may survive, e.g. 1.2's single package at the top level
rm -rf "$INSTALLER_DIR/firmware"
for board in plus2 sticks3; do
  python3 "$INSTALLER_DIR/scripts/package_firmware.py" "$board" "$BUILD/out-$board" "$INSTALLER_DIR/firmware/$board" "$LABEL"
done
python3 "$INSTALLER_DIR/scripts/scan_secrets.py" "$INSTALLER_DIR/firmware"

echo "== 3/6 Building the flasher"
"$INSTALLER_DIR/native_flasher/build.sh"

echo "== 4/6 Testing the flasher against a simulated ESP32 and ESP32-S3"
python3 "$INSTALLER_DIR/native_flasher/tests/run_tests.py"

echo "== 5/6 Building the app"
"$INSTALLER_DIR/gui_installer/build.sh"

echo "== 6/6 Signing, notarizing and checking the DMG"
"$INSTALLER_DIR/build_dmg.sh" "$@"
