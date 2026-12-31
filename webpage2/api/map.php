<?php
// POST https://zitro.spot/api/map.php: the street map around a place from where.php, for the egg's round screen
// (docs/EGG_LOCATION.md).
//   X-Zitro-Egg: <key of this egg>
//   {"lat":47.37178,"lon":8.53879,"radius":35[,"y":196]}      y: how far down the place goes in the picture (default 233)
//   -> a JPEG of 466 x 466 (baseline); X-Metres-Per-Pixel says how large the circle has to be. The place lies at x 233.
// The egg draws the circle, the dot and the address itself. Errors as in where.php; no_map (404): outside Switzerland.
require_once __DIR__ . '/../mail_lib.php';
require_once __DIR__ . '/egg_lib.php';
require_once __DIR__ . '/map_lib.php';

$q = egg_question('map', 600);
foreach (['lat', 'lon', 'radius'] as $k) if (!is_int($q[$k] ?? null) && !is_float($q[$k] ?? null)) egg_reply(400, ['error' => 'bad_request']);
if (!function_exists('imagettftext')) egg_reply(503, ['error' => 'no_gd']);
$frame = map_frame((float)$q['lat'], (float)$q['lon'], (float)$q['radius'], where_int($q['y'] ?? null, 100, 366) ?? 233);
if (!$frame) egg_reply(404, ['error' => 'no_map']);
$tiles = map_load($frame, getenv('WHERE_TILES') ?: MAP_TILES, getenv('WHERE_TILES') ? getenv('WHERE_TILES') . '/relief' : MAP_RELIEF);
if (!$tiles) egg_reply(502, ['error' => 'no_tiles']);
$jpeg = map_draw($frame, $tiles);
header('Content-Type: image/jpeg');
header('Content-Length: ' . strlen($jpeg));
header('X-Metres-Per-Pixel: ' . sprintf('%.4F', $frame['metres']));
header('X-Credit: (c) swisstopo');
echo $jpeg;
