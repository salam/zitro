<?php
// Stand-in for api.stripe.com in the tests: opens "payment pages" and answers what the test wrote about them.
$dir = getenv('FAKE_DIR');
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);
header('Content-Type: application/json');
if (($_SERVER['HTTP_AUTHORIZATION'] ?? '') !== 'Bearer sk_test_fake') {
    http_response_code(401);
    echo json_encode(['error' => ['message' => 'Invalid API Key provided']]);
    exit;
}
if ($_SERVER['REQUEST_METHOD'] === 'POST' && $path === '/v1/checkout/sessions') {
    if (is_file("$dir/down")) {
        http_response_code(500);
        echo json_encode(['error' => ['message' => 'fake outage']]);
        exit;
    }
    $id = 'cs_test_' . str_pad($_POST['metadata']['order_id'], 12, '0', STR_PAD_LEFT);
    file_put_contents("$dir/$id.request.json", json_encode(
        ['params' => $_POST, 'idempotency' => $_SERVER['HTTP_IDEMPOTENCY_KEY'] ?? null]));
    echo json_encode(['id' => $id, 'url' => "https://checkout.stripe.test/pay/$id", 'payment_status' => 'unpaid']);
    exit;
}
if ($_SERVER['REQUEST_METHOD'] === 'GET' && preg_match('#^/v1/checkout/sessions/(cs_test_\w+)$#', $path, $m)) {
    $file = "$dir/{$m[1]}.json";
    echo is_file($file) ? file_get_contents($file) : json_encode(['id' => $m[1], 'payment_status' => 'unpaid']);
    exit;
}
http_response_code(404);
echo json_encode(['error' => ['message' => 'no such route']]);
