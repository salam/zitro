<?php
// Sending e-mail: through the shop's own mailbox (SMTP with login) when its credentials are on the server,
// else with PHP's mail(). No mail library: one plain SMTP conversation.

/**
 * The server's private folder, outside the web root so no address on the site leads into it: two folders
 * above this one, in .zitro. It holds the secrets, the database and the log (db.php)
 */
function privateDir() {
    return getenv('ZITRO_PRIVATE') ?: dirname(__DIR__, 2) . '/.zitro';
}

/**
 * A secret of this server: from the environment, else from a PHP file outside the web root that returns an
 * array, e.g. ['EMAIL_HOST' => 'mail.example.com', 'EMAIL_USERNAME' => '…', 'EMAIL_PW' => '…',
 * 'STRIPE_SECRET_KEY' => 'sk_…', 'STRIPE_WEBHOOK_SECRET' => 'whsec_…']. Never in this repository.
 * Default place: two folders above this one, in .zitro/secrets.php. '' when not set
 */
function zitroSecret($name) {
    static $fromFile = null;
    $value = getenv($name);
    if ($value !== false && $value !== '') {
        return (string)$value;
    }
    if ($fromFile === null) {
        $file = getenv('ZITRO_SECRETS') ?: privateDir() . '/secrets.php';
        $loaded = is_file($file) ? include $file : [];
        $fromFile = is_array($loaded) ? $loaded : [];
    }
    return trim((string)($fromFile[$name] ?? ''));
}

/** Is the shop's mailbox set up on this server? */
function smtpConfigured() {
    return zitroSecret('EMAIL_HOST') !== '' && zitroSecret('EMAIL_USERNAME') !== '' && zitroSecret('EMAIL_PW') !== '';
}

/**
 * Send one plain-text e-mail from FROM_EMAIL. $to must already be a checked address; line breaks in $to or
 * $subject are taken out, so nobody slips in a header. Returns true when the mail server took the message
 */
function sendMail($to, $subject, $body) {
    $to = str_replace(["\r", "\n"], '', $to);
    $subject = str_replace(["\r", "\n"], ' ', $subject);
    $body = preg_replace("/\r\n|\r|\n/", "\r\n", $body);
    $headers = [
        'From: ' . SITE_NAME . ' <' . FROM_EMAIL . '>',
        'Reply-To: ' . FROM_EMAIL,
        'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=UTF-8',
        'Content-Transfer-Encoding: base64',
    ];
    $encodedSubject = mb_encode_mimeheader($subject, 'UTF-8', 'B', "\r\n");
    $encodedBody = chunk_split(base64_encode($body), 76, "\r\n");

    if (!smtpConfigured()) {
        return mail($to, $encodedSubject, $encodedBody, implode("\r\n", $headers));
    }

    $domain = substr(strrchr(FROM_EMAIL, '@'), 1);
    $message = implode("\r\n", array_merge($headers, [
        'To: ' . $to,
        'Subject: ' . $encodedSubject,
        'Date: ' . date('r'),
        'Message-ID: <' . bin2hex(random_bytes(16)) . '@' . $domain . '>',
    ])) . "\r\n\r\n" . $encodedBody;
    $error = smtpDeliver(FROM_EMAIL, $to, $message);
    if ($error !== null) {
        error_log("SMTP: $error");
        return false;
    }
    return true;
}

/**
 * Hand a finished message to the mail server named in EMAIL_HOST ("host" or "host:port"; port 465 speaks TLS
 * from the start, any other port starts plain and switches with STARTTLS). Returns null, or what went wrong
 */
function smtpDeliver($from, $to, $message, $loginOnly = false) {
    $host = zitroSecret('EMAIL_HOST');
    $port = 465;
    if (preg_match('/^(.+):(\d+)$/', $host, $m)) {
        [$host, $port] = [$m[1], (int)$m[2]];
    }
    $socket = @stream_socket_client(($port === 465 ? 'ssl://' : 'tcp://') . "$host:$port", $errno, $errstr, 15);
    if (!$socket) {
        return "can't reach $host:$port ($errstr)";
    }
    stream_set_timeout($socket, 20);

    // One command, and the server's whole answer ("250-…" lines go on, "250 …" is the last)
    $say = function ($command, $expect) use ($socket) {
        if ($command !== null) {
            fwrite($socket, $command . "\r\n");
        }
        $answer = '';
        do {
            $line = fgets($socket, 1024);
            if ($line === false) {
                return 'no answer from the mail server';
            }
            $answer .= $line;
        } while (isset($line[3]) && $line[3] === '-');
        return (int)substr($answer, 0, 3) === $expect ? null : 'mail server said: ' . trim($answer);
    };
    $name = gethostname() ?: 'localhost';
    $steps = [[null, 220], ["EHLO $name", 250]];
    if ($port !== 465) {
        $steps[] = ['STARTTLS', 220];
    }
    foreach ($steps as [$command, $expect]) {
        if (($error = $say($command, $expect)) !== null) {
            fclose($socket);
            return $error;
        }
        if ($command === 'STARTTLS') {
            if (!@stream_socket_enable_crypto($socket, true, STREAM_CRYPTO_METHOD_TLS_CLIENT)) {
                fclose($socket);
                return 'no TLS with the mail server';
            }
            if (($error = $say("EHLO $name", 250)) !== null) {
                fclose($socket);
                return $error;
            }
        }
    }
    $steps = [
        ['AUTH LOGIN', 334],
        [base64_encode(zitroSecret('EMAIL_USERNAME')), 334],
        [base64_encode(zitroSecret('EMAIL_PW')), 235],
    ];
    if (!$loginOnly) {
        // A line that is only a dot would end the message early: such lines get a second dot
        $steps = array_merge($steps, [
            ["MAIL FROM:<$from>", 250],
            ["RCPT TO:<$to>", 250],
            ['DATA', 354],
            [preg_replace('/^\./m', '..', $message) . "\r\n.", 250],
        ]);
    }
    foreach ($steps as $i => [$command, $expect]) {
        if (($error = $say($command, $expect)) !== null) {
            fclose($socket);
            // Never the password, not even encoded, in a log
            return $i === 2 ? 'the mail server refused the login' : $error;
        }
    }
    $say('QUIT', 221);
    fclose($socket);
    return null;
}
