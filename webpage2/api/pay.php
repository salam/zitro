<?php
// POST https://zitro.spot/api/pay.php: paying with the egg, TEST VERSION without real money (docs/EGG_PAY.md).
//   X-Zitro-Egg: <key of this egg>
//   {"do":"state"}                            -> card, limits, offers, receipts; also looks whether a card was stored by now
//   {"do":"setup","pub":"<base64 P-256>","sig":"<by the key that counts now, if any>"} -> {"url": short link to the page of Stripe for the card, "lock": code that blocks paying}
//   {"do":"order","offer":"kino"}             -> {"order": {id, seller, title, amount, currency, expires}}
//   {"do":"pay","order":"<id>","sig":"<base64>"} -> {"state":"paid"|"declined"|"bank"|"pending"|...}
// Secrets (mail_lib.php): EGG_KEYS, and EGG_PAY_STRIPE_KEY, which must be a key of Stripe's test mode.
require_once __DIR__ . '/../mail_lib.php';
require_once __DIR__ . '/where_lib.php';
require_once __DIR__ . '/egg_lib.php';
require_once __DIR__ . '/pay_lib.php';

$ask = egg_question('pay', 3000);
$egg = where_egg((string)$_SERVER['HTTP_X_ZITRO_EGG'], zitroSecret('EGG_KEYS'));
$key = pay_key(zitroSecret('EGG_PAY_STRIPE_KEY'));
if ($key === '') egg_reply(503, ['error' => 'not_set_up']);
$text = fn(string $k): string => is_string($ask[$k] ?? null) ? $ask[$k] : '';
$now = time();
try {
    $db = pay_db(getenv('EGG_PAY_DB') ?: privateDir() . '/egg-pay-test.db');
    switch ($text('do')) {
        case 'state':
            $setup = pay_setup_check($db, $key, $egg, $now);
            pay_forget($db, $key);
            egg_reply(200, pay_state($db, $egg, $setup, $now));
        case 'setup':
            if (pay_pem($text('pub')) === null) egg_reply(400, ['error' => 'bad_key']);
            $was = pay_pub($db, $egg);
            if (!pay_may_replace($was, $text('pub'), $text('sig'))) egg_reply(409, ['error' => 'other_key']);
            $page = pay_setup($db, $key, $egg, $text('pub'), $was, rtrim(getenv('ZITRO_SITE_URL') ?: 'https://zitro.spot', '/'), $now);
            $page ? egg_reply(200, $page) : egg_reply(502, ['error' => 'stripe']);
        case 'order':
            $order = pay_order($db, $egg, $text('offer'), $now);
            $order ? egg_reply(200, ['order' => $order]) : egg_reply(404, ['error' => 'no_offer']);
        case 'pay':
            egg_reply(200, ['state' => pay_pay($db, $key, $egg, $text('order'), $text('sig'), $now)]);
        default:
            egg_reply(400, ['error' => 'bad_request']);
    }
} catch (PDOException $e) {
    error_log('egg pay: ' . $e->getMessage());
    egg_reply(500, ['error' => 'server']);
}
