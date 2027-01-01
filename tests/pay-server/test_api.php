<?php
// Paying with the egg against php -S with a made-up Stripe. Usage: test_api.php <temp dir>
require __DIR__ . '/../../webpage2/api/pay_lib.php';
$temp = $argv[1]; $site = getenv('SITE_URL'); $fake = "$temp/stripe"; $db = pay_db(getenv('EGG_PAY_DB')); $failed = 0; $count = 0;
function ok(bool $good, string $what): void { global $failed, $count; $count++; if (!$good) { $failed++; echo "FAIL: $what\n"; } }
function prepare(array $ask, string $key = '', string $port = ''): CurlHandle {
    global $site; $c = curl_init(($port ?: $site) . '/api/pay.php');
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_POSTFIELDS => json_encode($ask), CURLOPT_HTTPHEADER => ['X-Zitro-Egg: ' . ($key ?: getenv('KEY'))]]); return $c;
}
function ask(array $ask, string $key = '', string $port = ''): array { $c = prepare($ask, $key, $port); $b = curl_exec($c); return ['code' => curl_getinfo($c, CURLINFO_HTTP_CODE)] + (json_decode((string)$b, true) ?? ['raw' => $b]); }
function lock(string $code): string { global $site; $c = curl_init("$site/egg-lock.php"); curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_POSTFIELDS => http_build_query(['code' => $code])]); return (string)curl_exec($c); }
function pair(): array { $k = openssl_pkey_new(['private_key_type' => OPENSSL_KEYTYPE_EC, 'curve_name' => 'prime256v1']); $d = openssl_pkey_get_details($k)['ec'];
    return [$k, base64_encode("\x04" . str_pad($d['x'], 32, "\0", STR_PAD_LEFT) . str_pad($d['y'], 32, "\0", STR_PAD_LEFT))]; }
function sign(array $o, $k): string { openssl_sign(pay_text($o), $s, $k, OPENSSL_ALGO_SHA256); return base64_encode($s); }
function renew(string $pub, $by): string { openssl_sign("zitro-setup-1\n$pub", $s, $by, OPENSSL_ALGO_SHA256); return base64_encode($s); }
function store(string $card, $by = null): array { global $fake; [$k, $pub] = pair(); $s = ask(['do' => 'setup', 'pub' => $pub] + ($by ? ['sig' => renew($pub, $by)] : [])); file_put_contents("$fake/" . file_get_contents("$fake/last_session") . '.card', $card); return [$k, $pub, $s['lock'], ask(['do' => 'state'])]; }
function order(string $offer): array { return ask(['do' => 'order', 'offer' => $offer])['order']; }
function pay(array $o, $k): string { $a = ask(['do' => 'pay', 'order' => $o['id'], 'sig' => sign($o, $k)]); return $a['state'] ?? 'HTTP ' . $a['code']; }
function charges(): int { global $fake; return count(array_filter(glob("$fake/pi_*.json"), fn($f) => json_decode(file_get_contents($f), true)['status'] === 'succeeded')); }
function fresh(): void { global $db, $fake; $db->exec('DELETE FROM orders'); array_map('unlink', glob("$fake/pi_*.json")); }

// Who gets in, and with which key of Stripe
ok(ask(['do' => 'state'], str_repeat('x', 40))['code'] === 403, 'an unknown egg stays out');
ok(ask(['do' => 'state'], '', getenv('LIVE_URL'))['error'] === 'not_set_up', 'a live key is refused');
foreach (['', 'sk_live_abc', 'rk_live_abc', "sk_test_a\nb", 'pk_test_abc'] as $k) ok(pay_key($k) === '', "not accepted: $k");
ok(pay_key('sk_test_abc') !== '' && pay_key('rk_test_abc') !== '', 'test keys are accepted');

// Before a card is stored
$s = ask(['do' => 'state']); ok($s['code'] === 200 && $s['test'] === true && !$s['ready'] && $s['setup'] === 'none' && count($s['offers']) === 4, 'state without a card');
[$k0] = pair(); ok(pay(order('kino'), $k0) === 'no_card', 'no card, no payment');
ok(ask(['do' => 'setup', 'pub' => 'AAAA'])['error'] === 'bad_key', 'a broken key is refused');
ok(ask(['do' => 'setup', 'pub' => base64_encode("\x04" . str_repeat('a', 64))])['error'] === 'bad_key', 'a point off the curve is refused');
touch("$fake/live"); ok(ask(['do' => 'setup', 'pub' => pair()[1]])['error'] === 'stripe', 'an answer with real money is refused'); unlink("$fake/live");

// Storing a card
[$k, $pub] = pair(); $set = ask(['do' => 'setup', 'pub' => $pub]);
function follow(string $url): array { $c = curl_init($url); curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true]); $b = (string)curl_exec($c); return [curl_getinfo($c, CURLINFO_HTTP_CODE), (string)curl_getinfo($c, CURLINFO_REDIRECT_URL), $b]; }
[$code, $to] = follow($set['url']); ok($code === 302 && str_starts_with($to, 'https://checkout.stripe.test/') && strlen($set['url']) < 62, 'the short link leads to Stripe');
[$code, $to, $b] = follow("$site/egg-lock.php?go=NOSUCHLINK"); ok($code === 404 && $to === '' && str_contains($b, 'gilt nicht mehr'), 'an unknown link leads nowhere');
ok(preg_match('/^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$/', $set['lock']) === 1, 'setup gives a page and a lock code');
$s = ask(['do' => 'state']); ok($s['setup'] === 'waiting' && !$s['ready'], 'waiting for the card');
file_put_contents("$fake/" . file_get_contents("$fake/last_session") . '.card', 'pm_good1');
$s = ask(['do' => 'state']); ok($s['setup'] === 'done' && $s['ready'] && $s['card'] === ['brand' => 'visa', 'last4' => '4242'] && $s['pub'] === $pub, 'card stored');
ok(!preg_match('/(cus|pm|cs|pi)_/', json_encode($s)), 'no ids of Stripe leave the server');
ok(ask(['do' => 'state'])['setup'] === 'none', 'setup is over');

// Paying
$o = order('kino'); ok($o['amount'] === 1800 && $o['currency'] === 'chf', 'the server sets the price');
ok(ask(['do' => 'order', 'offer' => 'yacht'])['error'] === 'no_offer', 'only known offers');
ok(pay($o, $k0) === 'bad_signature', 'the signature of another key');
ok(ask(['do' => 'pay', 'order' => $o['id'], 'sig' => sign(['amount' => 100] + $o, $k)])['state'] === 'bad_signature', 'another price was shown');
ok(ask(['do' => 'pay', 'order' => $o['id'], 'sig' => ''])['state'] === 'bad_signature', 'no signature');
ok(ask(['do' => 'pay', 'order' => order('museum')['id'], 'sig' => sign($o, $k)])['state'] === 'bad_signature', 'the signature of another order');
ok(ask(['do' => 'pay', 'order' => ['x'], 'sig' => 5])['state'] === 'unknown_order', 'nonsense instead of text');
ok(ask(['do' => 'pay', 'order' => $o['id'], 'sig' => sign($o, $k)], getenv('KEY2'))['state'] === 'unknown_order', 'another egg cannot pay it');
ok(charges() === 0, 'nothing was charged so far');
ok(pay($o, $k) === 'paid', 'paid'); ok(pay($o, $k) === 'paid' && charges() === 1, 'the same order twice is charged once');
$s = ask(['do' => 'state']); ok($s['left'] === 8200 && $s['receipts'][0]['title'] === 'Testkino, 1 Platz' && $s['receipts'][0]['state'] === 'paid', 'receipt and rest of the day');
$o = order('kino'); $db->exec("UPDATE orders SET expires = " . (time() - 5) . " WHERE id = '{$o['id']}'"); $o['expires'] = (int)pay_row($db, 'SELECT expires FROM orders WHERE id = ?', [$o['id']])['expires'];
ok(pay($o, $k) === 'expired', 'an offer that is too old');

// Limits
ok(pay(order('festival'), $k) === 'over_limit', 'above 50 francs');
fresh(); for ($i = 0; $i < 4; $i++) ok(pay(order('konzert'), $k) === 'paid', "concert $i"); ok(pay(order('museum'), $k) === 'over_day' && charges() === 4, 'above 100 francs a day');
$db->exec('UPDATE orders SET charged = ' . (pay_midnight(time()) - 1)); ok(pay(order('museum'), $k) === 'paid', 'a new day');
ok(pay_midnight(strtotime('2027-07-01T22:30:00Z')) === strtotime('2027-07-01T22:00:00Z') && pay_midnight(strtotime('2027-01-01T22:30:00Z')) === strtotime('2026-12-31T23:00:00Z'), 'midnight in Switzerland');
fresh(); for ($i = 0; $i < 3; $i++) pay(order('konzert'), $k); $m = curl_multi_init(); $all = [];       // 26.50 left: only one of six at 24.50 fits
for ($i = 0; $i < 6; $i++) { $o = order('konzert'); $c = prepare(['do' => 'pay', 'order' => $o['id'], 'sig' => sign($o, $k)]); curl_multi_add_handle($m, $c); $all[] = $c; }
do { curl_multi_exec($m, $run); curl_multi_select($m, 0.1); } while ($run);
$got = array_count_values(array_map(fn($c) => json_decode(curl_multi_getcontent($c), true)['state'] ?? '?', $all)); ok($got == ['paid' => 1, 'over_day' => 5] && charges() === 4, 'six at once: ' . json_encode($got));

// Unclear: the answer of Stripe is missing
fresh(); touch("$fake/slow"); $o = order('kino'); ok(pay($o, $k) === 'pending', 'no answer: not known yet'); ok(ask(['do' => 'state'])['left'] === 8200, 'an unclear charge counts'); unlink("$fake/slow");
ok(pay($o, $k) === 'paid' && charges() === 1, 'asked again: paid, and only once');
fresh(); touch("$fake/slow"); $o = order('kino'); pay($o, $k); unlink("$fake/slow"); $db->exec('UPDATE orders SET charged = charged - 700'); ok(pay($o, $k) === 'paid' && charges() === 1, 'asked much later: found');
fresh(); touch("$fake/down"); $o = order('kino'); ok(pay($o, $k) === 'pending', 'Stripe is down'); unlink("$fake/down"); $db->exec('UPDATE orders SET charged = charged - 700');
ok(pay($o, $k) === 'failed' && charges() === 0, 'asked much later: it never arrived, and is not charged now');
touch("$fake/broken"); ok(pay(order('kino'), $k) === 'failed' && ask(['do' => 'state'])['left'] === 10000, 'our own mistake is not called a refusal'); unlink("$fake/broken");

// Other cards, replacing and blocking
fresh(); [$k2, , $lock2, $s] = store('pm_poor', $k); ok($s['ready'], 'another card'); ok(pay(order('kino'), $k) === 'bad_signature', 'the old key no longer counts');
ok(str_contains(file_get_contents("$fake/asked.log"), 'POST /v1/payment_methods/pm_good1/detach'), 'the old card is removed at Stripe');
ok(pay(order('kino'), $k2) === 'declined', 'declined'); ok(ask(['do' => 'state'])['left'] === 10000, 'a refusal does not count');
[$k3] = store('pm_bank', $k2); $o = order('kino'); ok(pay($o, $k3) === 'bank' && pay($o, $k3) === 'bank', 'the bank wants the phone');
ok(json_decode(file_get_contents(glob("$fake/pi_*.json")[1]), true)['status'] === 'canceled', 'and nobody can finish it later');
[$k4, , $lock] = store('pm_good2', $k3); ok(str_contains(lock('AAAA-BBBB-CCCC'), 'kennen wir nicht'), 'a wrong lock code'); ok(str_contains(lock($lock2), 'kennen wir nicht'), 'the code of an old card'); ok(str_contains(lock('abc'), '12 Zeichen'), 'a short code');
ok(pay(order('museum'), $k4) === 'paid', 'still works'); ok(str_contains(lock(strtolower(str_replace('-', ' ', $lock))), 'Gesperrt'), 'blocked, also typed in small letters');
ok(pay(order('museum'), $k4) === 'frozen', 'a blocked egg pays nothing'); $s = ask(['do' => 'state']); ok($s['frozen'] && !$s['ready'] && $s['card'] === null, 'the egg says so');
ok(str_contains(file_get_contents("$fake/asked.log"), 'POST /v1/payment_methods/pm_good2/detach'), 'the card is removed at Stripe');
[$k5, , , $s] = store('pm_good3'); ok($s['ready'] && !$s['frozen'] && pay(order('museum'), $k5) === 'paid', 'a new card unblocks');
[$thief, $pub] = pair(); ok(ask(['do' => 'setup', 'pub' => $pub])['error'] === 'other_key' && ask(['do' => 'setup', 'pub' => $pub, 'sig' => renew($pub, $thief)])['error'] === 'other_key', 'nobody else puts in another card');
ok(ask(['do' => 'setup', 'pub' => $pub, 'sig' => renew(pair()[1], $k5)])['error'] === 'other_key', 'a signature for another new key');
$set = ask(['do' => 'setup', 'pub' => $pub, 'sig' => renew($pub, $k5)]); ok(pay(order('museum'), $k5) === 'paid', 'an unfinished setup changes nothing');
ok(str_contains(lock($set['lock']), 'Gesperrt'), 'the code of an unfinished setup works'); ok(ask(['do' => 'state'])['setup'] === 'none', 'and ends it');

// Blocked while a charge is unclear, and while Stripe does not answer
[$k6, , $lock, $s] = store('pm_good4', $k5); ok($s['ready'], 'card for the last part'); fresh(); touch("$fake/down"); $o = order('kino'); ok(pay($o, $k6) === 'pending', 'unclear'); unlink("$fake/down"); touch("$fake/nodetach");
lock($lock); ok((int)pay_row($db, 'SELECT COUNT(*) AS n FROM gone', [])['n'] === 1, 'Stripe has not forgotten the card yet: remembered');
ok(pay($o, $k6) === 'pending' && charges() === 0, 'after the block it is not sent again'); $db->exec('UPDATE orders SET charged = charged - 700'); ok(pay($o, $k6) === 'failed' && charges() === 0, 'and later it is clear: never charged');
unlink("$fake/nodetach"); ask(['do' => 'state']); ok((int)pay_row($db, 'SELECT COUNT(*) AS n FROM gone', [])['n'] === 0, 'the card is forgotten with the next question');
[$k7, , $lock] = store('pm_good5'); fresh(); touch("$fake/slow"); $o = order('kino'); pay($o, $k7); unlink("$fake/slow"); lock($lock); ok(pay($o, $k7) === 'paid' && charges() === 1, 'a charge that went through before the block is found');

// The app asks several times at once just when the card has been entered
[$k8, $pub] = pair(); ask(['do' => 'setup', 'pub' => $pub]); file_put_contents("$fake/" . file_get_contents("$fake/last_session") . '.card', 'pm_twice'); touch("$fake/slowpage"); $m = curl_multi_init();
for ($i = 0; $i < 5; $i++) curl_multi_add_handle($m, prepare(['do' => 'state'])); do { curl_multi_exec($m, $run); curl_multi_select($m, 0.1); } while ($run); unlink("$fake/slowpage"); $s = ask(['do' => 'state']);
ok($s['ready'] && $s['pub'] === $pub && !str_contains(file_get_contents("$fake/asked.log"), 'pm_twice/detach'), 'asked five times at once: the new card stays'); fresh(); ok(pay(order('kino'), $k8) === 'paid', 'and pays');

// A signature made by CryptoKit in Swift (tests/pay-server/sign.swift), the way the app makes it
[$swift, $psig] = explode(' ', trim(file_get_contents("$temp/swift.txt")));
$o = ['id' => 'abc', 'seller' => 'Zitro Testkasse', 'title' => 'Zürcher Büüssi, 1 Platz', 'amount' => 1800, 'currency' => 'chf', 'expires' => 1800000000];
ok(pay_signed($o, $swift, $psig), 'a signature from Swift'); ok(!pay_signed(['amount' => 1801] + $o, $swift, $psig), 'and only for this price');
echo $failed ? "$failed of $count failed\n" : "pay server: $count checks passed\n"; exit($failed ? 1 : 0);
