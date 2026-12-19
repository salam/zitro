<?php
// A buyer answers from the mail: should the Zitro arrive by 24 December, or is after the 26th fine as well?
// The mail's two buttons lead here with the order number, the choice and a token only that buyer has.
// Opening the link only asks; the answer counts once the buyer presses the button on this page, so mail
// scanners that open every link don't answer for anybody. The latest answer of an order is the one that counts.
require_once 'db.php';

const CHOICES = ['24' => 'Bis 24. bitte', '26' => 'Auch okay nach dem 26.'];

/** The token in an order's links: made with a secret of this server, so nobody can answer for another order */
function deliveryToken($orderId) {
    $secret = zitroSecret('STRIPE_WEBHOOK_SECRET');
    return $secret === '' ? '' : substr(hash_hmac('sha256', 'delivery-choice:' . (int)$orderId, $secret), 0, 32);
}

function page($title, $html) {
    header('Content-Type: text/html; charset=UTF-8');
    header('Cache-Control: no-store');
    header('X-Robots-Tag: noindex');
    echo '<!DOCTYPE html><html lang="de"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
        . '<meta name="robots" content="noindex"><title>' . htmlspecialchars($title) . ' · Zitro</title><style>'
        . 'body{margin:0;background:#f4efe6;color:#2b2721;font:17px/1.5 -apple-system,"Segoe UI",Helvetica,Arial,sans-serif}'
        . 'main{max-width:30em;margin:12vh auto;padding:0 1.4em}h1{font-size:1.6em;line-height:1.2;margin:0 0 .6em}'
        . 'button{font:inherit;font-weight:600;background:#f2b705;color:#2b2721;border:0;border-radius:.6em;padding:.8em 1.4em;cursor:pointer;margin-top:.6em}'
        . 'a{color:inherit}.soft{color:#5f584d;font-size:.9em;margin-top:2em}</style><main><h1>' . htmlspecialchars($title) . '</h1>'
        . $html . '</main></html>';
    exit;
}

// Called by the script that sends the mails (ssh, php delivery-choice.php <order id>): prints that order's token
if (PHP_SAPI === 'cli') {
    echo deliveryToken($argv[1] ?? 0), "\n";
    exit;
}

$number = $_REQUEST['o'] ?? '';
$choice = $_REQUEST['c'] ?? '';
$token = $_REQUEST['t'] ?? '';
$id = is_string($number) && ctype_digit($number) && strlen($number) < 9 ? (int)$number - 47380 : 0;
$expected = deliveryToken($id);
if ($id < 1 || !is_string($choice) || !isset(CHOICES[$choice]) || !is_string($token) || $expected === '' || !hash_equals($expected, $token)) {
    http_response_code(404);
    page('Dieser Link stimmt nicht', '<p>Bitte nimm den Knopf aus der Mail, oder schreib an <a href="mailto:matthias@sala.ch">matthias@sala.ch</a>.</p>');
}

$db = getDb();
$find = $db->prepare("SELECT id, full_name, email FROM orders WHERE id = ? AND order_status = 'paid'");
$find->execute([$id]);
$order = $find->fetch(PDO::FETCH_ASSOC);
if (!$order) {
    http_response_code(404);
    page('Dieser Link stimmt nicht', '<p>Bitte schreib an <a href="mailto:matthias@sala.ch">matthias@sala.ch</a>.</p>');
}
$label = CHOICES[$choice];
$other = $choice === '24' ? '26' : '24';
$link = fn($c) => '?o=' . rawurlencode($number) . '&amp;c=' . $c . '&amp;t=' . rawurlencode($token);

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    page('Bestellung #' . $number . ': ' . $label,
        '<p>Stimmt das so? Dann bestätige bitte kurz.</p><form method="post" action="' . $link($choice) . '">'
        . '<button type="submit">Ja: ' . htmlspecialchars($label) . '</button></form>'
        . '<p class="soft">Doch lieber «<a href="' . $link($other) . '">' . htmlspecialchars(CHOICES[$other]) . '</a>»?</p>');
}

$db->exec("CREATE TABLE IF NOT EXISTS delivery_choices (
    id INTEGER PRIMARY KEY AUTOINCREMENT, order_id INTEGER NOT NULL, choice TEXT NOT NULL,
    chosen_at DATETIME DEFAULT CURRENT_TIMESTAMP)");
$db->prepare("INSERT INTO delivery_choices (order_id, choice) VALUES (?, ?)")->execute([$id, $choice]);
error_log("Delivery choice #$number: $choice");
sendNotificationEmail("Lieferwunsch #$number: $label",
    "Bestellung #$number ({$order['full_name']}, {$order['email']}) hat gewählt: $label\n");

page('Danke, ist notiert',
    '<p>Bestellung #' . htmlspecialchars($number) . ': <b>' . htmlspecialchars($label) . '</b></p><p>'
    . ($choice === '24' ? 'Ich setze alles daran, dass dein Zitro bis am 24. Dezember bei dir ist.'
                        : 'Danke für deine Geduld. Dein Zitro kommt nach Weihnachten, und ich melde mich, sobald er unterwegs ist.')
    . '</p><p>Frohe Festtage<br>Matthias</p><p class="soft">Doch anders? Nimm einfach den anderen Knopf in der Mail.</p>');
