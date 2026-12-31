<?php
// Where an egg is, from what its two radios hear: the LTE cells of its modem and the WiFi access points of its
// ESP32. where.php answers the egg, map.php draws the map, tests/where-server checks this.
// Cells: table made by scripts/make_cell_data.py from OpenCelliD (CC BY-SA 4.0). WiFi: a service that speaks the
// protocol of Mozilla's former location service (BeaconDB does). Address: the federal register of buildings.

const WHERE_CREDIT_CELLS = ['text' => 'Cell tower data from OpenCelliD, CC BY-SA 4.0', 'url' => 'https://opencellid.org', 'license' => 'https://creativecommons.org/licenses/by-sa/4.0/'];
const WHERE_NEIGHBOUR_KM = 10;    // A neighbour is only known by its PCI (0 to 503): the cell with that PCI in this reach
const WHERE_CELL_M = 2000;        // The smallest circle for a cell
const WHERE_NEAR_M = 50;          // With a wider circle the address is only "near"
const WHERE_AGENT = 'Zitro/1.0 (+https://zitro.spot)';

// ---------------------------------------------------------------- who asks

/** The hash of a known egg's key, or null. $known: SHA-256 hashes, separated by commas or spaces */
function where_egg(string $key, string $known): ?string {
    if (strlen($key) < 32 || strlen($key) > 128) return null;
    $hash = hash('sha256', $key);
    foreach (preg_split('/[\s,]+/', strtolower($known), -1, PREG_SPLIT_NO_EMPTY) as $one) {
        if (hash_equals($one, $hash)) return $hash;
    }
    return null;
}

/** Counts one question of an egg; false when it had too many today. Only a number is kept, no places */
function where_count(string $dir, string $hash, string $kind, int $most, int $now): bool {
    $day = gmdate('Ymd', $now);
    foreach (glob("$dir/egg-*.count") ?: [] as $old) {
        if (!str_contains($old, "-$day-")) @unlink($old);
    }
    $file = @fopen("$dir/egg-$day-$kind-" . substr($hash, 0, 16) . '.count', 'c+');
    if (!$file) return false;  // Without a counter nobody would notice a run on the paid or borrowed services
    flock($file, LOCK_EX);
    $count = (int)stream_get_contents($file) + 1;
    if ($count <= $most) {
        ftruncate($file, 0);
        rewind($file);
        fwrite($file, (string)$count);
    }
    fclose($file);
    return $count <= $most;
}

// ---------------------------------------------------------------- what the egg heard

function where_int(mixed $v, int $low, int $high): ?int {
    return is_int($v) && $v >= $low && $v <= $high ? $v : null;
}

/** Checked cells, the own one first; the others have a full identity or only a PCI */
function where_cells(mixed $list): array {
    $cells = [];
    foreach (is_array($list) ? array_slice(array_values($list), 0, 16) : [] as $c) {
        if (!is_array($c)) continue;
        $one = [
            'mcc' => where_int($c['mcc'] ?? null, 1, 999), 'mnc' => where_int($c['mnc'] ?? null, 0, 999),
            'cell' => where_int($c['cell'] ?? null, 1, 268435455), 'pci' => where_int($c['pci'] ?? null, 0, 503),
            'dbm' => where_int($c['dbm'] ?? null, -150, -20) ?? -110,
        ];
        $full = $one['mcc'] !== null && $one['mnc'] !== null && $one['cell'] !== null;
        if ($full || ($cells && $one['pci'] !== null)) $cells[] = $one + ['full' => $full];
    }
    return $cells;
}

/**
 * Checked access points, the strongest first. Left out: invented addresses (phones as hotspots change them, bit 2),
 * group addresses, and one more network of a box that is already there (they differ in the last digit).
 */
function where_wifi(mixed $list): array {
    $points = [];
    foreach (is_array($list) ? array_slice(array_values($list), 0, 64) : [] as $w) {
        if (!is_array($w) || !is_string($w['mac'] ?? null)) continue;
        $mac = strtolower(preg_replace('/[^0-9a-fA-F]/', '', $w['mac']));
        if (strlen($mac) !== 12 || hexdec(substr($mac, 0, 2)) & 3 || $mac === '000000000000') continue;
        $points[] = ['mac' => implode(':', str_split($mac, 2)), 'dbm' => where_int($w['dbm'] ?? null, -120, -11) ?? -90, 'ch' => where_int($w['ch'] ?? null, 1, 196)];
    }
    usort($points, fn($a, $b) => $b['dbm'] <=> $a['dbm']);
    $boxes = [];
    foreach ($points as $p) $boxes[substr($p['mac'], 0, 16)] ??= $p;
    return array_slice(array_values($boxes), 0, 20);
}

// ---------------------------------------------------------------- cells

function where_metres(float $lat1, float $lon1, float $lat2, float $lon2): float {
    $a = sin(deg2rad($lat2 - $lat1) / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin(deg2rad($lon2 - $lon1) / 2) ** 2;
    return 12742000 * asin(min(1.0, sqrt($a)));
}

/**
 * The own cell: middle and reach. The middle is that of all cells on its mast (the last 8 bits only tell them apart),
 * those heard more often count more: a cell seen once may lie many kilometres off. Works for an unknown cell of a known
 * mast too. OpenCelliD's reach is mostly a default of 1000 m; with WHERE_CELL_M at least, four of five other cells of
 * the same mast lie inside (Swiss export of 31 December 2026). When an often heard cell lies away from the middle of its
 * mast, the circle reaches to it.
 */
function where_home(SQLite3 $db, array $own): ?array {
    $q = $db->prepare('SELECT sum(lat * max(1, samples)) / sum(max(1, samples)) lat, sum(lon * max(1, samples)) / sum(max(1, samples)) lon,'
        . ' max(reach) reach FROM cells WHERE mcc=:mcc AND mnc=:mnc AND cell BETWEEN :low AND :high');
    foreach ([':mcc' => $own['mcc'], ':mnc' => $own['mnc'], ':low' => $own['cell'] & ~255, ':high' => $own['cell'] | 255] as $k => $v) $q->bindValue($k, $v, SQLITE3_INTEGER);
    $row = $q->execute()->fetchArray(SQLITE3_ASSOC);
    if (!$row || $row['lat'] === null) return null;
    $cell = where_cell($db, $own);
    $away = $cell && $cell['samples'] >= 10 ? where_metres($row['lat'], $row['lon'], $cell['lat'], $cell['lon']) : 0;
    return ['lat' => (float)$row['lat'], 'lon' => (float)$row['lon'], 'radius' => (float)min(35000, max(WHERE_CELL_M, $away, ($cell ?? $row)['reach']))];
}

/**
 * The place from cells alone: the middle of the cells, the stronger the heavier. No triangulation: the modem gives no
 * running times. The radius stays that of the own cell, however many neighbours help: how much they gain has not been
 * measured with a real egg yet.
 */
function where_from_cells(SQLite3 $db, array $cells): ?array {
    $own = $cells[0] ?? null;
    if (!$own || !$own['full']) return null;
    $home = where_home($db, $own);
    if (!$home) return null;
    $known = [[$home, 1.0]];
    foreach (array_slice($cells, 1) as $c) {
        $found = $c['full'] ? where_cell($db, $c) : where_neighbour($db, $own, $home, $c['pci']);
        if ($found && where_metres($home['lat'], $home['lon'], $found['lat'], $found['lon']) < WHERE_NEIGHBOUR_KM * 1000) $known[] = [$found, 10 ** (max(-20, min(0, $c['dbm'] - $own['dbm'])) / 20)];
    }
    $all = array_sum(array_column($known, 1));
    $lat = $lon = 0.0;
    foreach ($known as [$c, $w]) {
        $lat += $c['lat'] * $w / $all;
        $lon += $c['lon'] * $w / $all;
    }
    return ['lat' => $lat, 'lon' => $lon, 'radius' => $home['radius'], 'known' => count($known)];
}

function where_cell(SQLite3 $db, array $c): ?array {
    $q = $db->prepare('SELECT lat, lon, reach, samples FROM cells WHERE mcc=:mcc AND mnc=:mnc AND cell=:cell');
    foreach (['mcc', 'mnc', 'cell'] as $k) $q->bindValue(":$k", $c[$k], SQLITE3_INTEGER);
    return $q->execute()->fetchArray(SQLITE3_ASSOC) ?: null;
}

/** The cell of the same network with this PCI near the own one; null when two could be meant */
function where_neighbour(SQLite3 $db, array $own, array $home, int $pci): ?array {
    $dy = WHERE_NEIGHBOUR_KM / 111.0;
    $dx = $dy / max(0.1, cos(deg2rad($home['lat'])));
    $q = $db->prepare('SELECT lat, lon FROM cells WHERE mcc=:mcc AND mnc=:mnc AND pci=:pci AND lat BETWEEN :s AND :n AND lon BETWEEN :w AND :e');
    foreach ([':mcc' => $own['mcc'], ':mnc' => $own['mnc'], ':pci' => $pci] as $k => $v) $q->bindValue($k, $v, SQLITE3_INTEGER);
    foreach ([':s' => $home['lat'] - $dy, ':n' => $home['lat'] + $dy, ':w' => $home['lon'] - $dx, ':e' => $home['lon'] + $dx] as $k => $v) $q->bindValue($k, $v, SQLITE3_FLOAT);
    $list = [];
    $rows = $q->execute();
    while ($r = $rows->fetchArray(SQLITE3_ASSOC)) $list[] = [where_metres($home['lat'], $home['lon'], $r['lat'], $r['lon']), $r];
    usort($list, fn($a, $b) => $a[0] <=> $b[0]);
    // Two sectors on one mast may share the place; else the second must be clearly farther away
    if (count($list) > 1 && $list[1][0] < 2 * $list[0][0] + 500 && where_metres($list[0][1]['lat'], $list[0][1]['lon'], $list[1][1]['lat'], $list[1][1]['lon']) > 300) return null;
    return $list[0][1] ?? null;
}

// ---------------------------------------------------------------- WiFi

/** Asks the service for the access points. $post: function(url, json): ?array [status, body], for tests */
function where_from_wifi(string $url, array $points, ?callable $post = null): ?array {
    if ($url === '' || count($points) < 2) return null;
    $body = json_encode([
        'considerIp' => false, 'fallbacks' => ['ipf' => false, 'lacf' => false],  // Else we'd get the place of this server
        'wifiAccessPoints' => array_map(fn($p) => array_filter(['macAddress' => $p['mac'], 'signalStrength' => $p['dbm'], 'channel' => $p['ch']], fn($v) => $v !== null), $points),
    ], JSON_UNESCAPED_SLASHES);
    [$status, $answer] = ($post ?? 'where_http')($url, $body) ?? [0, ''];
    $j = $status === 200 ? json_decode($answer, true) : null;
    $lat = $j['location']['lat'] ?? null;
    $lon = $j['location']['lng'] ?? null;
    $radius = $j['accuracy'] ?? null;
    if (!is_numeric($lat) || !is_numeric($lon) || !is_numeric($radius) || abs($lat) > 90 || abs($lon) > 180 || ($lat == 0 && $lon == 0)) return null;
    // A fallback (address on the net, area) is no WiFi place
    if (isset($j['fallback']) || $radius <= 0 || $radius > 2000) return null;
    return ['lat' => (float)$lat, 'lon' => (float)$lon, 'radius' => max(20.0, (float)$radius)];
}

/** [status, body] or null. With $body a POST of JSON, else a GET */
function where_http(string $url, ?string $body = null, int $seconds = 5, int $most = 2000000): ?array {
    $answer = '';
    $c = curl_init($url);
    curl_setopt_array($c, [
        CURLOPT_USERAGENT => WHERE_AGENT, CURLOPT_TIMEOUT => $seconds, CURLOPT_CONNECTTIMEOUT => 3, CURLOPT_ENCODING => '',
        CURLOPT_PROTOCOLS => CURLPROTO_HTTPS | (getenv('WHERE_TEST') ? CURLPROTO_HTTP : 0),
        CURLOPT_WRITEFUNCTION => function ($c, $part) use (&$answer, $most) {
            $answer .= $part;
            return strlen($answer) > $most ? 0 : strlen($part);
        },
    ]);
    if ($body !== null) curl_setopt_array($c, [CURLOPT_POSTFIELDS => $body, CURLOPT_HTTPHEADER => ['Content-Type: application/json']]);
    $ok = curl_exec($c);
    return $ok === false ? null : [(int)curl_getinfo($c, CURLINFO_RESPONSE_CODE), $answer];
}

// ---------------------------------------------------------------- both together

/**
 * WiFi is the more exact one. But a router that moved house would put the egg into another town, so the WiFi place
 * must fit the cell the modem hears.
 */
function where_choose(?array $wifi, ?array $cells): ?array {
    if ($wifi && $cells && where_metres($wifi['lat'], $wifi['lon'], $cells['lat'], $cells['lon']) > 5000 + 2 * $cells['radius'] + $wifi['radius']) $wifi = null;
    if ($wifi && (!$cells || $wifi['radius'] <= $cells['radius'])) return $wifi + ['from' => 'wifi'];
    return $cells ? $cells + ['from' => 'cells'] : null;
}

// ---------------------------------------------------------------- the address

/** ['street' => 'Bahnhofstrasse 43', 'town' => 'Aarau'], each '' when unknown. Switzerland only */
function where_address(float $lat, float $lon, string $base, ?callable $get = null): array {
    $none = ['street' => '', 'town' => ''];
    if ($lat < 45.8 || $lat > 47.9 || $lon < 5.9 || $lon > 10.6) return $none;
    $get ??= 'where_http';
    $ask = function (string $layer, int $tolerance, bool $shape, array $more = []) use ($get, $base, $lat, $lon): array {
        $q = http_build_query(['geometryType' => 'esriGeometryPoint', 'geometry' => sprintf('%.5F,%.5F', $lon, $lat), 'sr' => 4326, 'layers' => "all:$layer", 'tolerance' => $tolerance,
            'mapExtent' => '0,0,0.01,0.01', 'imageDisplay' => '1000,1000,96', 'returnGeometry' => $shape ? 'true' : 'false', 'geometryFormat' => 'geojson', 'lang' => 'de', 'limit' => 50] + $more);
        [$status, $body] = $get("$base/rest/services/api/MapServer/identify?$q") ?? [0, ''];
        return $status === 200 ? (json_decode($body, true)['results'] ?? []) : [];
    };
    // One pixel is about a metre. Start narrow: the service stops at 50 buildings without sorting them
    foreach ([12, 35, 100] as $reach) {
        $best = null;
        foreach ($ask('ch.bfs.gebaeude_wohnungs_register', $reach, true) as $b) {
            $p = $b['properties'] ?? [];
            $street = trim((string)($p['strname_deinr'] ?? ''));
            $at = $b['geometry']['coordinates'] ?? null;
            // Only standing buildings (1004) with a number of their own: "38.1" is a shed or garage
            if ($street === '' || !is_array($at) || ($p['gstat'] ?? 1004) != 1004 || preg_match('/\d[a-z]?\.\d+$/i', $street)) continue;
            $far = where_metres($lat, $lon, (float)$at[1], (float)$at[0]);
            if (!$best || $far < $best[0]) $best = [$far, $street, (string)($p['ggdename'] ?? '')];
        }
        if ($best) return ['street' => $best[1], 'town' => $best[2]];
    }
    // No house around: the municipality. The layer has every year since 1850, the new one comes some time in January
    foreach ([0, 1] as $back) {
        foreach ($ask('ch.swisstopo.swissboundaries3d-gemeinde-flaeche.fill', 0, false, ['timeInstant' => (int)gmdate('Y') - $back]) as $m) {
            $town = (string)($m['properties']['gemname'] ?? '');
            if ($town !== '') return ['street' => '', 'town' => $town];
        }
    }
    return $none;
}

/** The first line for the screen: the street with "nahe" (near) unless the circle is small */
function where_title(array $address, float $radius): string {
    if ($address['street'] === '') return $address['town'];
    return ($radius > WHERE_NEAR_M ? 'nahe ' : '') . $address['street'];
}
