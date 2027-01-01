<?php
// Paying with the egg, TEST VERSION: no real money, only invented offers. The logic behind pay.php and egg-lock.php.
// The card stays with Stripe; here are only Stripe's ids, the public key of the egg and what was bought.
// A purchase needs the signature of the egg's own key, which the egg only gives after the PIN. The key that every egg
// has for its questions (X-Zitro-Egg) is not enough, so a copy of it cannot pay.

const PAY_MOST = 5000;          // per purchase, in Rappen
const PAY_DAY = 10000;          // per day in Switzerland
const PAY_EXPIRES = 300;        // seconds to confirm an offer
const PAY_VERSION = '2026-11-18.endive';   // of Stripe's interface; fixed, so that a change there breaks nothing here
const PAY_ASK = 600;            // seconds in which an unclear charge may be sent again
const PAY_SETUP = 1800;         // seconds to enter the card (Stripe's minimum for its page)
// Invented, and named so that nobody takes them for real. The last one is above the limit on purpose.
const PAY_OFFERS = [
    'museum'   => ['title' => 'Testmuseum, 1 Eintritt', 'seller' => 'Zitro Testkasse', 'amount' => 1200],
    'kino'     => ['title' => 'Testkino, 1 Platz', 'seller' => 'Zitro Testkasse', 'amount' => 1800],
    'konzert'  => ['title' => 'Testkonzert, 1 Platz', 'seller' => 'Zitro Testkasse', 'amount' => 2450],
    'festival' => ['title' => 'Testfestival, 1 Tag', 'seller' => 'Zitro Testkasse', 'amount' => 6500],
];

/** Stripe's key for this test, or '' (then nothing works). Never the shop's key, and never one for real money */
function pay_key(string $key): string { return preg_match('/^(sk|rk)_test_\w+$/', $key) ? $key : ''; }

function pay_db(string $path): PDO {
    $db = new PDO('sqlite:' . $path, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
    $db->exec('PRAGMA busy_timeout = 5000');
    $db->exec('CREATE TABLE IF NOT EXISTS eggs (egg TEXT PRIMARY KEY, customer TEXT, method TEXT, brand TEXT, last4 TEXT, pub TEXT, lock TEXT, frozen INTEGER NOT NULL DEFAULT 0)');
    $db->exec('CREATE TABLE IF NOT EXISTS setups (egg TEXT PRIMARY KEY, session TEXT, customer TEXT, pub TEXT, lock TEXT, go TEXT, url TEXT, made INTEGER, was TEXT)');
    $db->exec('CREATE TABLE IF NOT EXISTS gone (method TEXT PRIMARY KEY)');      // cards that Stripe still has to forget
    $db->exec('CREATE TABLE IF NOT EXISTS orders (id TEXT PRIMARY KEY, egg TEXT, title TEXT, seller TEXT, amount INTEGER, currency TEXT, made INTEGER, expires INTEGER,
        state TEXT, customer TEXT, method TEXT, intent TEXT, charged INTEGER)');
    return $db;
}
function pay_row(PDO $db, string $sql, array $with): ?array { $q = $db->prepare($sql); $q->execute($with); return $q->fetch() ?: null; }
function pay_run(PDO $db, string $sql, array $with): int { $q = $db->prepare($sql); $q->execute($with); return $q->rowCount(); }
/** Runs $work with the database locked against other writers */
function pay_alone(PDO $db, callable $work): mixed {
    $db->exec('BEGIN IMMEDIATE');
    try { $out = $work(); $db->exec('COMMIT'); return $out; } catch (Throwable $e) { $db->exec('ROLLBACK'); throw $e; }
}

/** One call to Stripe: [HTTP status, answer]. Status 0: nobody knows whether it arrived. Anything that is not test mode counts as an error */
function pay_stripe(string $key, string $method, string $path, array $params = [], ?string $once = null): array {
    $url = rtrim(getenv('EGG_PAY_STRIPE_BASE') ?: 'https://api.stripe.com', '/') . $path;
    $head = ['Authorization: Bearer ' . $key, 'Stripe-Version: ' . PAY_VERSION];
    if ($once !== null) $head[] = 'Idempotency-Key: ' . $once;
    if ($method === 'GET' && $params) $url .= '?' . http_build_query($params);
    $c = curl_init($url);
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => $head, CURLOPT_CONNECTTIMEOUT => 8,
        CURLOPT_TIMEOUT => (int)(getenv('EGG_PAY_TIMEOUT') ?: 20)]);
    if ($method === 'POST') curl_setopt($c, CURLOPT_POSTFIELDS, http_build_query($params));
    $body = curl_exec($c);
    if ($body === false) { error_log('egg pay: Stripe unreachable: ' . curl_error($c)); return [0, []]; }
    $code = (int)curl_getinfo($c, CURLINFO_HTTP_CODE);
    $answer = json_decode($body, true);
    if (!is_array($answer)) return [0, []];
    if ($code === 200 && ($answer['livemode'] ?? false) !== false) { error_log('egg pay: answer is not test mode'); return [400, []]; }
    if ($code !== 200) error_log("egg pay: Stripe $code " . ($answer['error']['code'] ?? $answer['error']['type'] ?? '') . ($code === 400 ? ': ' . ($answer['error']['message'] ?? '') : ''));
    return [$code, $answer];
}

/** The egg's public key as PEM, from the 65 bytes of a P-256 point in base64; null when it is none */
function pay_pem(string $pub): ?string {
    $raw = base64_decode($pub, true);
    if ($raw === false || strlen($raw) !== 65 || $raw[0] !== "\x04") return null;
    $pem = "-----BEGIN PUBLIC KEY-----\n" . chunk_split(base64_encode(hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200') . $raw), 64, "\n") . "-----END PUBLIC KEY-----\n";
    return openssl_pkey_get_public($pem) ? $pem : null;
}
/** What the egg signs: exactly what it showed. Both sides build this text themselves */
function pay_text(array $o): string {
    return implode("\n", ['zitro-pay-1', $o['id'], $o['seller'], $o['title'], $o['amount'], $o['currency'], $o['expires']]);
}
function pay_signed(array $o, string $pub, string $sig): bool {
    $pem = pay_pem($pub); $raw = base64_decode($sig, true);
    return $pem !== null && $raw !== false && openssl_verify(pay_text($o), $raw, $pem, OPENSSL_ALGO_SHA256) === 1;
}

/** The code that blocks paying from any browser: 12 characters without the ones that look alike (60 bits) */
function pay_code(): string {
    $of = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; $s = '';
    for ($i = 0; $i < 12; $i++) $s .= $of[random_int(0, 31)];
    return implode('-', str_split($s, 4));
}
function pay_code_hash(string $code): string { return hash('sha256', preg_replace('/[^A-Z0-9]/', '', strtoupper($code))); }

/** Midnight in Switzerland */
function pay_midnight(int $now): int { return (new DateTimeImmutable("@$now"))->setTimezone(new DateTimeZone('Europe/Zurich'))->setTime(0, 0)->getTimestamp(); }
/** Spent today. Open charges count too: they may still go through */
function pay_spent(PDO $db, string $egg, int $now): int {
    return (int)pay_row($db, "SELECT COALESCE(SUM(amount), 0) AS n FROM orders WHERE egg = ? AND state IN ('paid', 'pending') AND charged >= ?", [$egg, pay_midnight($now)])['n'];
}

/** Makes Stripe forget the cards that no longer count. Tried again with every question of an egg until Stripe has confirmed it */
function pay_forget(PDO $db, string $key): void {
    if ($key === '') return;
    pay_run($db, 'DELETE FROM gone WHERE method IN (SELECT method FROM eggs)', []);      // never the card that counts
    foreach ($db->query('SELECT method FROM gone LIMIT 5')->fetchAll() as $g) {
        [$code] = pay_stripe($key, 'POST', '/v1/payment_methods/' . rawurlencode($g['method']) . '/detach');
        if ($code === 200 || $code === 400 || $code === 404) pay_run($db, 'DELETE FROM gone WHERE method = ?', [$g['method']]);   // 400, 404: it is not attached any more
    }
}

/** The key that counts for an egg now; '' when it has none or is blocked */
function pay_pub(PDO $db, string $egg): string { return (string)(pay_row($db, 'SELECT pub FROM eggs WHERE egg = ? AND frozen = 0', [$egg])['pub'] ?? ''); }
/** May this new key replace the one that counts? Only if that one signed for it: the egg's ordinary key is not enough to put in another card.
    Without the old key (PIN forgotten) the owner blocks the old card first, with the lock code. */
function pay_may_replace(string $was, string $pub, string $sig): bool {
    if ($was === '') return true;
    $raw = base64_decode($sig, true);
    return $raw !== false && openssl_verify("zitro-setup-1\n$pub", $raw, pay_pem($was), OPENSSL_ALGO_SHA256) === 1;
}

/** Starts storing a card: a new key and a new lock code, valid only once Stripe has the card. Until then the old ones stay */
function pay_setup(PDO $db, string $key, string $egg, string $pub, string $was, string $site, int $now): ?array {
    [$code, $customer] = pay_stripe($key, 'POST', '/v1/customers', ['description' => 'Zitro egg, test version']);
    if ($code !== 200) return null;
    [$code, $page] = pay_stripe($key, 'POST', '/v1/checkout/sessions', ['mode' => 'setup', 'currency' => 'chf', 'customer' => $customer['id'], 'allowed_payment_method_types' => ['card'],
        'locale' => 'de', 'expires_at' => $now + PAY_SETUP + 60, 'success_url' => "$site/egg-lock.php?card=stored", 'cancel_url' => "$site/egg-lock.php?card=canceled"]);
    if ($code !== 200 || empty($page['url'])) return null;
    $lock = pay_code(); $go = str_replace('-', '', pay_code());
    pay_run($db, 'REPLACE INTO setups (egg, session, customer, pub, lock, go, url, made, was) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)', [$egg, $page['id'], $customer['id'], $pub, pay_code_hash($lock), $go, $page['url'], $now, $was]);
    return ['url' => "$site/egg-lock.php?go=$go", 'lock' => $lock];
}
/** Stripe's page behind the short link of a setup. The link is short because the egg shows it as a QR code of 20 mm */
function pay_go(PDO $db, string $go, int $now): ?string {
    return pay_row($db, 'SELECT url FROM setups WHERE go = ? AND made > ?', [$go, $now - PAY_SETUP])['url'] ?? null;
}

/** Looks whether the card has been entered by now, and if so makes the new key count */
function pay_setup_check(PDO $db, string $key, string $egg, int $now): string {
    $s = pay_row($db, 'SELECT * FROM setups WHERE egg = ?', [$egg]);
    if (!$s) return 'none';
    [$code, $page] = pay_stripe($key, 'GET', '/v1/checkout/sessions/' . rawurlencode($s['session']), ['expand' => ['setup_intent.payment_method']]);
    $method = $page['setup_intent']['payment_method'] ?? null;
    if ($code === 200 && ($page['status'] ?? '') === 'complete' && ($page['setup_intent']['status'] ?? '') === 'succeeded' && is_array($method)) {
        // Only this very session, and only if the key it was allowed by still counts
        pay_alone($db, function () use ($db, $s, $egg, $method) {
            if (pay_run($db, 'DELETE FROM setups WHERE egg = ? AND session = ?', [$egg, $s['session']]) !== 1 || pay_pub($db, $egg) !== (string)$s['was']) {
                // Somebody else's setup, or the same one asked twice at once: then the card is already the one that counts
                pay_run($db, 'INSERT OR IGNORE INTO gone SELECT ?1 WHERE NOT EXISTS (SELECT 1 FROM eggs WHERE method = ?1)', [$method['id']]); return;
            }
            pay_run($db, "INSERT OR IGNORE INTO gone SELECT method FROM eggs WHERE egg = ? AND method != '' AND method != ?", [$egg, $method['id']]);
            pay_run($db, 'REPLACE INTO eggs (egg, customer, method, brand, last4, pub, lock, frozen) VALUES (?, ?, ?, ?, ?, ?, ?, 0)',
                [$egg, $s['customer'], $method['id'], $method['card']['brand'] ?? $method['type'] ?? '', $method['card']['last4'] ?? '', $s['pub'], $s['lock']]);
        });
        return 'done';
    }
    if ($now - $s['made'] > PAY_SETUP || ($page['status'] ?? '') === 'expired') { pay_run($db, 'DELETE FROM setups WHERE egg = ? AND session = ?', [$egg, $s['session']]); return 'expired'; }
    return 'waiting';
}

/** Blocks paying: by the code from any browser. Undone only by storing a card anew. False: no such code */
function pay_freeze(PDO $db, string $key, string $code): bool {
    $hash = pay_code_hash($code);
    $known = pay_alone($db, function () use ($db, $hash) {
        // The code of a card that is just being entered works as well
        $waiting = pay_run($db, 'DELETE FROM setups WHERE lock = ?', [$hash]);
        $e = pay_row($db, 'SELECT egg FROM eggs WHERE lock = ?', [$hash]);
        if (!$e) return $waiting > 0;
        pay_run($db, 'DELETE FROM setups WHERE egg = ?', [$e['egg']]);
        pay_run($db, "INSERT OR IGNORE INTO gone SELECT method FROM eggs WHERE egg = ? AND method != ''", [$e['egg']]);
        pay_run($db, "UPDATE eggs SET frozen = 1, method = '', pub = '' WHERE egg = ?", [$e['egg']]);
        return true;
    });
    if ($known) pay_forget($db, $key);
    return $known;
}

function pay_order(PDO $db, string $egg, string $offer, int $now): ?array {
    $of = PAY_OFFERS[$offer] ?? null;
    if (!$of) return null;
    pay_run($db, "DELETE FROM orders WHERE state = 'open' AND expires < ?", [$now - 86400]);
    $o = ['id' => bin2hex(random_bytes(16)), 'seller' => $of['seller'], 'title' => $of['title'], 'amount' => $of['amount'], 'currency' => 'chf', 'expires' => $now + PAY_EXPIRES];
    pay_run($db, "INSERT INTO orders (id, egg, title, seller, amount, currency, made, expires, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'open')",
        [$o['id'], $egg, $o['title'], $o['seller'], $o['amount'], $o['currency'], $now, $o['expires']]);
    return $o;
}

/** Pays a signed order. Returns its state: paid, declined, bank (wants the phone), pending (not known yet), failed (not charged, not the card's fault), or why it was not tried */
function pay_pay(PDO $db, string $key, string $egg, string $id, string $sig, int $now): string {
    $go = pay_alone($db, function () use ($db, $egg, $id, $sig, $now) {
        $o = pay_row($db, 'SELECT * FROM orders WHERE id = ? AND egg = ?', [$id, $egg]);
        if (!$o) return 'unknown_order';
        $e = pay_row($db, 'SELECT * FROM eggs WHERE egg = ?', [$egg]);
        // A charge on its way may be sent again only with the card and key it was made with: after a block or a new card we only look
        if ($o['state'] === 'pending') return ['look' => !$e || $e['frozen'] || $e['method'] !== $o['method']] + $o;
        if ($o['state'] !== 'open') return $o['state'];
        if ($e && $e['frozen']) return 'frozen';
        if (!$e || $e['method'] === '') return 'no_card';
        if (!pay_signed($o, $e['pub'], $sig)) return 'bad_signature';
        if ($now > $o['expires']) return 'expired';
        if ($o['amount'] > PAY_MOST) return 'over_limit';
        if (pay_spent($db, $egg, $now) + $o['amount'] > PAY_DAY) return 'over_day';
        pay_run($db, "UPDATE orders SET state = 'pending', customer = ?, method = ?, charged = ? WHERE id = ?", [$e['customer'], $e['method'], $now, $id]);
        return ['customer' => $e['customer'], 'method' => $e['method'], 'charged' => $now] + $o;
    });
    return is_array($go) ? pay_settle($db, $key, $go, $now) : $go;
}

/** Charges an order, or finds out what became of it. The order's number makes sure that Stripe charges only once */
function pay_settle(PDO $db, string $key, array $o, int $now): string {
    $late = $now > $o['charged'] + PAY_ASK;
    if ($late || !empty($o['look'])) {
        // Asked again much later, or blocked: look, but do not charge any more
        [$code, $list] = pay_stripe($key, 'GET', '/v1/payment_intents', ['customer' => $o['customer'], 'limit' => 100]);
        if ($code !== 200) return 'pending';
        $found = array_values(array_filter($list['data'] ?? [], fn($p) => ($p['metadata']['order'] ?? '') === $o['id']));
        if (!$found && !$late) return 'pending';      // the first question may still be on its way
        if (!$found) return pay_done($db, $o['id'], 'failed', '');
        $p = $found[0];
    } else {
        [$code, $p] = pay_stripe($key, 'POST', '/v1/payment_intents', ['amount' => $o['amount'], 'currency' => $o['currency'], 'customer' => $o['customer'], 'payment_method' => $o['method'],
            'off_session' => 'true', 'confirm' => 'true', 'description' => 'TEST: ' . $o['title'], 'metadata' => ['order' => $o['id']]], 'egg-pay-' . $o['id']);
        if ($code === 0 || $code === 409 || $code === 429 || $code >= 500) return 'pending';
        if ($code !== 200) {
            // A refusal of the card carries the payment it belongs to; without one Stripe did not take our question: our mistake, not the card's
            if (empty($p['error']['payment_intent'])) return pay_done($db, $o['id'], 'failed', '');
            $p = $p['error']['payment_intent'];
        }
    }
    return pay_judge($db, $key, $o, $p);
}
/** From Stripe's view of a payment to ours */
function pay_judge(PDO $db, string $key, array $o, array $p): string {
    $id = (string)($p['id'] ?? '');
    $status = (string)($p['status'] ?? '');
    if ($status === 'succeeded') {
        if (($p['amount_received'] ?? $p['amount'] ?? -1) != $o['amount'] || ($p['currency'] ?? '') !== $o['currency']) error_log("egg pay: order {$o['id']} paid with another amount");
        return pay_done($db, $o['id'], 'paid', $id);
    }
    if ($status === 'processing') return 'pending';
    $bank = $status === 'requires_action' || ($p['last_payment_error']['code'] ?? '') === 'authentication_required';
    // Nobody finishes it later behind the owner's back. Only when Stripe confirms this, the amount is free again
    if ($id !== '' && $status !== 'canceled') {
        [$code, $now] = pay_stripe($key, 'POST', '/v1/payment_intents/' . rawurlencode($id) . '/cancel');
        if ($code !== 200 && ($now['error']['payment_intent']['status'] ?? '') !== 'canceled') return 'pending';
    }
    return pay_done($db, $o['id'], $bank ? 'bank' : 'declined', $id);
}
function pay_done(PDO $db, string $id, string $state, string $intent): string {
    pay_run($db, "UPDATE orders SET state = ?, intent = ? WHERE id = ? AND state = 'pending'", [$state, $intent, $id]);
    return pay_row($db, 'SELECT state FROM orders WHERE id = ?', [$id])['state'];
}

/** What the egg shows. No ids of Stripe leave the server */
function pay_state(PDO $db, string $egg, string $setup, int $now): array {
    $e = pay_row($db, 'SELECT * FROM eggs WHERE egg = ?', [$egg]);
    $ready = $e && !$e['frozen'] && $e['method'] !== '';
    $q = $db->prepare("SELECT id, title, seller, amount, currency, state, charged FROM orders WHERE egg = ? AND state != 'open' ORDER BY charged DESC, rowid DESC LIMIT 20");
    $q->execute([$egg]);
    $offers = [];
    foreach (PAY_OFFERS as $id => $o) $offers[] = ['id' => $id] + $o + ['currency' => 'chf'];
    return ['test' => true, 'setup' => $setup, 'ready' => $ready, 'frozen' => (bool)($e['frozen'] ?? false), 'card' => $ready ? ['brand' => $e['brand'], 'last4' => $e['last4']] : null,
        'pub' => $ready ? $e['pub'] : null, 'most' => PAY_MOST, 'day' => PAY_DAY, 'left' => max(0, PAY_DAY - pay_spent($db, $egg, $now)), 'offers' => $offers, 'receipts' => $q->fetchAll()];
}
