#!/bin/bash
# Tests the shop's server half (webpage2/submit-order.php, stripe-webhook.php, order-status.php, stripe_lib.php):
# its admin page (admin.php) and the delivery question (delivery-choice.php): first the helpers alone, then the endpoints against php -S with a temporary database, a stand-in for Stripe's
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
start_site() {  # $1: Stripe secret key, empty for a server without Stripe; $2: name of the database
    ZITRO_DB="$TEMP/$2.db" STRIPE_SECRET_KEY="$1" STRIPE_WEBHOOK_SECRET="${1:+whsec_test}" \
    STRIPE_API_BASE="http://127.0.0.1:8792" ZITRO_SITE_URL="http://127.0.0.1:8791" ZITRO_SECRETS="$TEMP/$2-secrets.php" \
        php -d session.save_path="$TEMP" -d sendmail_path="$TEMP/sendmail.sh" -d error_log="$TEMP/php.log" -S 127.0.0.1:8791 -t "$SITE" >"$TEMP/site.log" 2>&1 &
    SITE_PID=$!
    for i in $(seq 1 50); do curl -s -o /dev/null http://127.0.0.1:8791/shop.html && return; sleep 0.1; done
    echo "site did not start"; exit 1
}

start_site sk_test_fake with
php test_api.php with "$TEMP"
kill $SITE_PID; wait $SITE_PID 2>/dev/null || true

start_site "" without
php test_api.php without "$TEMP"
kill $SITE_PID; wait $SITE_PID 2>/dev/null || true

# The admin page: the password goes in the way it does on the server, next to the secrets already there
PASSWORD='a long test password'
echo "<?php return ['EMAIL_PW' => 'it\\'s kept'];" > "$TEMP/admin-secrets.php"
set_password() { printf '%s\n' "$1" | ZITRO_SECRETS="$TEMP/admin-secrets.php" php ../../scripts/set_admin_password.php >/dev/null 2>&1; }
if set_password 'too short'; then echo "FAIL: a short password was taken"; exit 1; fi
set_password "$PASSWORD" || { echo "FAIL: the admin password was not stored"; exit 1; }
php -r '$s = require $argv[1]; exit($s["EMAIL_PW"] === "it\x27s kept" && password_verify($argv[2], $s["ADMIN_PASSWORD_HASH"]) ? 0 : 1);' \
    "$TEMP/admin-secrets.php" "$PASSWORD" || { echo "FAIL: secrets after setting the password"; exit 1; }
[ "$(ls -l "$TEMP/admin-secrets.php" | cut -c1-10)" = "-rw-------" ] || { echo "FAIL: secrets readable by others"; exit 1; }
start_site "" admin
php test_admin.php "$SITE" "$TEMP" "$PASSWORD"
kill $SITE_PID; wait $SITE_PID 2>/dev/null || true

# The delivery question: its links carry a token made with a secret of the server
rm -f "$TEMP/mail.txt"
start_site sk_test_fake delivery
php test_delivery.php "$SITE" "$TEMP"
echo "shop server: all tests passed"
