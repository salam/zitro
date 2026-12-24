#!/bin/bash
# Checks the press scheme of both sticks: what a click and holding B do on each screen, B's tab, the menu's rows.
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/zitro_button_scheme_test_$$"
c++ -std=c++17 -O1 -Wall -Wextra -fsanitize=address,undefined test_button_scheme.cpp -o "$OUT"
"$OUT"
rm -f "$OUT"
