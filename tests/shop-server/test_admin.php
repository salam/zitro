<?php
// The admin page (webpage2/admin.php) against php -S (run.sh starts it): login with the password that
// scripts/set_admin_password.php stored, orders to ship, marking them shipped and taking it back.
[$site, $temp, $password] = [$argv[1], $argv[2], $argv[3]];
$base = 'http://127.0.0.1:8791';
putenv("ZITRO_DB=$temp/admin.db");
putenv("ZITRO_SECRETS=$temp/none.php");
require "$site/db.php";

$failed = 0;
function check($what, $ok, $shown = null) {
    global $failed;
    if (!$ok) { $failed++; echo "FAIL: $what" . ($shown !== null ? ': ' . json_encode($shown) : '') . "\n"; }
}
/** One browser: keeps its cookies in $jar. Returns [status, page] without following redirects */
function browse($jar, $fields = null) {
    global $base;
    $ch = curl_init("$base/admin.php");
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_COOKIEJAR => $jar, CURLOPT_COOKIEFILE => $jar]);
    if ($fields !== null) curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($fields));
    $page = curl_exec($ch);
    return [curl_getinfo($ch, CURLINFO_HTTP_CODE), $page];
}
function addOrder($name, $status, $orderedAt) {
    getDb()->prepare("INSERT INTO orders (full_name, email, address, city, state, zip, country, device, product_price,
        shipping_cost, total_cost, order_status, ordered_at) VALUES (?, 'kim@example.com', 'Weg <1>', 'Bern', 'BE', '3000',
        'CH', 's3', 50, 5, 55, ?, ?)")->execute([$name, $status, $orderedAt]);
    return (int)getDb()->lastInsertId();
}
function shippedAt($id) {
    return getDb()->query("SELECT shipped_at FROM orders WHERE id = $id")->fetchColumn();
}
function toShip($page) {
    return preg_match('/id="toShip">(\d+)</', $page, $m) ? (int)$m[1] : null;
}

$first = addOrder('Paid First', 'paid', '2026-01-01 10:00:00');
$second = addOrder('Paid Second', 'paid', '2026-01-02 10:00:00');
$pending = addOrder('Not Paid', 'pending', '2026-01-03 10:00:00');

// Strangers: no orders, no marking
$stranger = "$temp/stranger.txt";
check('stranger sees no order', strpos(browse($stranger)[1], 'Paid First') === false);
browse($stranger, ['ship' => $first]);
check('stranger marks nothing', shippedAt($first) === null, shippedAt($first));
check('wrong password refused', strpos(browse($stranger, ['login' => 1, 'username' => 'admin', 'password' => 'wrong'])[1], 'Invalid credentials') !== false);

// Login
$admin = "$temp/admin.txt";
check('login', browse($admin, ['login' => 1, 'username' => 'admin', 'password' => $password])[0] === 302);
$page = browse($admin)[1];
check('two to ship', toShip($page) === 2, toShip($page));
check('address shown, escaped', strpos($page, 'Weg &lt;1&gt;') !== false && strpos($page, '3000 Bern') !== false);
preg_match('/name="csrf" value="([0-9a-f]+)"/', $page, $m);
$csrf = $m[1] ?? '';
check('button for paid orders only', strpos($page, "name=\"ship\" value=\"$first\"") !== false
    && strpos($page, "name=\"ship\" value=\"$pending\"") === false);

// Marking
check('without the form\'s token refused', browse($admin, ['ship' => $first])[0] === 403 && shippedAt($first) === null);
check('marked', browse($admin, ['ship' => $first, 'csrf' => $csrf])[0] === 302 && shippedAt($first) !== null);
$status = getDb()->query("SELECT order_status FROM orders WHERE id = $first")->fetchColumn();
check('still counts as paid', $status === 'paid', $status);
$page = browse($admin)[1];
check('one to ship', toShip($page) === 1, toShip($page));
check('shown as shipped', substr_count($page, '>shipped<') === 1);
check('open order above the shipped one', strpos($page, 'Paid Second') < strpos($page, 'Paid First'));
getDb()->exec("UPDATE orders SET shipped_at = '2026-02-02 02:02:02' WHERE id = $first");
browse($admin, ['ship' => $first, 'csrf' => $csrf]);
check('marking twice keeps the first date', shippedAt($first) === '2026-02-02 02:02:02');
browse($admin, ['ship' => $pending, 'csrf' => $csrf]);
check('an unpaid order is never shipped', shippedAt($pending) === null);

// Taken back
browse($admin, ['unship' => $first, 'csrf' => $csrf]);
check('taken back', shippedAt($first) === null && toShip(browse($admin)[1]) === 2);

// Open orders never drop off the list, however many newer ones there are
for ($i = 0; $i < 55; $i++) addOrder("Later $i", $i < 52 ? 'paid' : 'expired', '2026-03-01 10:00:00');
$page = browse($admin)[1];
check('every open order is listed', toShip($page) === 54 && strpos($page, 'Paid First') !== false
    && substr_count($page, 'name="ship"') === 54, toShip($page));

if ($failed) { echo "shop admin: $failed failed\n"; exit(1); }
echo "shop admin: ok\n";
