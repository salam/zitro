<?php
require_once 'db.php';
require_once 'stripe_lib.php';

// Only accept POST requests
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    jsonResponse(false, 'Method not allowed');
}

// Get JSON input
$input = json_decode(file_get_contents('php://input'), true);

if (!$input) {
    // Try form data as fallback
    $input = $_POST;
}

// Validate required fields
$requiredFields = ['fullName', 'email', 'address', 'city', 'state', 'zip', 'country'];

$errors = [];

foreach ($requiredFields as $field) {
    if (!is_string($input[$field] ?? null) || trim($input[$field]) === '') {
        $errors[] = ucfirst(preg_replace('/([A-Z])/', ' $1', $field)) . ' is required';
    } elseif (strlen($input[$field]) > 200) {
        $errors[] = ucfirst(preg_replace('/([A-Z])/', ' $1', $field)) . ' is too long';
    }
}

if (!empty($errors)) {
    jsonResponse(false, implode(', ', $errors));
}

// Validate email
if (!validateEmail($input['email'])) {
    jsonResponse(false, 'Invalid email address');
}

// Which stick: shop pages cached from before the choice send none, and sold only the PLUS2
$device = trim($input['device'] ?? 'plus2');
$deviceLabel = deviceName($device);
if (!$deviceLabel) {
    jsonResponse(false, 'Please choose a stick');
}
if (!deviceAvailable($device)) {
    jsonResponse(false, "The $deviceLabel is not available right now. Please reload the page and choose another stick.");
}

// Check if US order (which should be blocked)
$country = strtoupper(trim($input['country']));
if ($country === 'US') {
    jsonResponse(false, 'We currently don\'t ship to the US. Please check the alternative options on the shop page.');
}

// The prices are the server's. What the browser sends only tells whether the page showed the same total
$productPrice = PRODUCT_PRICE;
$shippingCost = shippingCostFor($country);
if ($shippingCost === null) {
    jsonResponse(false, 'We currently don\'t ship to this country.');
}
$totalCost = $productPrice + $shippingCost;
if (isset($input['totalCost']) && abs(floatval($input['totalCost']) - $totalCost) > 0.005) {
    jsonResponse(false, 'The prices have changed. Please reload the page and order again.');
}

try {
    $db = getDb();
    $connection = connectionKey($_SERVER['REMOTE_ADDR'] ?? '');

    // Limits and insert in one step, so two requests at once can't both slip under a limit: 5 orders per
    // connection in an hour. For the whole shop, 300 unpaid orders in an hour: a flood from many addresses
    // stops there, before it opens payment pages without end. Paid orders never count, so buyers don't fill it
    $db->exec('BEGIN IMMEDIATE');
    $count = $db->prepare("SELECT COUNT(*) FROM orders WHERE remote_addr = ? AND ordered_at > datetime('now', '-1 hour')");
    $count->execute([$connection]);
    $fromHere = (int)$count->fetchColumn();
    $unpaid = (int)$db->query("SELECT COUNT(*) FROM orders WHERE order_status != 'paid'
        AND ordered_at > datetime('now', '-1 hour')")->fetchColumn();
    if ($fromHere >= 5 || $unpaid >= 300) {
        $db->exec('ROLLBACK');
        if ($unpaid >= 300) {
            error_log("Shop: $unpaid unpaid orders in an hour, new orders are refused");
        }
        jsonResponse(false, 'Too many orders right now. Please try again later.');
    }

    // Insert order
    $stmt = $db->prepare("
        INSERT INTO orders (
            full_name, email, address, city, state, zip, country,
            device, product_price, shipping_cost, total_cost, order_status,
            ip_address, user_agent, remote_addr
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ");

    $stmt->execute([
        trim($input['fullName']),
        trim($input['email']),
        trim($input['address']),
        trim($input['city']),
        trim($input['state']),
        trim($input['zip']),
        $country,
        $device,
        $productPrice,
        $shippingCost,
        $totalCost,
        'pending',
        getClientIp(),
        getUserAgent(),
        $connection
    ]);

    $id = $db->lastInsertId();
    $db->exec('COMMIT');

    // The number everybody sees (#47381 for the first order); the database keeps its own id
    $orderId = orderNumber($id);
    $select = $db->prepare("SELECT * FROM orders WHERE id = ?");
    $select->execute([$id]);
    $order = $select->fetch(PDO::FETCH_ASSOC);

    error_log("New order #$orderId: {$order['email']} - $country - \${$totalCost}");

    if (stripeEnabled()) {
        // Pay now, on Stripe's page. The admin hears about the order once it is paid (stripe_lib.php)
        $checkoutUrl = startCheckout($db, $order);
        if ($checkoutUrl === null) {
            $db->prepare("UPDATE orders SET order_status = 'failed' WHERE id = ?")->execute([$id]);
            jsonResponse(false, 'The payment page could not be opened. Nothing was charged. Please try again in a moment.');
        }
        jsonResponse(true, 'Order received! Redirecting to payment...', [
            'orderId' => $orderId,
            'email' => $order['email'],
            'checkoutUrl' => $checkoutUrl
        ]);
    }

    // No Stripe keys on this server: the order is stored and paid for by e-mail
    sendNotificationEmail("New Order #$orderId - $deviceLabel - $" . number_format($totalCost, 2),
        "New order received!\n\n" . orderMailBody($order, 'pending'));

    jsonResponse(true, 'Order received!', [
        'orderId' => $orderId,
        'email' => $order['email']
    ]);

} catch (PDOException $e) {
    error_log("Order submission error: " . $e->getMessage());
    jsonResponse(false, 'Failed to process order. Please try again.');
}
