<?php
// The delivery question (webpage2/delivery-choice.php) against php -S (run.sh starts it): the mail's links ask,
// only the page's button answers, nobody answers for another order, and the latest answer is the one on top.
[$site, $temp] = [$argv[1], $argv[2]];
$base = 'http://127.0.0.1:8791/delivery-choice.php';
putenv("ZITRO_DB=$temp/delivery.db");
putenv("ZITRO_SECRETS=$temp/none.php");
require "$site/db.php";

$failed = 0;
function check($what, $ok, $shown = null) {
    global $failed;
    if (!$ok) { $failed++; echo "FAIL: $what" . ($shown !== null ? ': ' . json_encode($shown) : '') . "\n"; }
}
/** Returns [status, page] */
function ask($query, $post = false) {
    global $base;
    $ch = curl_init("$base?$query");
    curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_POST => $post]);
    if ($post) curl_setopt($ch, CURLOPT_POSTFIELDS, '');
    $page = curl_exec($ch);
    return [curl_getinfo($ch, CURLINFO_HTTP_CODE), $page];
}
function addOrder($name, $status) {
    getDb()->prepare("INSERT INTO orders (full_name, email, address, city, state, zip, country, device, product_price,
        shipping_cost, total_cost, order_status) VALUES (?, 'kim@example.com', 'Weg 1', 'Bern', 'BE', '3000', 'CH', 's3',
        50, 5, 55, ?)")->execute([$name, $status]);
    return (int)getDb()->lastInsertId();
}
function answers($id) {
    $db = getDb();
    if (!$db->query("SELECT 1 FROM sqlite_master WHERE name = 'delivery_choices'")->fetchColumn()) return [];
    return $db->query("SELECT choice FROM delivery_choices WHERE order_id = $id ORDER BY id")->fetchAll(PDO::FETCH_COLUMN);
}
$token = fn($id) => substr(hash_hmac('sha256', "delivery-choice:$id", 'whsec_test'), 0, 32);

$paid = addOrder('Paid <Buyer>', 'paid');
$other = addOrder('Other Buyer', 'paid');
$pending = addOrder('Not Paid', 'pending');
$number = orderNumber($paid);
$link = fn($choice, $t = null) => "o=$number&c=$choice&t=" . ($t ?? $token($paid));

[$status, $page] = ask($link('24'));
check('the link asks', $status === 200 && strpos($page, 'Bis 24. bitte') !== false && strpos($page, '<form method="post"') !== false, $status);
check('opening the link answers nothing', answers($paid) === []);
check('no mail for opening the link', !file_exists("$temp/mail.txt") || strpos(file_get_contents("$temp/mail.txt"), 'Lieferwunsch') === false);

foreach (['no token' => "o=$number&c=24", 'wrong token' => $link('24', str_repeat('0', 32)),
          "another order's token" => $link('24', $token($other)), 'unknown choice' => $link('25'),
          'no order number' => 'c=24&t=' . $token($paid), 'unpaid order' => 'o=' . orderNumber($pending) . '&c=24&t=' . $token($pending),
          'order that does not exist' => 'o=' . orderNumber(999) . '&c=24&t=' . $token(999)] as $what => $query) {
    check("$what is refused when opened", ask($query)[0] === 404);
    check("$what is refused when answered", ask($query, true)[0] === 404);
}
check('refused calls answer nothing', answers($paid) === [] && answers($other) === [] && answers($pending) === []);

[$status, $page] = ask($link('26'), true);
check('the button answers', $status === 200 && strpos($page, 'Danke, ist notiert') !== false, $status);
check('the answer is stored', answers($paid) === ['26'], answers($paid));
$mail = file_exists("$temp/mail.txt") ? iconv_mime_decode_headers(file_get_contents("$temp/mail.txt"))['Subject'] ?? '' : '';
check('the admin hears about it', strpos(is_array($mail) ? implode(' ', $mail) : $mail, "Lieferwunsch #$number") !== false, $mail);
ask($link('24'), true);
check('a changed mind: both kept, the latest last', answers($paid) === ['26', '24'], answers($paid));
check("the other order's answers stay empty", answers($other) === []);

if ($failed) { echo "delivery question: $failed failed\n"; exit(1); }
echo "delivery question: ok\n";
