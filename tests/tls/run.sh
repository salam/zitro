#!/bin/bash
# Host tests for the server certificate check (tls_core.h), no hardware needed
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/zitro_tls_test_$$"
c++ -std=c++17 -O1 -Wall -Wextra -fsanitize=address,undefined test_tls.cpp -o "$OUT"
"$OUT"
rm -f "$OUT"
