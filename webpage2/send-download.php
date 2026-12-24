<?php
require_once 'db.php';

// Installer per stick, a file in https://zitro.spot/downloads/. Since 1.3 one app installs on both sticks.
// null would mean not published yet: the visitor's mail then says it's on its way and that we'll write when it's ready.
// To go back to the old installer for the PLUS2: 'plus2' => 'Install-Zitro-1.1.dmg', 's3' => null.
$INSTALLERS = ['plus2' => 'Install-Zitro-1.4.dmg', 's3' => 'Install-Zitro-1.4.dmg'];
const DOWNLOAD_BASE = 'https://zitro.spot/downloads/';
// Linux has no installer file: this page installs on both sticks from the browser
const LINUX_PAGE = 'https://zitro.spot/install.html';

// Limits, as every request e-mails the address it names. Over the first two, the request is refused.
const MAX_PER_EMAIL_PER_DAY = 3;      // one inbox (normalizedEmail: no +tags, no Gmail dots): no mail bombing
const MAX_PER_IP_PER_HOUR = 10;       // one connection (connectionKey: REMOTE_ADDR, an IPv6 address by its /64)
const MAX_REQUESTS_PER_HOUR = 500;    // the whole site: beyond this, refused, nothing stored or sent
// Over this one nobody is refused: the request is stored and the admin told, but the mail waits to be sent by
// hand, so a flood can't make the site mail hundreds of strangers. The admin hears once an hour about these.
const MAX_AUTO_MAILS_PER_HOUR = 200;
const MAX_HELD_PER_IP_PER_HOUR = 3;   // held requests per connection: one source can't bury the real ones

// Enable CORS for local testing
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');

// Handle preflight requests
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit;
}

// Only accept POST requests
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    jsonResponse(false, 'Method not allowed');
}

/**
 * The mail's text in the page's language: i18n/<lang>.json, section "mail", keyed by the English text.
 * scripts/site_i18n.py collects the text of every mailT call in this file into i18n/en.json; English when there is none.
 */
function mailT($english) {
    global $mailStrings;
    $tr = $mailStrings[$english] ?? '';
    return is_string($tr) && $tr !== '' ? $tr : $english;
}

function loadMailStrings($lang) {
    if (!preg_match('/^[a-z]{2}$/', $lang) || $lang === 'en') {
        return [];
    }
    $path = __DIR__ . '/i18n/' . $lang . '.json';
    if (!is_file($path)) {
        return [];
    }
    $data = json_decode((string) file_get_contents($path), true);
    return (is_array($data) && isset($data['mail']) && is_array($data['mail'])) ? $data['mail'] : [];
}

/**
 * E-mail to the visitor: the download link (for Linux and Windows, the installer page), or that the installer for their stick is on its way.
 * $to has passed filter_var(FILTER_VALIDATE_EMAIL) and goes only into mail()'s recipient, never into a header.
 */
function sendVisitorEmail($to, $stickCode, $platform, $file, $lang) {
    $stick = deviceName($stickCode);
    $lines = [mailT('Hello,'), ''];
    if ($platform === 'linux' || $platform === 'windows') {
        $subject = mailT('Your Zitro installer');
        $lines[] = str_replace('{stick}', $stick, mailT('Thanks for your interest in Zitro! Here is the installer for your {stick}:'));
        $lines[] = LINUX_PAGE . ($lang === 'en' ? '' : "?lang=$lang");
        $lines[] = '';
        $lines[] = $platform === 'windows'
            ? mailT('Open this page on your Windows computer in Chrome or Edge. Plug in your stick with a USB-C data cable and click "Install Zitro". It takes about a minute.')
            : mailT('Open this page on your Linux computer in Chrome, Chromium or Edge. Plug in your stick with a USB-C data cable and click "Install Zitro". It takes about a minute.');
    } elseif ($file !== null) {
        $subject = mailT('Your Zitro installer');
        $lines[] = str_replace('{stick}', $stick, mailT('Thanks for your interest in Zitro! Here is the installer for your {stick}:'));
        $lines[] = DOWNLOAD_BASE . $file;
        $lines[] = '';
        $lines[] = mailT('Open the downloaded file and start "Install Zitro". Plug in your stick with a USB-C data cable and follow the app. It takes about a minute.');
    } else {
        $subject = str_replace('{stick}', $stick, mailT('Zitro for your {stick} is on its way'));
        $lines[] = str_replace('{stick}', $stick, mailT('Thanks for your interest in Zitro! The installer for the {stick} isn\'t ready yet, but it\'s on its way. We\'ll send you an e-mail as soon as it is.'));
    }
    $lines[] = '';
    $lines[] = mailT('All the best,');
    $lines[] = SITE_NAME;

    return sendMail($to, $subject, implode("\r\n", $lines) . "\r\n");
}

// Get JSON input
$input = json_decode(file_get_contents('php://input'), true);

if (!$input) {
    // Try form data as fallback
    $input = $_POST;
}

// Validate inputs
$email = trim((string) ($input['email'] ?? ''));
$platform = trim((string) ($input['platform'] ?? ''));
$hasDevice = trim((string) ($input['hasDevice'] ?? 'unknown'));
// 'plus2' or 's3' from the device question, 'yes' from pages cached before it named the stick
if (!deviceName($hasDevice) && !in_array($hasDevice, ['yes', 'no', 'unknown'], true)) {
    $hasDevice = 'unknown';
}
$deviceLabel = deviceName($hasDevice) ?? ($hasDevice === 'yes' ? 'yes, stick not named' : $hasDevice);
// The installer to send: the StickS3's for 's3', else the PLUS2's (pages from before the question only knew the PLUS2)
$stickCode = $hasDevice === 's3' ? 's3' : 'plus2';
// The page's language (site.js sets <html lang>); pages cached from before send none: English
$lang = strtolower(trim((string) ($input['lang'] ?? 'en')));
if (!preg_match('/^[a-z]{2}$/', $lang) || !is_file(__DIR__ . '/i18n/' . $lang . '.json')) {
    $lang = 'en';
}

if (empty($email)) {
    jsonResponse(false, 'Email is required');
}

// filter_var refuses line breaks, so the address can't add headers; checked again to be sure
// Also only plain addresses: no quoted names, no [IP] domains, nothing the per-inbox count could read differently
if (!validateEmail($email) || preg_match('/[\r\n]/', $email)
    || !preg_match('/^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i', $email)) {
    jsonResponse(false, 'Invalid email address');
}

if (empty($platform) || !in_array($platform, ['mac', 'windows', 'linux'], true)) {
    jsonResponse(false, 'Invalid platform');
}

try {
    $db = getDb();

    // Limits, counted from the stored requests (SQLite's CURRENT_TIMESTAMP and datetime('now') are both UTC).
    // Count and insert in one write transaction, so parallel requests can't all slip under a limit.
    $emailKey = normalizedEmail($email);
    $remoteAddr = connectionKey($_SERVER['REMOTE_ADDR'] ?? '');
    $count = function ($where, $args) use ($db) {
        $stmt = $db->prepare("SELECT COUNT(*) FROM download_requests WHERE $where");
        $stmt->execute($args);
        return (int) $stmt->fetchColumn();
    };
    $db->exec('BEGIN IMMEDIATE');
    if ($count("email_key = ? AND requested_at > datetime('now', '-1 day')", [$emailKey]) >= MAX_PER_EMAIL_PER_DAY
        || $count("remote_addr = ? AND requested_at > datetime('now', '-1 hour')", [$remoteAddr]) >= MAX_PER_IP_PER_HOUR
        || $count("requested_at > datetime('now', '-1 hour')", []) >= MAX_REQUESTS_PER_HOUR) {
        $db->exec('ROLLBACK');
        error_log("Download request refused (too many): $email from $remoteAddr");
        jsonResponse(false, 'Too many requests. Please try again later.', ['code' => 'too_many']);
    }
    $held = $count("visitor_mail IN ('sending', 'sent') AND requested_at > datetime('now', '-1 hour')", [])
        >= MAX_AUTO_MAILS_PER_HOUR;
    if ($held && $count("visitor_mail = 'held' AND remote_addr = ? AND requested_at > datetime('now', '-1 hour')", [$remoteAddr])
            >= MAX_HELD_PER_IP_PER_HOUR) {
        $db->exec('ROLLBACK');
        error_log("Download request refused (too many held): $email from $remoteAddr");
        jsonResponse(false, 'Too many requests. Please try again later.', ['code' => 'too_many']);
    }
    // Held requests: the admin is told about the first one in an hour only
    $firstHeld = $held && $count("visitor_mail = 'held' AND requested_at > datetime('now', '-1 hour')", []) === 0;

    // Insert download request
    $stmt = $db->prepare("
        INSERT INTO download_requests (email, platform, has_device, ip_address, user_agent, email_key, remote_addr, visitor_mail, lang)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ");

    $stmt->execute([
        $email,
        $platform,
        $hasDevice,
        getClientIp(),
        getUserAgent(),
        $emailKey,
        $remoteAddr,
        $held ? 'held' : 'sending',
        $lang
    ]);
    $requestId = $db->lastInsertId();
    $db->exec('COMMIT');

    // Log download request
    error_log("New download request: $email ($platform, device: $hasDevice, lang: $lang)");

    // E-mail the visitor in the page's language
    $file = ($platform === 'linux' || $platform === 'windows') ? basename(LINUX_PAGE) : $INSTALLERS[$stickCode] ?? null;
    $mailStrings = loadMailStrings($lang);
    $sent = false;
    if ($held) {
        error_log("Download e-mail held (hourly ceiling reached), to be sent by hand: $email");
    } else {
        $sent = sendVisitorEmail($email, $stickCode, $platform, $file, $lang);
        if (!$sent) {
            error_log("Failed to send the download e-mail to $email");
        }
        $db->prepare("UPDATE download_requests SET visitor_mail = ? WHERE id = ?")
            ->execute([$sent ? 'sent' : 'failed', $requestId]);
    }

    // Send notification email to admin
    $notificationBody = "New download request!\n\n";
    if ($firstHeld) {
        $notificationBody .= "Over " . MAX_AUTO_MAILS_PER_HOUR . " download mails this hour: from now on, requests are stored"
            . " without a mail to the visitor, and this is the only notification about them this hour."
            . " The admin page lists every one of them under \"Held Download Mails, to send by hand\" (admin.php#held),"
            . " with e-mail, stick and language; please write to them by hand.\n\n";
    }
    $notificationBody .= "Email: $email\n";
    $notificationBody .= "Platform: $platform\n";
    $notificationBody .= "Stick: $deviceLabel\n";
    $notificationBody .= "Language: $lang\n";
    $notificationBody .= "Visitor mail: "
        . ($held ? 'NOT SENT, over ' . MAX_AUTO_MAILS_PER_HOUR . ' an hour, please write by hand'
            : ($sent ? 'sent' : 'FAILED, please write by hand')) . ', '
        . ($file !== null ? "link to $file" : 'no installer yet for this stick, write when it is ready') . "\n";
    $notificationBody .= "IP Address: " . getClientIp() . "\n";
    $notificationBody .= "User Agent: " . getUserAgent() . "\n";

    if (!$held || $firstHeld) {
        sendNotificationEmail(($firstHeld ? 'Download mails held: ' : '') . "New Download Request ($deviceLabel)", $notificationBody);
    }

    if (!$sent && !$held) {
        jsonResponse(false, 'Failed to send the e-mail. Please try again.', ['code' => 'mail_failed']);
    }

    jsonResponse(true, $file !== null ? 'Download link sent to your email!' : 'We will e-mail you when the installer is ready.', [
        'email' => $email,
        'platform' => $platform,
        'ready' => $file !== null
    ]);

} catch (PDOException $e) {
    if (isset($db)) {
        try {
            $db->exec('ROLLBACK');  // when the error came inside the count and insert; else there is nothing to undo
        } catch (PDOException $none) {
        }
    }
    error_log("Download request error: " . $e->getMessage());
    jsonResponse(false, 'Failed to process request. Please try again later.');
}
