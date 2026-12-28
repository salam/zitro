#!/bin/bash
# Host tests for the server certificate check (tls_core.h), and a guard: no connection in the sketch may go around it
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/zitro_tls_test_$$"
c++ -std=c++17 -O1 -Wall -Wextra -fsanitize=address,undefined test_tls.cpp -o "$OUT"
"$OUT"
rm -f "$OUT"

cd ../../sketch/sketch_jan12a
bad=0
report() { [ -z "$2" ] || { echo "$1"; echo "$2"; bad=1; }; }
report "FAIL: a connection without the check:" "$(grep -n 'setInsecure' ./*.ino ./*.h || true)"
report "FAIL: http.begin() without a checked client:" "$(grep -nE 'http[A-Za-z]*\.begin\([^,]*\);' ./*.ino ./*.h || true)"
report "FAIL: setCACert() outside tls_trust.ino and model_source.ino:" \
  "$(grep -nE 'setCACert(Bundle)?\(' ./*.ino ./*.h | grep -vE '^\./(tls_trust|model_source)\.ino:' || true)"
[ "$bad" = 0 ] && echo "Guard: every connection is checked"
exit $bad
