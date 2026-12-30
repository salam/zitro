#!/bin/sh
# Run built tests on a simulator: ./t.sh <simulator id> [Class[/test]]   (build first with ./b.sh tests)
cd "$(dirname "$0")" && xcodebuild test-without-building -project ZitroEi.xcodeproj -scheme ZitroEi -destination "id=$1" -derivedDataPath build/dd -collect-test-diagnostics never -resultBundlePath "$(mktemp -d)/r.xcresult" ${2:+-only-testing:ZitroEiTests/$2} 2>&1 | grep -E "error:|MISSING|LIVE|Executed|TEST (EXEC|FAIL|SUCC)|crash|Fatal|failed \(" | sed "s#$PWD/##" | head -90
