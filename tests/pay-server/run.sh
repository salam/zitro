#!/bin/bash
# Tests paying with the egg (webpage2/api/pay.php, pay_lib.php, egg-lock.php) against php -S with a stand-in for Stripe
# (fake_stripe.php): nothing leaves this computer. Needs php (curl, openssl, pdo_sqlite), curl and swift (macOS).
set -e
cd "$(dirname "$0")"
TEMP="$(mktemp -d "${TMPDIR:-/tmp}/zitro_pay_test_XXXXXX")"
trap '{ kill $FAKE $SITE $LIVE; wait; } 2>/dev/null; rm -rf "$TEMP"' EXIT
mkdir "$TEMP/stripe" "$TEMP/count"
swiftc -o "$TEMP/sign" sign.swift && "$TEMP/sign" > "$TEMP/swift.txt"
F=$((20000 + RANDOM % 9000)); P=$((F + 1)); L=$((F + 2))
export KEY="test-key-of-an-egg-0123456789abcdef" KEY2="test-key-of-another-egg-0123456789"
export EGG_KEYS="$(printf %s "$KEY" | shasum -a 256 | cut -d' ' -f1) $(printf %s "$KEY2" | shasum -a 256 | cut -d' ' -f1)" EGG_PAY_DB="$TEMP/pay.db" EGG_PAY_TIMEOUT=1 ZITRO_SITE_URL="http://127.0.0.1:$P" \
  EGG_PAY_STRIPE_BASE="http://127.0.0.1:$F" WHERE_COUNT_DIR="$TEMP/count" ZITRO_SECRETS=/nonexistent FAKE_DIR="$TEMP/stripe" PHP_CLI_SERVER_WORKERS=8
php -S 127.0.0.1:$F fake_stripe.php >"$TEMP/fake.log" 2>&1 & FAKE=$!
EGG_PAY_STRIPE_KEY=sk_test_fake php -S 127.0.0.1:$P -t ../../webpage2 >"$TEMP/site.log" 2>&1 & SITE=$!
EGG_PAY_STRIPE_KEY=sk_live_fake php -S 127.0.0.1:$L -t ../../webpage2 >"$TEMP/live.log" 2>&1 & LIVE=$!
for i in $(seq 80); do curl -s -o /dev/null "http://127.0.0.1:$P/egg-lock.php" && curl -s -o /dev/null "http://127.0.0.1:$L/egg-lock.php" && curl -s -o /dev/null "http://127.0.0.1:$F/" && break; sleep 0.1; done
SITE_URL="http://127.0.0.1:$P" LIVE_URL="http://127.0.0.1:$L" php test_api.php "$TEMP" || { grep -iE "warning|fatal|error" "$TEMP/site.log" | head; exit 1; }
! grep -E "PHP (Warning|Fatal|Deprecated|Notice)" "$TEMP/site.log" "$TEMP/fake.log"
