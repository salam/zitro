#!/bin/bash
# Tests where an egg is: the cell table (scripts/make_cell_data.py), the logic in webpage2/api/where_lib.php and
# map_lib.php, and both endpoints against php -S. The WiFi service, the address register and the map tiles are played
# by fake.php; nothing leaves this computer. All cells and places are made up. Needs php (curl, gd, sqlite3), python3, curl.
set -e
cd "$(dirname "$0")"
TEMP="$(mktemp -d "${TMPDIR:-/tmp}/zitro_where_test_XXXXXX")"
trap 'kill $FAKE $SITE 2>/dev/null; rm -rf "$TEMP"' EXIT
python3 cells.py "$TEMP"
php test_lib.php "$TEMP"
F=$((20000 + RANDOM % 9000)); P=$((F + 1)); mkdir "$TEMP/count"
FAKE_LOG="$TEMP/asked.log" php -S 127.0.0.1:$F fake.php >"$TEMP/fake.log" 2>&1 & FAKE=$!
KEY="test-key-of-an-egg-0123456789abcdef"
export EGG_KEYS="$(printf %s "$KEY" | shasum -a 256 | cut -d' ' -f1)" WIFI_LOCATE_URL="http://127.0.0.1:$F/wifi" WHERE_TEST=1 WHERE_GEO="http://127.0.0.1:$F" \
  WHERE_TILES="http://127.0.0.1:$F/tiles" WHERE_CELLS="$TEMP/cells.db" WHERE_COUNT_DIR="$TEMP/count" ZITRO_SECRETS=/nonexistent
php -S 127.0.0.1:$P -t ../../webpage2 >"$TEMP/site.log" 2>&1 & SITE=$!
for i in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$P/api/where.php" && curl -s -o /dev/null "http://127.0.0.1:$F/" && break; sleep 0.1; done
SITE_URL="http://127.0.0.1:$P/api" KEY="$KEY" TEMP="$TEMP" php test_api.php
