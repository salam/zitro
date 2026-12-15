#!/bin/bash
# Publish the installer's firmware packages for https://zitro.spot/install.html: the same files as in the DMG.
# Every release gets its own folder, so a page that's still open never mixes two versions. A folder that's
# already online is never changed. Afterwards set FIRMWARE in webpage2/install.js to the printed folder.
# Usage: ZITRO_DEPLOY_HOST=<ssh host of zitro.spot> ./publish_web.sh [firmware dir]     --check: upload nothing
set -euo pipefail

INSTALLER_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK_ONLY=0
if [ "${1:-}" = "--check" ]; then CHECK_ONLY=1; shift; fi
FIRMWARE_DIR="${1:-$INSTALLER_DIR/firmware}"
REMOTE_BASE="public_html/zitro.spot/downloads/firmware"
URL_BASE="https://zitro.spot/downloads/firmware"

# The package as it is now: every file as its manifest says, both sticks from the same build
NAME=$(python3 - "$FIRMWARE_DIR" <<'PY'
import hashlib, json, os, re, sys
labels = set()
for board, chip in (("plus2", "esp32"), ("sticks3", "esp32s3")):
    folder = os.path.join(sys.argv[1], board)
    manifest = json.load(open(os.path.join(folder, "manifest.json")))
    if manifest["chip"] != chip:
        sys.exit(f"Error: {board} is built for {manifest['chip']}")
    for part in manifest["parts"]:
        data = open(os.path.join(folder, part["file"]), "rb").read()
        if len(data) != part["size"] or hashlib.sha256(data).hexdigest() != part["sha256"]:
            sys.exit(f"Error: {board}/{part['file']} doesn't match its manifest")
    if sorted(os.listdir(folder)) != sorted([p["file"] for p in manifest["parts"]] + ["manifest.json"]):
        sys.exit(f"Error: {folder} holds other files too")
    labels.add(manifest["firmware"])
match = re.fullmatch(r"(\d{4}-\d{2}-\d{2}) \(([0-9a-f]+)\)", labels.pop()) if len(labels) == 1 else None
if not match:
    sys.exit("Error: the two packages aren't from the same clean build")
print(f"{match[1]}-{match[2]}")
PY
)
python3 "$INSTALLER_DIR/scripts/scan_secrets.py" "$FIRMWARE_DIR"
echo "Checked: $NAME"
[ "$CHECK_ONLY" = 1 ] && exit 0

HOST="${ZITRO_DEPLOY_HOST:?set ZITRO_DEPLOY_HOST to the ssh host of zitro.spot}"
if ssh "$HOST" "[ -e '$REMOTE_BASE/$NAME' ]"; then
    echo "Already online, left as it is"
else
    ssh "$HOST" "mkdir -p '$REMOTE_BASE' && rm -rf '$REMOTE_BASE/.$NAME.upload'"
    scp -qr "$FIRMWARE_DIR" "$HOST:$REMOTE_BASE/.$NAME.upload"
    ssh "$HOST" "cd '$REMOTE_BASE' && chmod -R u=rwX,go=rX '.$NAME.upload' && mv '.$NAME.upload' '$NAME'"
fi

# Trust only what comes back from the public address
for board in plus2 sticks3; do
    for file in "$FIRMWARE_DIR/$board"/*; do
        live=$(curl -fsSL -A 'zitro-publish' "$URL_BASE/$NAME/$board/$(basename "$file")" | shasum -a 256 | cut -d' ' -f1)
        [ "$live" = "$(shasum -a 256 "$file" | cut -d' ' -f1)" ] \
            || { echo "Error: the live $board/$(basename "$file") doesn't match" >&2; exit 1; }
    done
done
echo "Live: $URL_BASE/$NAME/"
echo "In webpage2/install.js: const FIRMWARE = 'downloads/firmware/$NAME/';"
