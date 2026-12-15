<?php
// Stripe calls this address when a payment page is paid or runs out. Set up in the Stripe dashboard:
// Developers > Webhooks > endpoint https://zitro.spot/stripe-webhook.php with the events
// checkout.session.completed, checkout.session.async_payment_succeeded and checkout.session.expired.
require_once 'stripe_lib.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    http_response_code(405);
    exit;
}

$body = file_get_contents('php://input');
if (!stripeSignatureValid($body, $_SERVER['HTTP_STRIPE_SIGNATURE'] ?? null, stripeConfig()['webhook_secret'])) {
    // Not Stripe, an old message played again, or no webhook secret on this server: nothing is believed
    http_response_code(400);
    echo 'bad signature';
    exit;
}

$event = json_decode($body, true);
$type = $event['type'] ?? '';
$session = $event['data']['object'] ?? null;

try {
    if (is_array($session) && in_array($type, ['checkout.session.completed',
            'checkout.session.async_payment_succeeded', 'checkout.session.expired'], true)) {
        applyCheckoutSession(getDb(), $session, $type === 'checkout.session.expired');
    }
} catch (Throwable $e) {
    // Stripe sends the event again later when it doesn't get a 2xx
    error_log('Stripe webhook failed: ' . $e->getMessage());
    http_response_code(500);
    exit;
}

http_response_code(200);
echo 'ok';
