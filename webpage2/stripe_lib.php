<?php
// Payment for shop orders with Stripe Checkout: the buyer pays on Stripe's own page, no card data touches this
// server. Used by submit-order.php (start a payment), stripe-webhook.php (Stripe says it's paid) and
// order-status.php (the buyer comes back to the shop). No Stripe library: three plain HTTPS calls.
require_once __DIR__ . '/db.php';

/**
 * The Stripe keys, kept with the server's other secrets (zitroSecret() in mail_lib.php): the secret key
 * ('sk_…' or a restricted 'rk_…') and the webhook's signing secret ('whsec_…')
 */
function stripeConfig() {
    return [
        'secret_key' => zitroSecret('STRIPE_SECRET_KEY'),
        'webhook_secret' => zitroSecret('STRIPE_WEBHOOK_SECRET'),
    ];
}

/** Without a secret key the shop takes orders as before: stored, and paid for by e-mail */
function stripeEnabled() {
    return stripeConfig()['secret_key'] !== '';
}

/** Where the buyer comes back to after paying */
function siteUrl() {
    return rtrim(getenv('ZITRO_SITE_URL') ?: 'https://zitro.spot', '/');
}

/**
 * One call to Stripe's API. Returns [HTTP status, decoded answer]; status 0 when Stripe couldn't be reached
 */
function stripeRequest($method, $path, $params = [], $idempotencyKey = null) {
    $base = rtrim(getenv('STRIPE_API_BASE') ?: 'https://api.stripe.com', '/');
    $headers = ['Authorization: Bearer ' . stripeConfig()['secret_key']];
    if ($idempotencyKey !== null) {
        $headers[] = 'Idempotency-Key: ' . $idempotencyKey;
    }
    $ch = curl_init($base . $path);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_CONNECTTIMEOUT => 10,
        CURLOPT_TIMEOUT => 25,
    ]);
    if ($method === 'POST') {
        curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($params));
    }
    $body = curl_exec($ch);
    $status = $body === false ? 0 : (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    if ($body === false) {
        error_log('Stripe unreachable: ' . curl_error($ch));
    }
    $answer = $body === false ? null : json_decode($body, true);
    return [$status, is_array($answer) ? $answer : []];
}

/** Dollars as Stripe counts them: whole cents */
function cents($amount) {
    return (int)round($amount * 100);
}

/**
 * What Stripe's payment page is asked to show for an order: the stick, its shipping, and where to go afterwards.
 * The order row comes from the database, so the amounts are the server's, never the browser's
 */
function checkoutSessionParams($order) {
    $number = orderNumber($order['id']);
    $params = [
        'mode' => 'payment',
        'customer_email' => $order['email'],
        'client_reference_id' => (string)$number,
        'metadata' => ['order_id' => (string)$order['id'], 'order_number' => (string)$number],
        'payment_intent_data' => [
            'description' => 'Zitro order #' . $number,
            'metadata' => ['order_id' => (string)$order['id'], 'order_number' => (string)$number],
        ],
        'line_items' => [[
            'quantity' => 1,
            'price_data' => [
                'currency' => 'usd',
                'unit_amount' => cents($order['product_price']),
                'product_data' => ['name' => 'Zitro on the ' . deviceName($order['device'])],
            ],
        ]],
        'success_url' => siteUrl() . '/shop.html?order=paid&session_id={CHECKOUT_SESSION_ID}',
        'cancel_url' => siteUrl() . '/shop.html?order=canceled',
    ];
    if ($order['shipping_cost'] > 0) {
        $params['line_items'][] = [
            'quantity' => 1,
            'price_data' => [
                'currency' => 'usd',
                'unit_amount' => cents($order['shipping_cost']),
                'product_data' => ['name' => 'Shipping to ' . $order['country']],
            ],
        ];
    }
    return $params;
}

/**
 * Open Stripe's payment page for a stored order. Returns the page's address, or null when Stripe refused or
 * couldn't be reached. The same order asked twice gets the same page (idempotency key)
 */
function startCheckout($db, $order) {
    [$status, $session] = stripeRequest('POST', '/v1/checkout/sessions', checkoutSessionParams($order),
        'zitro-order-' . $order['id']);
    if ($status !== 200 || empty($session['id']) || empty($session['url'])) {
        error_log('Stripe checkout for order #' . orderNumber($order['id']) . " failed: HTTP $status "
            . ($session['error']['message'] ?? ''));
        return null;
    }
    $db->prepare("UPDATE orders SET stripe_session_id = ? WHERE id = ?")->execute([$session['id'], $order['id']]);
    return $session['url'];
}

/**
 * Is this really Stripe calling? Checks the Stripe-Signature header ("t=…,v1=…") against the raw body:
 * HMAC-SHA256 of "<t>.<body>" with the webhook secret, and no older than five minutes (no replays)
 */
function stripeSignatureValid($body, $header, $secret, $now = null) {
    if ($secret === '' || !is_string($header)) {
        return false;
    }
    $time = null;
    $signatures = [];
    foreach (explode(',', $header) as $part) {
        $pair = explode('=', trim($part), 2);
        if (count($pair) !== 2) {
            continue;
        }
        if ($pair[0] === 't') {
            $time = $pair[1];
        } elseif ($pair[0] === 'v1') {
            $signatures[] = $pair[1];
        }
    }
    if ($time === null || !ctype_digit($time) || abs(($now ?? time()) - (int)$time) > 300) {
        return false;
    }
    $expected = hash_hmac('sha256', $time . '.' . $body, $secret);
    foreach ($signatures as $signature) {
        if (hash_equals($expected, $signature)) {
            return true;
        }
    }
    return false;
}

/**
 * Take in what Stripe says about a payment page (from the webhook, or fetched when the buyer comes back):
 * if it is paid, for one of our orders, with the order's own amount, the order becomes 'paid' and the admin
 * gets the e-mail, once, however often Stripe or the buyer reports it. Returns the order's status
 * ('paid', 'pending', 'expired'), or null when the session is none of ours
 */
function applyCheckoutSession($db, $session, $expired = false) {
    $sessionId = (string)($session['id'] ?? '');
    if ($sessionId === '') {
        return null;
    }
    $stmt = $db->prepare("SELECT * FROM orders WHERE stripe_session_id = ?");
    $stmt->execute([$sessionId]);
    $order = $stmt->fetch(PDO::FETCH_ASSOC);
    if (!$order) {
        return null;
    }
    if ($order['order_status'] === 'paid') {
        return 'paid';
    }
    $number = orderNumber($order['id']);

    if (($session['payment_status'] ?? '') !== 'paid') {
        if ($expired && $order['order_status'] === 'pending') {
            $db->prepare("UPDATE orders SET order_status = 'expired' WHERE id = ? AND order_status = 'pending'")
                ->execute([$order['id']]);
            return 'expired';
        }
        return $order['order_status'];
    }

    // Paid: but only what we asked for counts
    $amount = (int)($session['amount_total'] ?? -1);
    $currency = strtolower((string)($session['currency'] ?? ''));
    if ($amount !== cents($order['total_cost']) || $currency !== 'usd') {
        error_log("Stripe paid order #$number with $amount $currency, expected " . cents($order['total_cost']) . ' usd');
        sendNotificationEmail("CHECK payment for order #$number",
            "Stripe reports a payment of $amount (in cents) $currency for order #$number,\n"
            . 'but the order is ' . cents($order['total_cost']) . " usd. The order was NOT marked as paid.\n"
            . "Stripe session: $sessionId\n");
        return $order['order_status'];
    }

    $paymentIntent = is_string($session['payment_intent'] ?? null) ? $session['payment_intent'] : '';
    $update = $db->prepare("UPDATE orders SET order_status = 'paid', paid_at = CURRENT_TIMESTAMP, stripe_payment_intent = ?
        WHERE id = ? AND order_status != 'paid'");
    $update->execute([$paymentIntent, $order['id']]);
    if ($update->rowCount() === 1) {
        error_log("Order #$number paid: $sessionId");
        sendNotificationEmail("PAID Order #$number - " . deviceName($order['device']) . ' - $'
            . number_format($order['total_cost'], 2), orderMailBody($order, 'paid', $paymentIntent));
    }
    return 'paid';
}

/** The admin's e-mail about an order */
function orderMailBody($order, $status, $paymentIntent = '') {
    $body = "ORDER DETAILS:\n";
    $body .= 'Order ID: #' . orderNumber($order['id']) . "\n";
    $body .= "Status: $status\n";
    $body .= 'Stick: ' . deviceName($order['device']) . "\n";
    if ($paymentIntent !== '') {
        $body .= "Stripe payment: $paymentIntent\n";
    }
    $body .= "\nCUSTOMER:\n";
    $body .= "Name: {$order['full_name']}\n";
    $body .= "Email: {$order['email']}\n\n";
    $body .= "SHIPPING ADDRESS:\n";
    $body .= "{$order['address']}\n";
    $body .= "{$order['city']}, {$order['state']} {$order['zip']}\n";
    $body .= "{$order['country']}\n\n";
    $body .= "PRICING:\n";
    $body .= 'Product: $' . number_format($order['product_price'], 2) . "\n";
    $body .= 'Shipping: $' . number_format($order['shipping_cost'], 2) . "\n";
    $body .= 'Total: $' . number_format($order['total_cost'], 2) . "\n\n";
    $body .= "TECHNICAL INFO:\n";
    $body .= "IP Address: {$order['ip_address']}\n";
    $body .= "User Agent: {$order['user_agent']}\n";
    return $body;
}
