<?php
// Blocks paying with an egg (TEST VERSION, api/pay.php) from any browser, with the code the egg showed when the card was stored.
// Also the short link to Stripe's page for the card (?go=), and the page where Stripe sends people afterwards (?card=).
require_once __DIR__ . '/mail_lib.php';
require_once __DIR__ . '/api/where_lib.php';
require_once __DIR__ . '/api/pay_lib.php';
header('Cache-Control: no-store');
header('X-Robots-Tag: noindex');
header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'");
$card = $_GET['card'] ?? '';
$said = ''; $good = false;
if (is_string($_GET['go'] ?? null)) {
    try { $to = pay_go(pay_db(getenv('EGG_PAY_DB') ?: privateDir() . '/egg-pay-test.db'), $_GET['go'], time()); } catch (PDOException $e) { error_log('egg lock: ' . $e->getMessage()); $to = null; }
    if ($to !== null) { header('Location: ' . $to, true, 302); exit; }
    http_response_code(404); $card = 'old';
}
if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST') {
    $code = is_string($_POST['code'] ?? null) ? $_POST['code'] : '';
    $from = hash('sha256', 'egg-lock ' . ($_SERVER['REMOTE_ADDR'] ?? ''));
    if (strlen($code) > 40 || !preg_match('/^[A-Z0-9]{12}$/', preg_replace('/[^A-Z0-9]/', '', strtoupper($code)))) $said = 'Der Code hat 12 Zeichen. Bitte nochmals prüfen.';
    elseif (!where_count(getenv('WHERE_COUNT_DIR') ?: __DIR__ . '/api/cache', $from, 'lock', 30, time())) { http_response_code(429); $said = 'Zu viele Versuche. Morgen geht es wieder.'; }
    else try {
        $good = pay_freeze(pay_db(getenv('EGG_PAY_DB') ?: privateDir() . '/egg-pay-test.db'), pay_key(zitroSecret('EGG_PAY_STRIPE_KEY')), $code);
        $said = $good ? 'Gesperrt. Mit diesem Ei kann niemand mehr zahlen.' : 'Diesen Code kennen wir nicht. Bitte nochmals prüfen.';
    } catch (PDOException $e) { error_log('egg lock: ' . $e->getMessage()); http_response_code(500); $said = 'Das hat nicht geklappt. Bitte gleich nochmals versuchen.'; }
}
$title = $card === 'stored' ? 'Karte hinterlegt' : ($card === 'canceled' ? 'Keine Karte hinterlegt' : ($card === 'old' ? 'Dieser Link gilt nicht mehr' : 'Zahlen sperren'));
?><!DOCTYPE html>
<html lang="de-CH"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title><?= $title ?> · Zitro Ei</title>
<style>
body{margin:0;background:#fbf8ef;color:#1d1d1b;font:18px/1.5 system-ui,sans-serif}main{max-width:30rem;margin:0 auto;padding:2.5rem 1.25rem}
h1{font-size:1.9rem;line-height:1.2;margin:.5rem 0 1rem}.test{display:inline-block;background:#ffe26b;padding:.15rem .6rem;border-radius:.4rem;font-weight:600;font-size:.95rem}
label{display:block;font-weight:600;margin:1.5rem 0 .4rem}input{box-sizing:border-box;width:100%;font:1.3rem ui-monospace,monospace;letter-spacing:.06em;text-transform:uppercase;padding:.7rem;border:2px solid #767676;border-radius:.6rem;background:#fff;color:inherit}
button{margin-top:1rem;width:100%;min-height:3rem;font:600 1.1rem system-ui,sans-serif;border:0;border-radius:.6rem;background:#b3261e;color:#fff}:focus-visible{outline:3px solid #1b66d1;outline-offset:2px}.said{padding:.8rem 1rem;border-radius:.6rem;background:#fde3e0}.good{background:#d9f0dc}
</style></head><body><main>
<span class="test">Testversion, kein echtes Geld</span>
<h1><?= $title ?></h1>
<?php if ($card === 'stored'): ?>
<p>Du kannst diese Seite schliessen. Das Ei zeigt gleich die Karte und einen Sperrcode. Schreib den Code auf: Damit sperrst du das Zahlen auf dieser Seite, falls das Ei verloren geht.</p>
<?php elseif ($card === 'canceled'): ?>
<p>Du hast abgebrochen. Auf dem Ei kannst du es jederzeit nochmals starten.</p>
<?php elseif ($card === 'old'): ?>
<p>Starte auf dem Ei nochmals «Karte hinterlegen» und scanne den neuen Code.</p>
<?php else: ?>
<p>Ei verloren? Gib den Sperrcode ein, den das Ei beim Hinterlegen der Karte gezeigt hat.</p>
<?php if ($said !== ''): ?><p class="said<?= $good ? ' good' : '' ?>" role="status"><?= htmlspecialchars($said) ?></p><?php endif; ?>
<?php if (!$good): ?><form method="post" action="egg-lock.php"><label for="code">Sperrcode</label><input id="code" name="code" autocomplete="off" autocapitalize="characters" spellcheck="false" maxlength="20" placeholder="ABCD-EFGH-JKLM" required><button>Zahlen sperren</button></form>
<?php else: ?><p>Wenn du das Ei wieder hast, hinterleg die Karte auf dem Ei neu.</p><?php endif; ?>
<?php endif; ?>
</main></body></html>
