<?php
require __DIR__ . '/../../webpage2/api/where_lib.php';
require __DIR__ . '/../../webpage2/api/map_lib.php';
$bad = 0;
function check(bool $ok, string $what): void { global $bad; if (!$ok) { $bad++; echo "FAIL $what\n"; } }

// Who asks
$key = str_repeat('k', 40);
check(where_egg($key, 'x, ' . strtoupper(hash('sha256', $key))) === hash('sha256', $key), 'known key');
check(where_egg($key, '') === null && where_egg('', hash('sha256', '')) === null && where_egg('short', hash('sha256', 'short')) === null, 'no key, no entry');
$dir = $argv[1] . '/lib-count'; mkdir($dir);
check(where_count($dir, 'aa', 'where', 2, 1e9) && where_count($dir, 'aa', 'where', 2, 1e9) && !where_count($dir, 'aa', 'where', 2, 1e9), 'two a day');
check(where_count($dir, 'aa', 'map', 2, 1e9) && where_count($dir, 'bb', 'where', 2, 1e9) && where_count($dir, 'aa', 'where', 2, 1e9 + 86400), 'counted apart');
check(count(glob("$dir/*")) === 1, 'yesterday is gone');
check(!where_count("$dir/none", 'aa', 'where', 2, 1e9), 'no counter, no answer');

// What comes in
$own = ['mcc' => 228, 'mnc' => 1, 'cell' => 256001, 'pci' => 7, 'dbm' => -80];
check(where_cells([['pci' => 5]]) === [] && where_cells('x') === [] && where_cells([['mcc' => '228'] + $own]) === [], 'the own cell must be complete');
check(count(where_cells([$own, ['pci' => 113, 'dbm' => -90], ['pci' => 900], 7])) === 2, 'neighbours by PCI');
$wifi = where_wifi([['mac' => 'A4-91-B1-00-11-22', 'dbm' => -70, 'ch' => 6], ['mac' => 'a4:91:b1:00:11:23', 'dbm' => -60], ['mac' => 'a6:91:b1:00:11:22'], ['mac' => '01:00:5e:00:00:01'], ['mac' => 'x'], ['mac' => '00:11:22:33:44:55']]);
check(array_column($wifi, 'mac') === ['a4:91:b1:00:11:23', '00:11:22:33:44:55'], 'one per box, no invented addresses: ' . json_encode($wifi));

// Cells
$db = new SQLite3($argv[1] . '/cells.db', SQLITE3_OPEN_READONLY);
$ask = fn(array ...$c) => where_from_cells($db, where_cells($c));
$p = $ask($own); check($p['lat'] === 47.39 && $p['radius'] == 2000 && $p['known'] === 1, 'own cell');
$p = $ask($own, ['pci' => 113, 'dbm' => -80]); check(abs($p['lat'] - 47.393) < 1e-6 && $p['radius'] == 2000 && $p['known'] === 2, 'an equally strong neighbour pulls half way');
$p = $ask($own, ['pci' => 113, 'dbm' => -100]); check($p['lat'] > 47.39 && $p['lat'] < 47.391, 'a weak one hardly');
check($ask($own, ['pci' => 200, 'dbm' => -80])['known'] === 1, 'a PCI that fits twice counts for nothing');
check($ask(['cell' => 512001, 'mnc' => 2] + $own)['lat'] === 46.0, 'networks are kept apart');
$p = $ask(['cell' => 256003] + $own); check($p && $p['lat'] === 47.39 && $p['radius'] == 2000, 'unknown sector of a known mast');
$p = $ask(['cell' => 1280001] + $own); check(abs($p['lat'] - 47.404) < 1e-6 && $p['radius'] == 2000, 'the often heard cells of the mast decide');
$p = $ask(['cell' => 1280002] + $own); check(abs($p['lat'] - 47.404) < 1e-6 && $p['radius'] == 5000, 'a known wide reach stays');
$p = $ask(['cell' => 1536001] + $own); check(abs($p['lat'] - 47.45) < 1e-6 && abs($p['radius'] - 5560) < 10, 'cells of one mast that disagree widen the circle');
check($ask(['cell' => 99999] + $own) === null, 'unknown cell');
check($ask(['cell' => 1024001] + $own)['radius'] == 2000, 'a cell seen once');

// WiFi
$two = where_wifi([['mac' => '00:11:22:33:44:55', 'dbm' => -50, 'ch' => 6], ['mac' => '10:11:22:33:44:55', 'dbm' => -60]]);
$sent = null; $say = function (array $j, int $status = 200) use (&$sent) { return function ($url, $body) use ($j, $status, &$sent) { $sent = json_decode($body, true); return [$status, json_encode($j)]; }; };
$ok = ['location' => ['lat' => 47.391, 'lng' => 8.046], 'accuracy' => 12.5];
$p = where_from_wifi('u', $two, $say($ok)); check($p == ['lat' => 47.391, 'lon' => 8.046, 'radius' => 20.0], 'WiFi place');
check($sent['considerIp'] === false && $sent['fallbacks']['ipf'] === false && $sent['wifiAccessPoints'] === [['macAddress' => '00:11:22:33:44:55', 'signalStrength' => -50, 'channel' => 6], ['macAddress' => '10:11:22:33:44:55', 'signalStrength' => -60]], 'what is asked');
check(where_from_wifi('u', $two, $say($ok + ['fallback' => 'ipf'])) === null && where_from_wifi('u', $two, $say(['accuracy' => 25000] + $ok)) === null, 'never the place of the server');
check(where_from_wifi('u', $two, $say(['error' => []], 404)) === null && where_from_wifi('u', $two, fn() => null) === null && where_from_wifi('', $two) === null, 'service silent, unknown or off');
$sent = null; check(where_from_wifi('u', [$two[0]], $say($ok)) === null && $sent === null, 'one access point is not enough and is not sent');

// Both
$w = ['lat' => 47.391, 'lon' => 8.046, 'radius' => 20.0]; $c = ['lat' => 47.39, 'lon' => 8.045, 'radius' => 600.0, 'known' => 1];
check(where_choose($w, $c)['from'] === 'wifi' && where_choose(null, $c)['from'] === 'cells' && where_choose($w, null)['from'] === 'wifi' && where_choose(null, null) === null, 'WiFi first');
check(where_choose(['lat' => 46.2] + $w, $c)['from'] === 'cells', 'a router that moved house');
check(where_choose(['radius' => 900.0] + $w, $c)['from'] === 'cells', 'the smaller circle');
check(where_title(['street' => 'Dorfstrasse 1', 'town' => 'Aarau'], 30) === 'Dorfstrasse 1' && where_title(['street' => 'Dorfstrasse 1', 'town' => 'Aarau'], 51) === 'nahe Dorfstrasse 1' && where_title(['street' => '', 'town' => 'Aarau'], 51) === 'Aarau', 'title');
check(where_address(52.5, 13.4, 'x', fn() => check(false, 'abroad asks nobody')) === ['street' => '', 'town' => ''], 'abroad');

// Map
$f = map_frame(47.39, 8.045, 118, 196); check($f['z'] === 14 && abs($f['metres'] - 1) < 1e-9, 'one metre per pixel');
check(map_frame(52.5, 13.4, 100, 233) === null, 'no map of Berlin');
foreach ([40, 300, 2000, 9000, 1e9] as $r) check(count(map_tiles(map_frame(47.39, 8.045, $r, 196))) <= 9, "few tiles at $r m");
foreach (["\x1a", "\x1a\x7f", "\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff", random_bytes(300)] as $junk) check(strlen(map_draw($f, ['8557/5722' => $junk])) > 1000, 'broken tile: an empty map, no crash');
echo $bad ? "$bad failed\n" : "lib: ok\n";
exit($bad ? 1 : 0);
