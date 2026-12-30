#!/bin/sh
# Build for the simulator, with "tests" also the tests; prints only errors and the result.
cd "$(dirname "$0")" && A=build; [ "$1" = tests ] && A=build-for-testing
xcodegen -q && xcodebuild $A -project ZitroEi.xcodeproj -scheme ZitroEi -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd ARCHS=arm64 2>&1 | grep -E "error:|BUILD" | sed "s#$PWD/##" | sort -u | head -40
