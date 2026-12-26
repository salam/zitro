#!/bin/bash
# Tests the installer page's flasher (webpage2/flasher.js) against a simulated M5StickC Plus2 and StickS3.
# Needs node 22 or newer. No stick, no network.
set -e
cd "$(dirname "$0")"
node --no-warnings test.mjs "$@"
# The page itself needs Playwright and its Chromium: PLAYWRIGHT=<folder of the playwright package> ./run.sh
if [ -n "$PLAYWRIGHT" ]; then node --no-warnings page_test.mjs; else echo "installer page: skipped (set PLAYWRIGHT)"; fi
