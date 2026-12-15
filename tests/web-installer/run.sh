#!/bin/bash
# Tests the installer page's flasher (webpage2/flasher.js) against a simulated M5StickC Plus2 and StickS3.
# Needs node 22 or newer. No stick, no network.
set -e
cd "$(dirname "$0")"
node --no-warnings test.mjs "$@"
