<?php
// What where.php and map.php share: only known eggs get in, only by POST, and only so often a day.
require_once __DIR__ . '/where_lib.php';

function egg_reply(int $status, array $body): never {
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    ini_set('serialize_precision', '-1');
    echo json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

/** The checked question of a known egg; anything else is answered here */
function egg_question(string $kind, int $perDay): array {
    header('Cache-Control: private, no-store');
    header('X-Content-Type-Options: nosniff');
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') egg_reply(405, ['error' => 'method']);
    $egg = where_egg((string)($_SERVER['HTTP_X_ZITRO_EGG'] ?? ''), zitroSecret('EGG_KEYS'));
    if ($egg === null) egg_reply(403, ['error' => 'unknown_egg']);
    $raw = (string)file_get_contents('php://input', false, null, 0, 16385);
    if (strlen($raw) > 16384) egg_reply(413, ['error' => 'too_big']);
    $question = json_decode($raw, true, 8);
    if (!is_array($question)) egg_reply(400, ['error' => 'bad_request']);
    if (!where_count(getenv('WHERE_COUNT_DIR') ?: __DIR__ . '/cache', $egg, $kind, $perDay, time())) egg_reply(429, ['error' => 'too_many']);
    return $question;
}
