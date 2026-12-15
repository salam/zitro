<?php
// Database configuration
define('DB_PATH', __DIR__ . '/firebird.db');

// Email configuration
define('NOTIFICATION_EMAIL', 'matthias+firebird@sala.ch');
define('FROM_EMAIL', 'noreply@firebird.ai');
define('SITE_NAME', 'Zitro');

/**
 * Initialize SQLite database and create tables if they don't exist
 */
function initDatabase() {
    try {
        $db = new PDO('sqlite:' . DB_PATH);
        $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);

        // Create newsletter subscriptions table
        $db->exec("CREATE TABLE IF NOT EXISTS newsletter_subscriptions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            email TEXT NOT NULL UNIQUE,
            subscribed_at DATETIME DEFAULT CURRENT_TIMESTAMP,
            ip_address TEXT,
            user_agent TEXT
        )");

        // Create download requests table
        $db->exec("CREATE TABLE IF NOT EXISTS download_requests (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            email TEXT NOT NULL,
            platform TEXT NOT NULL,
            has_device TEXT,
            requested_at DATETIME DEFAULT CURRENT_TIMESTAMP,
            ip_address TEXT,
            user_agent TEXT
        )");

        // Create orders table
        $db->exec("CREATE TABLE IF NOT EXISTS orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            full_name TEXT NOT NULL,
            email TEXT NOT NULL,
            address TEXT NOT NULL,
            city TEXT NOT NULL,
            state TEXT NOT NULL,
            zip TEXT NOT NULL,
            country TEXT NOT NULL,
            product_price REAL NOT NULL,
            shipping_cost REAL NOT NULL,
            total_cost REAL NOT NULL,
            order_status TEXT DEFAULT 'pending',
            ordered_at DATETIME DEFAULT CURRENT_TIMESTAMP,
            ip_address TEXT,
            user_agent TEXT
        )");

        // Orders name their stick since the shop sells the StickS3 too; older orders were all PLUS2
        $orderColumns = $db->query("PRAGMA table_info(orders)")->fetchAll(PDO::FETCH_COLUMN, 1);
        if (!in_array('device', $orderColumns, true)) {
            $db->exec("ALTER TABLE orders ADD COLUMN device TEXT DEFAULT 'plus2'");
        }

        // Download requests keep what the limits count: the address as one inbox (normalizedEmail), the connecting
        // address (REMOTE_ADDR, not a header the client sets) and what happened to the visitor's mail
        // (sending, sent, failed, held), and the page's language (lang). Older requests have none and count for nothing.
        $downloadColumns = $db->query("PRAGMA table_info(download_requests)")->fetchAll(PDO::FETCH_COLUMN, 1);
        foreach (['email_key', 'remote_addr', 'visitor_mail', 'lang'] as $column) {
            if (!in_array($column, $downloadColumns, true)) {
                $db->exec("ALTER TABLE download_requests ADD COLUMN $column TEXT");
            }
        }

        // Create indexes for better performance
        $db->exec("CREATE INDEX IF NOT EXISTS idx_downloads_email_key ON download_requests(email_key, requested_at)");
        $db->exec("CREATE INDEX IF NOT EXISTS idx_downloads_remote_addr ON download_requests(remote_addr, requested_at)");
        $db->exec("CREATE INDEX IF NOT EXISTS idx_newsletter_email ON newsletter_subscriptions(email)");
        $db->exec("CREATE INDEX IF NOT EXISTS idx_downloads_email ON download_requests(email)");
        $db->exec("CREATE INDEX IF NOT EXISTS idx_orders_email ON orders(email)");

        return $db;
    } catch (PDOException $e) {
        error_log("Database error: " . $e->getMessage());
        throw $e;
    }
}

/**
 * Get database connection
 */
function getDb() {
    static $db = null;
    if ($db === null) {
        $db = initDatabase();
    }
    return $db;
}

/**
 * Full name of a stick as the website sends it ('plus2', 's3'); null for anything else
 */
function deviceName($code) {
    $names = ['plus2' => 'M5StickC PLUS2', 's3' => 'M5Stack StickS3'];
    return $names[$code] ?? null;
}

/**
 * Sticks the shop can send right now. The yellow PLUS2 is out; shop.html shows it greyed out
 */
function deviceAvailable($code) {
    return in_array($code, ['s3'], true);
}

/**
 * Order number as people see it: the database id plus 47380, so the first order is #47381
 */
function orderNumber($id) {
    return 47380 + (int)$id;
}

/**
 * Validate email address
 */
function validateEmail($email) {
    return filter_var($email, FILTER_VALIDATE_EMAIL) !== false;
}

/**
 * One key per inbox, for counting requests: lowercase, without a +tag, and for Gmail without dots
 * (with or without a +tag, the mail reaches the same person)
 */
function normalizedEmail($email) {
    $email = strtolower(trim($email));
    $at = strrpos($email, '@');
    if ($at === false) {
        return $email;
    }
    $local = substr($email, 0, $at);
    $domain = substr($email, $at + 1);
    $plus = strpos($local, '+');
    if ($plus !== false) {
        $local = substr($local, 0, $plus);
    }
    if ($domain === 'gmail.com' || $domain === 'googlemail.com') {
        $local = str_replace('.', '', $local);
        $domain = 'gmail.com';
    }
    return $local . '@' . $domain;
}

/**
 * The connection a request comes from, for limits: REMOTE_ADDR (no header the client sets), an IPv6 address by
 * its /64 network, as one household or server usually holds a whole /64
 */
function connectionKey($remoteAddr) {
    $packed = filter_var($remoteAddr, FILTER_VALIDATE_IP) !== false ? inet_pton($remoteAddr) : false;
    if ($packed === false) {
        return 'unknown';
    }
    if (strlen($packed) === 16) {
        if (substr($packed, 0, 12) === str_repeat("\0", 10) . "\xff\xff") {
            return inet_ntop(substr($packed, 12));  // IPv4 written as IPv6
        }
        return inet_ntop(substr($packed, 0, 8) . str_repeat("\0", 8)) . '/64';
    }
    return inet_ntop($packed);
}

/**
 * Get client IP address (for display and logs: it trusts headers the client can set, so limits use REMOTE_ADDR)
 */
function getClientIp() {
    if (!empty($_SERVER['HTTP_CLIENT_IP'])) {
        return $_SERVER['HTTP_CLIENT_IP'];
    } elseif (!empty($_SERVER['HTTP_X_FORWARDED_FOR'])) {
        return $_SERVER['HTTP_X_FORWARDED_FOR'];
    } else {
        return $_SERVER['REMOTE_ADDR'] ?? 'unknown';
    }
}

/**
 * Get user agent
 */
function getUserAgent() {
    return $_SERVER['HTTP_USER_AGENT'] ?? 'unknown';
}

/**
 * Send JSON response
 */
function jsonResponse($success, $message, $data = []) {
    header('Content-Type: application/json');
    echo json_encode([
        'success' => $success,
        'message' => $message,
        'data' => $data
    ]);
    exit;
}

/**
 * Send notification email to admin
 */
function sendNotificationEmail($subject, $body) {
    $headers = [
        'From: ' . FROM_EMAIL,
        'Reply-To: ' . FROM_EMAIL,
        'X-Mailer: PHP/' . phpversion(),
        'Content-Type: text/plain; charset=UTF-8'
    ];

    $fullSubject = '[' . SITE_NAME . '] ' . $subject;

    // Add timestamp to body
    $fullBody = "Notification from " . SITE_NAME . "\n";
    $fullBody .= "Time: " . date('Y-m-d H:i:s') . "\n";
    $fullBody .= str_repeat('-', 50) . "\n\n";
    $fullBody .= $body;

    try {
        $result = mail(
            NOTIFICATION_EMAIL,
            $fullSubject,
            $fullBody,
            implode("\r\n", $headers)
        );

        if ($result) {
            error_log("Notification email sent: $subject");
        } else {
            error_log("Failed to send notification email: $subject");
        }

        return $result;
    } catch (Exception $e) {
        error_log("Email error: " . $e->getMessage());
        return false;
    }
}
