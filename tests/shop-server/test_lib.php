<?php
// The shop's helpers alone: prices, what Stripe is asked to charge, and whether a webhook call is really Stripe's.
$site = $argv[1];
putenv('ZITRO_SECRETS=/nonexistent');
putenv('ZITRO_SITE_URL=https://zitro.spot');
require "$site/stripe_lib.php";

$failed = 0;
function check($what, $ok) {
    global $failed;
    if (!$ok) { $failed++; echo "FAIL: $what\n"; }
}

// Prices: the page's table (shop.js) and the server's agree, so the buyer pays what the page showed
$js = file_get_contents("$site/shop.js");
preg_match('/const shippingRates = \{(.*?)\};/s', $js, $m);
preg_match_all("/'([A-Z]{2})':\s*([0-9.]+)/", $m[1], $rates, PREG_SET_ORDER);
check('shop.js has shipping rates', count($rates) >= 10);
foreach ($rates as [, $country, $rate]) {
    if ($country === 'US') continue;  // never sold: the page hides the button, the server refuses
    check("shipping to $country: page $rate, server " . var_export(shippingCostFor($country), true),
        shippingCostFor($country) === (float)$rate);
}
preg_match('/const productPrice = ([0-9.]+);/', $js, $m);
check('product price agrees', (float)$m[1] === PRODUCT_PRICE);
check('no shipping to unlisted countries', shippingCostFor('RU') === null && shippingCostFor('US') === null);
preg_match_all('/<option value="([A-Z]{2})"/', file_get_contents("$site/shop.html"), $options);
foreach ($options[1] as $country) {
    check("the form's country $country has a price", $country === 'US' || shippingCostFor($country) !== null);
}

check('cents', cents(55.00) === 5500 && cents(19.99) === 1999 && cents(0.07) === 7);
check('order numbers', orderNumber(1) === 47381);

// What Stripe is asked to charge
$order = ['id' => 3, 'email' => 'kim@example.com', 'device' => 's3', 'country' => 'CH',
          'product_price' => 50.0, 'shipping_cost' => 5.0, 'total_cost' => 55.0];
$p = checkoutSessionParams($order);
check('payment mode', $p['mode'] === 'payment');
check('two lines', count($p['line_items']) === 2);
check('stick line', $p['line_items'][0]['price_data']['unit_amount'] === 5000
    && $p['line_items'][0]['price_data']['currency'] === 'usd'
    && $p['line_items'][0]['price_data']['product_data']['name'] === 'Zitro on the M5Stack StickS3');
check('shipping line', $p['line_items'][1]['price_data']['unit_amount'] === 500);
check('order number travels', $p['client_reference_id'] === '47383' && $p['metadata']['order_id'] === '3');
check('comes back to the shop', $p['success_url'] === 'https://zitro.spot/shop.html?order=paid&session_id={CHECKOUT_SESSION_ID}'
    && $p['cancel_url'] === 'https://zitro.spot/shop.html?order=canceled');
check('buyer e-mail', $p['customer_email'] === 'kim@example.com');

// Webhook signatures
$secret = 'whsec_test';
$body = '{"type":"checkout.session.completed"}';
$now = 1800000000;
$sign = fn($t, $b, $s) => "t=$t,v1=" . hash_hmac('sha256', "$t.$b", $s);
check('good signature', stripeSignatureValid($body, $sign($now, $body, $secret), $secret, $now));
check('second v1 may match', stripeSignatureValid($body, "t=$now,v1=" . str_repeat('0', 64) . ',v1='
    . hash_hmac('sha256', "$now.$body", $secret), $secret, $now));
check('wrong secret', !stripeSignatureValid($body, $sign($now, $body, 'whsec_other'), $secret, $now));
check('changed body', !stripeSignatureValid($body . ' ', $sign($now, $body, $secret), $secret, $now));
check('too old', !stripeSignatureValid($body, $sign($now - 301, $body, $secret), $secret, $now));
check('from the future', !stripeSignatureValid($body, $sign($now + 301, $body, $secret), $secret, $now));
check('no secret on the server', !stripeSignatureValid($body, $sign($now, $body, ''), '', $now));
check('no header', !stripeSignatureValid($body, null, $secret, $now));
check('junk header', !stripeSignatureValid($body, 'hello', $secret, $now));
check('no time', !stripeSignatureValid($body, 'v1=' . hash_hmac('sha256', ".$body", $secret), $secret, $now));

if ($failed) { echo "shop lib: $failed failed\n"; exit(1); }
echo "shop lib: ok\n";
