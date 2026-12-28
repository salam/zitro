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
# HTTPClient::begin(url) turns the check off by itself
report "FAIL: http.begin() without a client:" "$(grep -nE 'http[A-Za-z]*\.begin\([^,()]*\)' ./*.ino ./*.h || true)"
# The library forgets the root list whenever a connection ends, so every request has to set it again
report "FAIL: a request that doesn't go through httpBeginTrusted() or connectTrusted():" \
  "$(grep -nE '\.begin\(client,|client\.connect\(.*, 443\)' ./*.ino ./*.h | grep -vE '^\./(tls_trust|model_source)\.ino:' || true)"
report "FAIL: setCACert() outside tls_trust.ino and model_source.ino:" \
  "$(grep -nE 'setCACert(Bundle)?\(' ./*.ino ./*.h | grep -vE '^\./(tls_trust|model_source)\.ino:' || true)"
[ "$bad" = 0 ] && echo "Guard: every connection is checked"
exit $bad
