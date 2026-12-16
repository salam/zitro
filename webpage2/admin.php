<?php
require_once 'db.php';

// Authentication via the server's secrets (no credentials in code): scripts/set_admin_password.php stores the hash
define('ADMIN_USERNAME', zitroSecret('ADMIN_USERNAME') ?: 'admin');
define('ADMIN_PASSWORD_HASH', zitroSecret('ADMIN_PASSWORD_HASH'));

// The login cookie: not for scripts, and not sent along when another site posts to this page
session_set_cookie_params(['httponly' => true, 'samesite' => 'Lax', 'secure' => !empty($_SERVER['HTTPS'])]);
session_start();

// Handle login
if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['login'])) {
    if (ADMIN_PASSWORD_HASH === '') {
        $loginError = 'Admin login is not configured. Run set_admin_password.php on the server.';
    } elseif (hash_equals(ADMIN_USERNAME, (string)$_POST['username'])
        && password_verify((string)$_POST['password'], ADMIN_PASSWORD_HASH)) {
        session_regenerate_id(true);
        $_SESSION['admin_logged_in'] = true;
        header('Location: admin.php');
        exit;
    } else {
        $loginError = 'Invalid credentials';
    }
}

// Handle logout
if (isset($_GET['logout'])) {
    session_destroy();
    header('Location: admin.php');
    exit;
}

// Check authentication
if (!isset($_SESSION['admin_logged_in'])) {
    ?>
    <!DOCTYPE html>
    <html lang="en">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>Admin Login - Zitro</title>
        <style>
            body { font-family: Arial, sans-serif; background: #f5f5f5; padding: 2rem; }
            .login-container { max-width: 400px; margin: 4rem auto; background: white; padding: 2rem; border-radius: 8px; box-shadow: 0 2px 10px rgba(0,0,0,0.1); }
            h1 { margin-top: 0; }
            input { width: 100%; padding: 0.75rem; margin: 0.5rem 0; border: 1px solid #ddd; border-radius: 4px; }
            button { width: 100%; padding: 0.75rem; background: #FF1493; color: white; border: none; border-radius: 4px; cursor: pointer; font-weight: bold; }
            button:hover { background: #ff006e; }
            .error { background: #ffebee; color: #c62828; padding: 0.75rem; border-radius: 4px; margin-bottom: 1rem; }
        </style>
    </head>
    <body>
        <div class="login-container">
            <h1>Zitro Admin</h1>
            <?php if (isset($loginError)): ?>
                <div class="error"><?php echo htmlspecialchars($loginError); ?></div>
            <?php endif; ?>
            <form method="POST">
                <input type="text" name="username" placeholder="Username" required>
                <input type="password" name="password" placeholder="Password" required>
                <button type="submit" name="login">Login</button>
            </form>
        </div>
    </body>
    </html>
    <?php
    exit;
}

// Only forms of this page count
$_SESSION['csrf'] ??= bin2hex(random_bytes(32));

// Mark an order as shipped, or take that back. Only paid orders ship
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (!hash_equals($_SESSION['csrf'], (string)($_POST['csrf'] ?? ''))) {
        http_response_code(403);
        die('This page was open for too long. Please go back, reload it and try again.');
    }
    if (isset($_POST['ship'])) {
        getDb()->prepare("UPDATE orders SET shipped_at = CURRENT_TIMESTAMP
            WHERE id = ? AND order_status = 'paid' AND shipped_at IS NULL")->execute([(int)$_POST['ship']]);
    } elseif (isset($_POST['unship'])) {
        getDb()->prepare("UPDATE orders SET shipped_at = NULL WHERE id = ?")->execute([(int)$_POST['unship']]);
    }
    header('Location: admin.php#orders');
    exit;
}

// Fetch data
try {
    $db = getDb();

    // Get counts
    $newsletterCount = $db->query("SELECT COUNT(*) FROM newsletter_subscriptions")->fetchColumn();
    $downloadsCount = $db->query("SELECT COUNT(*) FROM download_requests")->fetchColumn();
    $ordersCount = $db->query("SELECT COUNT(*) FROM orders")->fetchColumn();
    $toShipCount = (int)$db->query("SELECT COUNT(*) FROM orders WHERE order_status = 'paid' AND shipped_at IS NULL")->fetchColumn();

    // Get recent data
    $newsletters = $db->query("SELECT * FROM newsletter_subscriptions ORDER BY subscribed_at DESC LIMIT 50")->fetchAll(PDO::FETCH_ASSOC);
    $downloads = $db->query("SELECT * FROM download_requests ORDER BY requested_at DESC LIMIT 50")->fetchAll(PDO::FETCH_ASSOC);
    // Orders to ship come first, all of them, then the latest others
    $orders = $db->query("SELECT * FROM orders ORDER BY (order_status = 'paid' AND shipped_at IS NULL) DESC,
        ordered_at DESC, id DESC LIMIT " . ($toShipCount + 50))->fetchAll(PDO::FETCH_ASSOC);
    // Every request whose mail was held (hourly ceiling): all of them, as each one still needs a mail by hand
    $heldDownloads = $db->query("SELECT * FROM download_requests WHERE visitor_mail = 'held' ORDER BY requested_at DESC, id DESC")->fetchAll(PDO::FETCH_ASSOC);

} catch (PDOException $e) {
    die("Database error: " . $e->getMessage());
}
?>
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Admin Dashboard - Zitro</title>
    <style>
        * { box-sizing: border-box; }
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; background: #f5f5f5; padding: 0; margin: 0; }
        .header { background: #1a1a1a; color: white; padding: 1.5rem 2rem; display: flex; justify-content: space-between; align-items: center; }
        .header h1 { margin: 0; }
        .logout-btn { background: #FF1493; color: white; padding: 0.5rem 1.5rem; text-decoration: none; border-radius: 4px; }
        .logout-btn:hover { background: #ff006e; }
        .container { max-width: 1400px; margin: 0 auto; padding: 2rem; }
        .stats { display: grid; grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); gap: 1.5rem; margin-bottom: 2rem; }
        .stat-card { background: white; padding: 1.5rem; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        .stat-card h3 { margin: 0 0 0.5rem 0; color: #666; font-size: 0.875rem; text-transform: uppercase; }
        .stat-card .number { font-size: 2.5rem; font-weight: bold; color: #FF1493; }
        .section { background: white; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); margin-bottom: 2rem; overflow: hidden; }
        .section-header { background: #1a1a1a; color: white; padding: 1rem 1.5rem; font-weight: bold; }
        table { width: 100%; border-collapse: collapse; }
        th, td { text-align: left; padding: 1rem 1.5rem; border-bottom: 1px solid #e0e0e0; }
        th { background: #f9f9f9; font-weight: 600; font-size: 0.875rem; text-transform: uppercase; color: #666; }
        tr:hover { background: #f9f9f9; }
        .empty { padding: 2rem; text-align: center; color: #999; }
        .badge { display: inline-block; padding: 0.25rem 0.75rem; border-radius: 12px; font-size: 0.75rem; font-weight: bold; text-transform: uppercase; }
        .badge-pending { background: #fff3e0; color: #e65100; }
        .badge-mac { background: #e3f2fd; color: #1565c0; }
        .badge-windows { background: #f3e5f5; color: #6a1b9a; }
        .badge-linux { background: #fff8e1; color: #8d6e00; }
        .badge-yes { background: #e8f5e9; color: #2e7d32; }
        .badge-shipped { background: #e3f2fd; color: #1565c0; }
        .ship-btn { background: #FF1493; color: white; border: none; border-radius: 4px; padding: 0.5rem 1rem; font-weight: bold; cursor: pointer; white-space: nowrap; }
        .ship-btn:hover { background: #ff006e; }
        .undo-btn { background: none; border: none; padding: 0; color: #666; text-decoration: underline; cursor: pointer; }
        .table-scroll { overflow-x: auto; }
        .badge-no { background: #ffebee; color: #c62828; }
    </style>
</head>
<body>
    <div class="header">
        <h1>🍋 Zitro Admin Dashboard</h1>
        <a href="?logout" class="logout-btn">Logout</a>
    </div>

    <div class="container">
        <!-- Statistics -->
        <div class="stats">
            <div class="stat-card">
                <h3>Newsletter Subscriptions</h3>
                <div class="number"><?php echo number_format($newsletterCount); ?></div>
            </div>
            <div class="stat-card">
                <h3>Download Requests</h3>
                <div class="number"><?php echo number_format($downloadsCount); ?></div>
            </div>
            <div class="stat-card">
                <h3>To Ship</h3>
                <div class="number" id="toShip"><?php echo $toShipCount; ?></div>
            </div>
            <div class="stat-card">
                <h3>Orders</h3>
                <div class="number"><?php echo number_format($ordersCount); ?></div>
            </div>
        </div>

        <!-- Orders -->
        <div class="section" id="orders">
            <div class="section-header">Orders (<?php echo $ordersCount; ?>), to ship first</div>
            <?php if (empty($orders)): ?>
                <div class="empty">No orders yet</div>
            <?php else: ?>
                <div class="table-scroll"><table>
                    <thead>
                        <tr>
                            <th>ID</th>
                            <th>Name</th>
                            <th>Email</th>
                            <th>Address</th>
                            <th>Stick</th>
                            <th>Total</th>
                            <th>Status</th>
                            <th>Date</th>
                            <th>Shipping</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($orders as $order): ?>
                            <tr>
                                <td>#<?php echo orderNumber($order['id']); ?></td>
                                <td><?php echo htmlspecialchars($order['full_name']); ?></td>
                                <td><?php echo htmlspecialchars($order['email']); ?></td>
                                <td><?php echo htmlspecialchars($order['address']); ?><br><?php echo htmlspecialchars($order['zip'] . ' ' . $order['city']); ?><br><?php echo htmlspecialchars($order['state'] . ', ' . $order['country']); ?></td>
                                <td><?php echo htmlspecialchars(deviceName($order['device'] ?? 'plus2') ?? ($order['device'] ?? '')); ?></td>
                                <td>$<?php echo number_format($order['total_cost'], 2); ?></td>
                                <td><?php if ($order['shipped_at'] !== null): ?><span class="badge badge-shipped">shipped</span><?php else: ?><span class="badge badge-<?php echo $order['order_status'] === 'paid' ? 'yes' : 'pending'; ?>"><?php echo htmlspecialchars($order['order_status']); ?></span><?php endif; ?><?php if (!empty($order['stripe_payment_intent'])): ?> <a href="https://dashboard.stripe.com/payments/<?php echo rawurlencode($order['stripe_payment_intent']); ?>" target="_blank" rel="noopener">Stripe</a><?php endif; ?></td>
                                <td><?php echo date('M j, Y H:i', strtotime($order['ordered_at'])); ?></td>
                                <td>
                                    <?php if ($order['shipped_at'] !== null || $order['order_status'] === 'paid'): ?>
                                        <form method="POST">
                                            <input type="hidden" name="csrf" value="<?php echo $_SESSION['csrf']; ?>">
                                            <?php if ($order['shipped_at'] !== null): ?>
                                                <?php echo date('M j, Y H:i', strtotime($order['shipped_at'])); ?><br>
                                                <button type="submit" class="undo-btn" name="unship" value="<?php echo (int)$order['id']; ?>">Not shipped yet</button>
                                            <?php else: ?>
                                                <button type="submit" class="ship-btn" name="ship" value="<?php echo (int)$order['id']; ?>">Mark as shipped</button>
                                            <?php endif; ?>
                                        </form>
                                    <?php endif; ?>
                                </td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table></div>
            <?php endif; ?>
        </div>

        <!-- Held download mails: every one, not just the latest 50 -->
        <div class="section" id="held">
            <div class="section-header">Held Download Mails, to send by hand (<?php echo count($heldDownloads); ?>)</div>
            <?php if (empty($heldDownloads)): ?>
                <div class="empty">No held download mails</div>
            <?php else: ?>
                <table>
                    <thead>
                        <tr>
                            <th>Email</th>
                            <th>Platform</th>
                            <th>Stick</th>
                            <th>Language</th>
                            <th>Date</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($heldDownloads as $download): ?>
                            <tr>
                                <td><?php echo htmlspecialchars($download['email']); ?></td>
                                <td><?php echo htmlspecialchars($download['platform']); ?></td>
                                <td><?php echo htmlspecialchars(deviceName($download['has_device']) ?? $download['has_device']); ?></td>
                                <td><?php echo htmlspecialchars($download['lang'] ?? ''); ?></td>
                                <td><?php echo date('M j, Y H:i', strtotime($download['requested_at'])); ?></td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            <?php endif; ?>
        </div>

        <!-- Downloads -->
        <div class="section">
            <div class="section-header">Download Requests (<?php echo $downloadsCount; ?>)</div>
            <?php if (empty($downloads)): ?>
                <div class="empty">No download requests yet</div>
            <?php else: ?>
                <table>
                    <thead>
                        <tr>
                            <th>Email</th>
                            <th>Platform</th>
                            <th>Stick</th>
                            <th>Mail</th>
                            <th>Date</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($downloads as $download): ?>
                            <tr>
                                <td><?php echo htmlspecialchars($download['email']); ?></td>
                                <td><span class="badge badge-<?php echo $download['platform']; ?>"><?php echo htmlspecialchars($download['platform']); ?></span></td>
                                <td><span class="badge badge-<?php echo (deviceName($download['has_device']) || $download['has_device'] === 'yes') ? 'yes' : 'no'; ?>"><?php echo htmlspecialchars(deviceName($download['has_device']) ?? $download['has_device']); ?></span></td>
                                <td><?php echo htmlspecialchars($download['visitor_mail'] ?? ''); ?></td>
                                <td><?php echo date('M j, Y H:i', strtotime($download['requested_at'])); ?></td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            <?php endif; ?>
        </div>

        <!-- Newsletter -->
        <div class="section">
            <div class="section-header">Newsletter Subscriptions (<?php echo $newsletterCount; ?>)</div>
            <?php if (empty($newsletters)): ?>
                <div class="empty">No newsletter subscriptions yet</div>
            <?php else: ?>
                <table>
                    <thead>
                        <tr>
                            <th>Email</th>
                            <th>Date</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($newsletters as $newsletter): ?>
                            <tr>
                                <td><?php echo htmlspecialchars($newsletter['email']); ?></td>
                                <td><?php echo date('M j, Y H:i', strtotime($newsletter['subscribed_at'])); ?></td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            <?php endif; ?>
        </div>
    </div>
</body>
</html>
