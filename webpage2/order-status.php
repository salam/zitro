<?php
// The buyer is back from Stripe's payment page: is the order paid? Asks Stripe itself, so the answer doesn't
// wait for the webhook. Only for payment pages this shop opened; anything else is unknown, without asking Stripe.
require_once 'stripe_lib.php';

$sessionId = $_GET['session_id'] ?? '';
if (!is_string($sessionId) || !preg_match('/^cs_[A-Za-z0-9_]{10,200}$/', $sessionId) || !stripeEnabled()) {
    jsonResponse(false, 'Unknown order');
}

try {
    $db = getDb();
    $stmt = $db->prepare("SELECT id, order_status, total_cost FROM orders WHERE stripe_session_id = ?");
    $stmt->execute([$sessionId]);
    $order = $stmt->fetch(PDO::FETCH_ASSOC);
    if (!$order) {
        jsonResponse(false, 'Unknown order');
    }

    $status = $order['order_status'];
    if ($status !== 'paid') {
        [$http, $session] = stripeRequest('GET', '/v1/checkout/sessions/' . rawurlencode($sessionId));
        if ($http === 200 && ($session['id'] ?? '') === $sessionId) {
            $status = applyCheckoutSession($db, $session) ?? $status;
        }
    }

    jsonResponse(true, 'ok', [
        'orderId' => orderNumber($order['id']),
        'paid' => $status === 'paid',
        'total' => (float)$order['total_cost']
    ]);
} catch (Throwable $e) {
    error_log('Order status failed: ' . $e->getMessage());
    jsonResponse(false, 'Unknown order');
}
