<?php
// POST https://zitro.spot/api/where.php: where an egg is, from the cells and access points it hears
// (docs/EGG_LOCATION.md). Everything comes in the body, so no place and no key ends up in the server's log.
//   X-Zitro-Egg: <key of this egg>
//   {"cells": [{"mcc":228,"mnc":1,"cell":2650113,"pci":7,"dbm":-89}, {"pci":113,"dbm":-97}, ...],   own cell first
//    "wifi":  [{"mac":"a4:91:b1:00:11:22","dbm":-61,"ch":6}, ...]}
//   -> {"found":true,"lat":47.37178,"lon":8.53879,"radius":35,"from":"wifi","title":"Bahnhofstrasse 42",
//       "street":"Bahnhofstrasse 42","town":"Zürich","credit":[...]}   or {"found":false}
// Errors: 4xx/5xx with {"error": "<code>"}. Nothing about the place is kept.
// Secrets (mail_lib.php): EGG_KEYS (SHA-256 of the keys; empty: nobody gets in), WIFI_LOCATE_URL (empty: no WiFi).
require_once __DIR__ . '/../mail_lib.php';
require_once __DIR__ . '/where_lib.php';
require_once __DIR__ . '/egg_lib.php';

$heard = egg_question('where', 600);
$cells = where_cells($heard['cells'] ?? null);
$wifi = where_wifi($heard['wifi'] ?? null);

$path = getenv('WHERE_CELLS') ?: __DIR__ . '/celldata/cells.db';
$byCells = null;
if ($cells && is_file($path)) {
    $db = new SQLite3($path, SQLITE3_OPEN_READONLY);
    $byCells = where_from_cells($db, $cells);
    $db->close();
}
$place = where_choose(where_from_wifi(zitroSecret('WIFI_LOCATE_URL'), $wifi), $byCells);
if (!$place) egg_reply(200, ['found' => false]);

$address = where_address($place['lat'], $place['lon'], getenv('WHERE_GEO') ?: 'https://api3.geo.admin.ch');
egg_reply(200, [
    'found' => true, 'lat' => round($place['lat'], 5), 'lon' => round($place['lon'], 5), 'radius' => (int)round($place['radius']), 'from' => $place['from'],
    'title' => where_title($address, $place['radius']), 'street' => $address['street'], 'town' => $address['town'],
    'credit' => $place['from'] === 'cells' ? [WHERE_CREDIT_CELLS] : [],
]);
