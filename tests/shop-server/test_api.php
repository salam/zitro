<?php
// The shop's endpoints, against php -S (run.sh starts it): 'with' Stripe keys or 'without'.
[$mode, $temp] = [$argv[1], $argv[2]];
$base = 'http://127.0.0.1:8791';
$failed = 0;
function check($what, $ok, $shown = null) {
    global $failed;
    if (!$ok) { $failed++; echo "FAIL: $what" . ($shown !== null ? ': ' . json_encode($shown) : '') . "\n"; }
}
function http($method, $url, $body = null, $headers = []) {
    $ch = curl_init($url);
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => $headers]);
    if ($body !== null) curl_setopt($ch, CURLOPT_POSTFIELDS, $body);
    $text = curl_exec($ch);
    $status = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    return [$status, json_decode($text, true) ?? $text];
}
function order($fields = []) {
    global $base;
    $o = $fields + ['fullName' => 'Kim Muster', 'email' => 'kim@example.com', 'address' => 'Weg 1', 'city' => 'Bern',
        'state' => 'BE', 'zip' => '3000', 'country' => 'CH', 'device' => 's3', 'totalCost' => 55];
    return http('POST', "$base/submit-order.php", json_encode($o), ['Content-Type: application/json'])[1];
}
function webhook($event, $secret = 'whsec_test', $age = 0) {
    global $base;
    $body = json_encode($event);
    $t = time() - $age;
    return http('POST', "$base/stripe-webhook.php", $body,
        ['Content-Type: application/json', "Stripe-Signature: t=$t,v1=" . hash_hmac('sha256', "$t.$body", $secret)]);
}
function mails() {
    global $temp;
    return is_file("$temp/mail.txt") ? substr_count(file_get_contents("$temp/mail.txt"), '==END==') : 0;
}
/** Every mail the site sent, readable: headers as sent, bodies decoded from base64 */
function mailText() {
    global $temp;
    $text = '';
    foreach (explode('==END==', is_file("$temp/mail.txt") ? file_get_contents("$temp/mail.txt") : '') as $mail) {
        $parts = preg_split("/\r?\n\r?\n/", ltrim($mail), 2);
        $text .= $parts[0] . "\n" . base64_decode($parts[1] ?? '') . "\n";
    }
    return $text;
}
function row($id) {
    global $temp, $mode;
    try {
        $db = new PDO("sqlite:$temp/$mode.db");
        $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $s = $db->prepare('SELECT * FROM orders WHERE id = ?');
        $s->execute([$id]);
        return $s->fetch(PDO::FETCH_ASSOC);
    } catch (PDOException $e) {
        return false;  // no order was ever stored: the table isn't there yet
    }
}

if ($mode === 'without') {
    // No keys: orders are stored and the admin is told, as before
    $before = mails();
    $r = order();
    check('order accepted', $r['success'] === true && $r['data']['orderId'] === 47381, $r);
    check('no payment page', !isset($r['data']['checkoutUrl']));
    check('admin told at once', mails() === $before + 1);
    check('sender is shop@zitro.spot', strpos(mailText(), 'From: Zitro <shop@zitro.spot>') !== false);
    check('order status unknown without Stripe', http('GET', "$base/order-status.php?session_id=cs_test_000000000001")[1]['success'] === false);
    check('webhook refused without a secret', webhook(['type' => 'checkout.session.completed',
        'data' => ['object' => ['id' => 'cs_test_000000000001', 'payment_status' => 'paid']]], '')[0] === 400);
    check('still pending', row(1)['order_status'] === 'pending');
    if ($failed) { echo "shop api (without Stripe): $failed failed\n"; exit(1); }
    echo "shop api (without Stripe): ok\n";
    exit;
}

// Refusals: nothing stored
check('PLUS2 refused', order(['device' => 'plus2'])['success'] === false);
check('US refused', order(['country' => 'US'])['success'] === false);
check('unlisted country refused', order(['country' => 'RU'])['success'] === false);
check('missing name refused', order(['fullName' => ' '])['success'] === false);
check('bad e-mail refused', order(['email' => 'nope'])['success'] === false);
check('a total the page got wrong is refused', order(['totalCost' => 1])['success'] === false);
check('nothing stored', row(1) === false);

// 1: order, pay, webhook
$r = order(['productPrice' => 0.01, 'shippingCost' => 0.01]);  // the browser's prices don't count
check('order accepted', $r['success'] === true && $r['data']['orderId'] === 47381, $r);
check('payment page', ($r['data']['checkoutUrl'] ?? '') === 'https://checkout.stripe.test/pay/cs_test_000000000001', $r);
$asked = json_decode(file_get_contents("$temp/stripe/cs_test_000000000001.request.json"), true);
check('Stripe asked for 50.00 + 5.00', $asked['params']['line_items'][0]['price_data']['unit_amount'] === '5000'
    && $asked['params']['line_items'][1]['price_data']['unit_amount'] === '500', $asked);
check('idempotency key', $asked['idempotency'] === 'zitro-order-1');
check('stored pending with its payment page', row(1)['order_status'] === 'pending'
    && row(1)['stripe_session_id'] === 'cs_test_000000000001' && (float)row(1)['total_cost'] === 55.0);
check('no mail before payment', mails() === 0);

$s = fn($id) => "$base/order-status.php?session_id=$id";
$st = http('GET', $s('cs_test_000000000001'))[1];
check('back early: not paid yet', $st['success'] === true && $st['data']['paid'] === false && $st['data']['orderId'] === 47381, $st);
check('unknown session', http('GET', $s('cs_test_999999999999'))[1]['success'] === false);
check('junk session', http('GET', $s('../../etc'))[1]['success'] === false);

$paid = ['id' => 'cs_test_000000000001', 'payment_status' => 'paid', 'amount_total' => 5500, 'currency' => 'usd',
         'payment_intent' => 'pi_test_1'];
$event = ['type' => 'checkout.session.completed', 'data' => ['object' => $paid]];
check('webhook with a wrong signature', webhook($event, 'whsec_wrong')[0] === 400);
check('webhook played again later', webhook($event, 'whsec_test', 400)[0] === 400);
check('still pending', row(1)['order_status'] === 'pending' && mails() === 0);
check('webhook accepted', webhook($event)[0] === 200);
check('paid', row(1)['order_status'] === 'paid' && row(1)['stripe_payment_intent'] === 'pi_test_1' && row(1)['paid_at'] !== null);
check('one mail', mails() === 1);
$mail = mailText();
check('mail says paid, with number and sender', strpos($mail, 'PAID Order #47381') !== false
    && strpos($mail, 'From: Zitro <shop@zitro.spot>') !== false && strpos($mail, 'Kim Muster') !== false);
check('webhook twice: still one mail', webhook($event)[0] === 200 && mails() === 1);
$st = http('GET', $s('cs_test_000000000001'))[1];
check('status: paid', $st['data']['paid'] === true, $st);

// 2: the buyer is back before the webhook; the status page asks Stripe
order();
file_put_contents("$temp/stripe/cs_test_000000000002.json", json_encode(
    ['id' => 'cs_test_000000000002', 'payment_status' => 'paid', 'amount_total' => 5500, 'currency' => 'usd', 'payment_intent' => 'pi_test_2']));
$st = http('GET', $s('cs_test_000000000002'))[1];
check('paid via status page', $st['data']['paid'] === true && $st['data']['orderId'] === 47382 && row(2)['order_status'] === 'paid', $st);
check('mail for the second order', mails() === 2);
check('webhook afterwards: no second mail', webhook(['type' => 'checkout.session.completed', 'data' => ['object' =>
    ['id' => 'cs_test_000000000002', 'payment_status' => 'paid', 'amount_total' => 5500, 'currency' => 'usd']]])[0] === 200 && mails() === 2);

// 3: a payment of the wrong amount never marks the order paid
order();
$wrong = ['id' => 'cs_test_000000000003', 'payment_status' => 'paid', 'amount_total' => 100, 'currency' => 'usd'];
check('wrong amount accepted as an event', webhook(['type' => 'checkout.session.completed', 'data' => ['object' => $wrong]])[0] === 200);
check('but not paid', row(3)['order_status'] === 'pending');
check('admin warned', mails() === 3 && strpos(mailText(), 'CHECK payment for order #47383') !== false);
$chf = ['amount_total' => 5500, 'currency' => 'chf'] + $wrong;
webhook(['type' => 'checkout.session.completed', 'data' => ['object' => $chf]]);
check('wrong currency: not paid', row(3)['order_status'] === 'pending');

// 4: a payment page that ran out
order();
check('expired', webhook(['type' => 'checkout.session.expired', 'data' => ['object' =>
    ['id' => 'cs_test_000000000004', 'payment_status' => 'unpaid']]])[0] === 200 && row(4)['order_status'] === 'expired');
check('a paid order never expires', webhook(['type' => 'checkout.session.expired', 'data' => ['object' =>
    ['id' => 'cs_test_000000000001', 'payment_status' => 'unpaid']]])[0] === 200 && row(1)['order_status'] === 'paid');
check('events about strangers are fine', webhook(['type' => 'checkout.session.completed', 'data' => ['object' =>
    ['id' => 'cs_test_unknown00000', 'payment_status' => 'paid', 'amount_total' => 5500, 'currency' => 'usd']]])[0] === 200);
check('other events are fine', webhook(['type' => 'charge.refunded', 'data' => ['object' => ['id' => 'ch_1']]])[0] === 200);

// 5: Stripe is down: the buyer is told, nothing pretends to be an order waiting for money
touch("$temp/stripe/down");
$r = order();
check('Stripe down: refused', $r['success'] === false && strpos($r['message'], 'Nothing was charged') !== false, $r);
check('order marked failed', row(5)['order_status'] === 'failed');
unlink("$temp/stripe/down");

// 6: the sixth order from one connection within the hour is refused
$r = order();
check('limit per connection', $r['success'] === false && strpos($r['message'], 'Too many') !== false, $r);
check('nothing stored over the limit', row(6) === false);

check('GET on the webhook', http('GET', "$base/stripe-webhook.php")[0] === 405);
check('GET on submit', http('GET', "$base/submit-order.php")[1]['success'] === false);

if ($failed) { echo "shop api (with Stripe): $failed failed\n"; exit(1); }
echo "shop api (with Stripe): ok\n";
