#!/bin/bash
# Tests the shop's server half (webpage2/submit-order.php, stripe-webhook.php, order-status.php, stripe_lib.php):
# first the helpers alone, then the endpoints against php -S with a temporary database, a stand-in for Stripe's
# API (fake_stripe.php) and a stand-in for sendmail, so no payment and no e-mail leaves this machine.
# Needs php (curl, pdo_sqlite).
set -e
cd "$(dirname "$0")"
SITE="$(cd ../../webpage2 && pwd)"
TEMP="$(mktemp -d "${TMPDIR:-/tmp}/zitro_shop_test_XXXXXX")"
trap '{ kill $SITE_PID $STRIPE_PID; wait; } 2>/dev/null; rm -rf "$TEMP"' EXIT

php test_lib.php "$SITE"

printf '#!/bin/sh\ncat >> "%s/mail.txt"\nprintf "\\n==END==\\n" >> "%s/mail.txt"\n' "$TEMP" "$TEMP" > "$TEMP/sendmail.sh"
chmod +x "$TEMP/sendmail.sh"
mkdir "$TEMP/stripe"

FAKE_DIR="$TEMP/stripe" php -S 127.0.0.1:8792 fake_stripe.php >"$TEMP/stripe.log" 2>&1 &
STRIPE_PID=$!
start_site() {  # $1: Stripe secret key, empty for a server without Stripe
    ZITRO_DB="$TEMP/$2.db" STRIPE_SECRET_KEY="$1" STRIPE_WEBHOOK_SECRET="${1:+whsec_test}" \
    STRIPE_API_BASE="http://127.0.0.1:8792" ZITRO_SITE_URL="http://127.0.0.1:8791" ZITRO_SECRETS="$TEMP/none.php" \
        php -d sendmail_path="$TEMP/sendmail.sh" -d error_log="$TEMP/php.log" -S 127.0.0.1:8791 -t "$SITE" >"$TEMP/site.log" 2>&1 &
    SITE_PID=$!
    for i in $(seq 1 50); do curl -s -o /dev/null http://127.0.0.1:8791/shop.html && return; sleep 0.1; done
    echo "site did not start"; exit 1
}

start_site sk_test_fake with
php test_api.php with "$TEMP"
kill $SITE_PID; wait $SITE_PID 2>/dev/null || true

start_site "" without
php test_api.php without "$TEMP"
echo "shop server: all tests passed"
