<?php
// Stand-in for api.stripe.com: keeps customers' payments in files and behaves like the test cards. The name of the
// payment method says what happens. One file per idempotency key, so a second charge would show.
$dir = getenv('FAKE_DIR'); $path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH); $post = $_SERVER['REQUEST_METHOD'] === 'POST';
header('Content-Type: application/json');
function out(int $code, array $a): never { http_response_code($code); echo json_encode($a); exit; }
if (($_SERVER['HTTP_AUTHORIZATION'] ?? '') !== 'Bearer sk_test_fake') out(401, ['error' => ['code' => 'api_key']]);
file_put_contents("$dir/asked.log", $_SERVER['REQUEST_METHOD'] . " $path " . json_encode($_POST) . "\n", FILE_APPEND | LOCK_EX);
if ($post && $path === '/v1/customers') out(200, ['id' => 'cus_' . bin2hex(random_bytes(4)), 'livemode' => is_file("$dir/live")]);
if ($post && $path === '/v1/checkout/sessions') {
    if (isset($_POST['payment_method_types'])) out(400, ['error' => ['type' => 'invalid_request_error', 'message' => 'no longer supported']]);   // as the real one since 2026-09-30
    $id = 'cs_test_' . bin2hex(random_bytes(6)); file_put_contents("$dir/last_session", $id);
    out(200, ['id' => $id, 'url' => "https://checkout.stripe.test/$id", 'livemode' => false]);
}
if (preg_match('#^/v1/checkout/sessions/(cs_test_\w+)$#', $path, $m)) {
    if (is_file("$dir/slowpage")) usleep(400000);
    $card = is_file("$dir/{$m[1]}.card") ? file_get_contents("$dir/{$m[1]}.card") : null;
    out(200, $card === null ? ['id' => $m[1], 'status' => 'open', 'livemode' => false, 'setup_intent' => null]
        : ['id' => $m[1], 'status' => 'complete', 'livemode' => false, 'setup_intent' => ['status' => 'succeeded', 'payment_method' => ['id' => $card, 'card' => ['brand' => 'visa', 'last4' => '4242']]]]);
}
if ($post && preg_match('#^/v1/payment_methods/(\w+)/detach$#', $path)) is_file("$dir/nodetach") ? out(503, []) : out(200, ['livemode' => false]);
if ($post && $path === '/v1/payment_intents') {
    $file = "$dir/pi_" . md5($_SERVER['HTTP_IDEMPOTENCY_KEY'] ?? uniqid()) . '.json';
    if (isset($_POST['payment_method_types'])) out(400, ['error' => ['type' => 'invalid_request_error', 'message' => 'no longer supported']]);
    if (is_file("$dir/broken")) out(400, ['error' => ['type' => 'invalid_request_error', 'message' => 'made up']]);
    if (is_file("$dir/down")) out(503, ['error' => ['type' => 'api_error']]);
    if (!is_file($file)) {
        $of = $_POST['payment_method'];
        $p = ['id' => basename($file, '.json'), 'livemode' => false, 'amount' => (int)$_POST['amount'], 'amount_received' => 0, 'currency' => $_POST['currency'], 'metadata' => $_POST['metadata'], 'customer' => $_POST['customer'], 'status' => 'requires_payment_method'];
        if (str_starts_with($of, 'pm_bank')) $p['last_payment_error'] = ['code' => 'authentication_required'];
        elseif (str_starts_with($of, 'pm_poor')) $p['last_payment_error'] = ['code' => 'card_declined'];
        else { $p['status'] = 'succeeded'; $p['amount_received'] = $p['amount']; }
        file_put_contents($file, json_encode($p));
    }
    $p = json_decode(file_get_contents($file), true);
    if (is_file("$dir/slow")) { sleep(3); }       // it is charged, but the answer comes too late
    $p['status'] === 'succeeded' ? out(200, $p) : out(402, ['error' => ['code' => $p['last_payment_error']['code'], 'payment_intent' => $p]]);
}
if ($path === '/v1/payment_intents') out(200, ['data' => array_values(array_filter(array_map(fn($f) => json_decode(file_get_contents($f), true), glob("$dir/pi_*.json")), fn($p) => $p['customer'] === $_GET['customer']))]);
if ($post && preg_match('#^/v1/payment_intents/(pi_\w+)/cancel$#', $path, $m)) {
    $p = json_decode(file_get_contents("$dir/{$m[1]}.json"), true); $p['status'] = 'canceled'; file_put_contents("$dir/{$m[1]}.json", json_encode($p)); out(200, $p);
}
out(404, ['error' => ['code' => 'no_route']]);
