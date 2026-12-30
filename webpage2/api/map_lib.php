<?php
// Draws a quiet street map for the egg's round screen (466 px) from swisstopo's vector tiles: water, woods, houses,
// streets with their names. swisstopo's finished pictures are too busy at that size. Needs PHP's gd.

const MAP_SIZE = 466;
const MAP_STREET_PX = 20;         // The screen has about 325 dots per inch: smaller names can't be read
const MAP_PLACE_PX = 23;
const MAP_FINE = 2;               // Drawn twice as large and shrunk: gd's thick lines have no smooth edges
const MAP_TILES = 'https://vectortiles.geo.admin.ch/tiles/ch.swisstopo.base.vt/v1.0.0';
const MAP_LAYERS = ['landcover', 'landuse', 'park', 'water', 'waterway', 'building', 'transportation', 'transportation_name', 'place'];
const MAP_BOUNDS = [45.7, 5.8, 47.95, 10.65];   // Farther out the tiles have holes

/** Where the picture lies: zoom, metres per pixel, and the corner in tiles. $y: where the middle goes, from the top */
function map_frame(float $lat, float $lon, float $radius, int $y): ?array {
    if ($lat < MAP_BOUNDS[0] || $lon < MAP_BOUNDS[1] || $lat > MAP_BOUNDS[2] || $lon > MAP_BOUNDS[3]) return null;
    $metres = max(40.0, min(20000.0, $radius)) / 118;       // The circle fills about half the screen
    $round = 40075016.686 * cos(deg2rad($lat));
    $z = max(6, min(14, (int)floor(log($round / (MAP_SIZE * $metres), 2)) + 1));
    $n = 2 ** $z;
    $scale = $round / $n / $metres;                          // Pixels per tile
    $x0 = ($lon + 180) / 360 * $n - MAP_SIZE / 2 / $scale;
    $y0 = (1 - asinh(tan(deg2rad($lat))) / M_PI) / 2 * $n - $y / $scale;
    return ['z' => $z, 'metres' => $metres, 'scale' => $scale, 'x0' => $x0, 'y0' => $y0];
}

/** The tiles of a frame: [[x, y], ...] */
function map_tiles(array $f): array {
    $list = [];
    $side = MAP_SIZE / $f['scale'];
    for ($y = (int)floor($f['y0']); $y <= (int)floor($f['y0'] + $side); $y++) {
        for ($x = (int)floor($f['x0']); $x <= (int)floor($f['x0'] + $side); $x++) $list[] = [$x, $y];
    }
    return $list;
}

/** Loads the tiles side by side: ["x/y" => bytes]. A missing one leaves a gap */
function map_load(array $f, string $base): array {
    $multi = curl_multi_init();
    $all = [];
    foreach (map_tiles($f) as [$x, $y]) {
        $c = curl_init("$base/{$f['z']}/$x/$y.pbf");
        curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_ENCODING => '', CURLOPT_TIMEOUT => 8, CURLOPT_CONNECTTIMEOUT => 3, CURLOPT_USERAGENT => WHERE_AGENT]);
        curl_multi_add_handle($multi, $c);
        $all["$x/$y"] = $c;
    }
    do {
        $state = curl_multi_exec($multi, $running);
        if ($running) curl_multi_select($multi, 1);
    } while ($running && $state === CURLM_OK);
    $tiles = [];
    foreach ($all as $at => $c) {
        $bytes = (string)curl_multi_getcontent($c);
        if (curl_getinfo($c, CURLINFO_RESPONSE_CODE) === 200 && $bytes !== '' && strlen($bytes) < 8000000) $tiles[$at] = $bytes;
        curl_multi_remove_handle($multi, $c);
    }
    return $tiles;
}

// ---------------------------------------------------------------- reading a tile (Mapbox Vector Tile 2.1)

function pbf_varint(string $s, int &$i): int {
    $v = $shift = 0;
    do {
        if (!isset($s[$i]) || $shift > 63) throw new UnexpectedValueException('tile');
        $b = ord($s[$i++]);
        $v |= ($b & 127) << $shift;
        $shift += 7;
    } while ($b & 128);
    return $v;
}

/** Fields of a message: yields number => value (int, or bytes for lengths and fixed numbers) */
function pbf_fields(string $s): Generator {
    $i = 0;
    $end = strlen($s);
    while ($i < $end) {
        $key = pbf_varint($s, $i);
        $size = match ($key & 7) { 0 => null, 1 => 8, 5 => 4, 2 => pbf_varint($s, $i), default => throw new UnexpectedValueException('tile') };
        if ($size === null) {
            yield $key >> 3 => pbf_varint($s, $i);
        } else {
            if ($size < 0 || $i + $size > $end) throw new UnexpectedValueException('tile');
            yield $key >> 3 => substr($s, $i, $size);
            $i += $size;
        }
    }
}

function pbf_packed(string $s): array {
    $list = [];
    for ($i = 0, $end = strlen($s); $i < $end;) $list[] = pbf_varint($s, $i);
    return $list;
}

/** The layers of a tile still packed: name => bytes */
function mvt_layers(string $tile): array {
    $layers = [];
    foreach (pbf_fields($tile) as $n => $layer) {
        if ($n !== 3) continue;
        foreach (pbf_fields($layer) as $k => $v) {
            if ($k === 1) {
                if (in_array($v, MAP_LAYERS, true)) $layers[$v] = $layer;
                break;
            }
        }
    }
    return $layers;
}

/** Features of a layer: yields [type (1 point, 2 line, 3 area), attributes, paths in parts of the tile] */
function mvt_features(string $layer): Generator {
    $keys = $values = $features = [];
    $extent = 4096;
    foreach (pbf_fields($layer) as $n => $v) {
        if ($n === 2) $features[] = $v;
        elseif ($n === 3) $keys[] = $v;
        elseif ($n === 4) foreach (pbf_fields($v) as $kind => $x) $values[] = $kind === 1 || is_int($x) ? $x : null;
        elseif ($n === 5) $extent = max(1, $v);
    }
    foreach ($features as $f) {
        $type = 0;
        $tags = $shape = '';
        foreach (pbf_fields($f) as $n => $v) {
            if ($n === 2) $tags = $v;
            elseif ($n === 3) $type = $v;
            elseif ($n === 4) $shape = $v;
        }
        $tags = pbf_packed($tags);
        $about = [];
        for ($i = 0; $i + 1 < count($tags); $i += 2) $about[$keys[$tags[$i]] ?? ''] = $values[$tags[$i + 1]] ?? null;
        yield [$type, $about, mvt_paths(pbf_packed($shape), $extent)];
    }
}

function mvt_paths(array $c, int $extent): array {
    $paths = [];
    $x = $y = 0;
    for ($i = 0, $end = count($c); $i < $end;) {
        $what = $c[$i] & 7;
        $times = $c[$i++] >> 3;
        if ($what === 7) continue;
        for (; $times > 0 && $i + 1 < $end; $times--) {
            $x += ($c[$i] >> 1) ^ -($c[$i] & 1);
            $y += ($c[$i + 1] >> 1) ^ -($c[$i + 1] & 1);
            $i += 2;
            if ($what === 1) $paths[] = [];
            $paths[count($paths) - 1][] = [$x / $extent, $y / $extent];
        }
    }
    return $paths;
}

// ---------------------------------------------------------------- drawing

/** Width in metres and the least width in pixels per kind of street, small ones first; null: not drawn */
function map_street(array $a): ?array {
    return match ($a['class'] ?? '') {
        'motorway' => [5, 14, 4.0, 'motorway'], 'trunk' => [4, 11, 3.5, 'motorway'], 'primary' => [3, 10, 3.0, 'main'],
        'secondary' => [3, 9, 2.6, 'main'], 'tertiary' => [2, 8, 2.0, 'street'], 'minor', 'minor_road', 'street', 'residential' => [2, 6, 1.3, 'street'],
        'service', 'pedestrian', 'busway' => [1, 4, 0.8, 'street'], 'path', 'track', 'footway' => [0, 1.5, 0.5, 'path'],
        'rail', 'transit' => [1, 2, 0.8, 'rail'], default => null,
    };
}

/** The finished picture as JPEG */
function map_draw(array $f, array $tiles, string $font): string {
    $k = MAP_FINE;
    $size = MAP_SIZE * $k;
    $im = imagecreatetruecolor($size, $size);
    $c = [];
    foreach (['land' => [244, 242, 236], 'wood' => [205, 226, 196], 'green' => [222, 235, 210], 'water' => [160, 205, 235], 'house' => [222, 216, 206], 'street' => [255, 255, 255],
        'main' => [255, 226, 150], 'motorway' => [250, 190, 110], 'edge' => [205, 200, 190], 'path' => [214, 206, 192], 'rail' => [165, 165, 172], 'ink' => [60, 62, 70], 'halo' => [255, 255, 255]] as $n => $rgb) $c[$n] = imagecolorallocate($im, ...$rgb);
    imagefilledrectangle($im, 0, 0, $size, $size, $c['land']);

    $layers = [];
    foreach ($tiles as $at => $bytes) {
        [$tx, $ty] = array_map('intval', explode('/', $at));
        try {
            foreach (mvt_layers($bytes) as $name => $l) $layers[$name][] = [$tx, $ty, $l];
        } catch (UnexpectedValueException) {
        }
    }
    unset($tiles);
    $each = function (string $name) use ($layers, $f, $k, $size): Generator {
        foreach ($layers[$name] ?? [] as [$tx, $ty, $layer]) {
            try {
                foreach (mvt_features($layer) as [$type, $about, $paths]) {
                    $out = [];
                    $l = $t = INF;
                    $r = $b = -INF;
                    foreach ($paths as $p) {
                        $q = [];
                        foreach ($p as [$x, $y]) {
                            $x = ($tx + $x - $f['x0']) * $f['scale'] * $k;
                            $y = ($ty + $y - $f['y0']) * $f['scale'] * $k;
                            $q[] = [$x, $y];
                            $l = min($l, $x); $r = max($r, $x); $t = min($t, $y); $b = max($b, $y);
                        }
                        $out[] = $q;
                    }
                    if ($r >= -40 && $l <= $size + 40 && $b >= -40 && $t <= $size + 40) yield [$type, $about, $out];
                }
            } catch (UnexpectedValueException) {
            }
        }
    };

    foreach (['landcover', 'landuse', 'park', 'water', 'building'] as $name) {
        if ($name === 'building' && $f['metres'] > 5) continue;
        foreach ($each($name) as [$type, $about, $paths]) {
            $class = $about['class'] ?? '';
            $colour = match (true) {
                $type !== 3 => null, $name === 'water' => $c['water'], $name === 'building' => $c['house'], in_array($class, ['wood', 'forest'], true) => $c['wood'],
                $name === 'park' => null, in_array($class, ['grass', 'park', 'cemetery', 'pitch', 'garden', 'vineyard', 'orchard', 'stadium', 'golf', 'zoo', 'campsite', 'allotments'], true) => $c['green'], default => null,
            };
            if ($colour !== null) map_area($im, $paths, $colour);
        }
    }
    foreach ($each('waterway') as [$type, , $paths]) if ($type === 2) foreach ($paths as $p) map_line($im, $p, max(1.2, 4 / $f['metres']) * $k, $c['water']);

    $streets = [];
    foreach ($each('transportation') as [$type, $about, $paths]) {
        $s = $type === 2 && ($about['brunnel'] ?? '') !== 'tunnel' ? map_street($about) : null;
        if (!$s || ($s[0] === 0 && $f['metres'] > 2) || ($s[0] === 1 && $s[3] === 'street' && $f['metres'] > 5) || ($s[0] === 2 && $f['metres'] > 25)) continue;
        $streets[$s[0]][] = [max($s[2], $s[1] / $f['metres']) * $k, $s[3], $paths];
    }
    ksort($streets);
    foreach ([true, false] as $edge) {
        foreach ($streets as $group) {
            foreach ($group as [$w, $kind, $paths]) {
                if ($edge && ($kind === 'path' || $kind === 'rail')) continue;
                foreach ($paths as $p) map_line($im, $p, $edge ? $w + 2 * $k : $w, $edge ? $c['edge'] : $c[$kind]);
            }
        }
    }

    // Names last, on the smooth picture
    $done = imagecreatetruecolor(MAP_SIZE, MAP_SIZE);
    imagecopyresampled($done, $im, 0, 0, 0, 0, MAP_SIZE, MAP_SIZE, $size, $size);
    $taken = [];
    $names = [];
    foreach ($each('place') as [$type, $about, $paths]) {
        if ($type === 1 && isset($paths[0][0]) && $f['metres'] > 2.5) $names[] = [(int)($about['rank'] ?? 50) - 1000, (string)($about['name:latin'] ?? $about['name'] ?? ''), $paths[0], MAP_PLACE_PX];
    }
    if ($f['metres'] < 12) {
        foreach ($each('transportation_name') as [$type, $about, $paths]) {
            if ($type !== 2) continue;
            $order = -(map_street($about)[0] ?? 0) * 100;
            foreach ($paths as $p) $names[] = [$order, (string)($about['name:latin'] ?? $about['name'] ?? ''), $p, MAP_STREET_PX];
        }
    }
    map_names($done, $names, $font, $taken);
    ob_start();
    imagejpeg($done, null, 82);
    return (string)ob_get_clean();
}

/** One area with its holes: all rings on one string, so that gd's even-odd filling leaves the holes open */
function map_area(GdImage $im, array $rings, int $colour): void {
    $outer = [];
    $sign = 0;
    $flush = function () use (&$outer, $im, $colour) {
        if (count($outer) >= 6) imagefilledpolygon($im, $outer, $colour);
        $outer = [];
    };
    foreach ($rings as $ring) {
        if (count($ring) < 3) continue;
        $area = 0.0;
        for ($i = 0, $n = count($ring); $i < $n; $i++) {
            [$x1, $y1] = $ring[$i];
            [$x2, $y2] = $ring[($i + 1) % $n];
            $area += $x1 * $y2 - $x2 * $y1;
        }
        if ($area > 0 || !$outer) $flush();                 // Turning right: a new area; turning left: a hole in it
        $first = $outer ? [$outer[0], $outer[1]] : null;
        foreach ([...$ring, $ring[0]] as [$x, $y]) array_push($outer, (int)round($x), (int)round($y));
        if ($first) array_push($outer, ...$first);
    }
    $flush();
}

function map_line(GdImage $im, array $p, float $w, int $colour): void {
    imagesetthickness($im, max(1, (int)round($w)));
    for ($i = 1; $i < count($p); $i++) {
        [$x1, $y1] = $p[$i - 1];
        [$x2, $y2] = $p[$i];
        // gd counts the thickness of a slanted line across or along an axis: draw the real rectangle instead
        $l = hypot($x2 - $x1, $y2 - $y1);
        if ($l < 0.01) continue;
        if ($w < 2.5) {
            imageline($im, (int)round($x1), (int)round($y1), (int)round($x2), (int)round($y2), $colour);
            continue;
        }
        $dx = -($y2 - $y1) / $l * $w / 2;
        $dy = ($x2 - $x1) / $l * $w / 2;
        imagesetthickness($im, 1);
        imagefilledpolygon($im, array_map(fn($v) => (int)round($v), [$x1 + $dx, $y1 + $dy, $x2 + $dx, $y2 + $dy, $x2 - $dx, $y2 - $dy, $x1 - $dx, $y1 - $dy]), $colour);
        imagefilledellipse($im, (int)round($x2), (int)round($y2), (int)round($w), (int)round($w), $colour);
        if ($i === 1) imagefilledellipse($im, (int)round($x1), (int)round($y1), (int)round($w), (int)round($w), $colour);
    }
    imagesetthickness($im, 1);
}

/** Writes each name once, along its longest straight piece, and never over another one */
function map_names(GdImage $im, array $names, string $font, array &$taken): void {
    $ink = imagecolorallocate($im, 60, 62, 70);
    $halo = imagecolorallocatealpha($im, 255, 255, 255, 30);
    $spots = [];
    foreach ($names as [$order, $name, $path, $px]) {
        if ($name === '' || mb_strlen($name) > 40) continue;
        $box = imagettfbbox($px * 0.75, 0, $font, $name);
        $wide = $box[2] - $box[0];
        if (count($path) === 1) {
            $spots[] = [$order, $name, $path[0][0] / MAP_FINE, $path[0][1] / MAP_FINE, 0.0, $wide, $px];
            continue;
        }
        // Two points of the street, the name's width apart, between which it hardly bends
        $best = null;
        $n = count($path);
        for ($i = 0; $i < $n - 1; $i++) {
            $along = 0.0;
            for ($j = $i + 1; $j < $n; $j++) {
                $along += hypot($path[$j][0] - $path[$j - 1][0], $path[$j][1] - $path[$j - 1][1]);
                $straight = hypot($path[$j][0] - $path[$i][0], $path[$j][1] - $path[$i][1]);
                if ($straight < 0.97 * $along) break;
                if ($straight >= $wide * MAP_FINE && (!$best || $straight > $best[0])) $best = [$straight, $path[$i], $path[$j]];
            }
        }
        if (!$best) continue;
        [, [$x1, $y1], [$x2, $y2]] = $best;
        $angle = rad2deg(atan2($y1 - $y2, $x2 - $x1));
        if ($angle > 90) $angle -= 180;
        if ($angle < -90) $angle += 180;
        // The middle of the part that is in the picture
        $steps = [];
        for ($s = 0; $s <= 20; $s++) {
            $x = ($x1 + ($x2 - $x1) * $s / 20) / MAP_FINE;
            $y = ($y1 + ($y2 - $y1) * $s / 20) / MAP_FINE;
            if (hypot($x - MAP_SIZE / 2, $y - MAP_SIZE / 2) < MAP_SIZE / 2 - $wide / 2 - 4) $steps[] = [$x, $y];
        }
        if ($steps) $spots[] = [$order - $best[0] / 1000, $name, ...$steps[intdiv(count($steps), 2)], ...[$angle, $wide, $px]];
    }
    usort($spots, fn($a, $b) => $a[0] <=> $b[0]);
    $seen = [];
    foreach ($spots as [, $name, $x, $y, $angle, $wide, $px]) {
        if (isset($seen[$name])) continue;
        // Circles along the word tell whether there is room
        $dots = [];
        for ($s = -$wide / 2; $s <= $wide / 2; $s += $px * 0.8) $dots[] = [$x + cos(deg2rad($angle)) * $s, $y - sin(deg2rad($angle)) * $s];
        foreach ($dots as [$a, $b]) foreach ($taken as [$p, $q, $r]) if (hypot($a - $p, $b - $q) < $r + $px * 0.7) continue 3;
        if (hypot($x - MAP_SIZE / 2, $y - MAP_SIZE / 2) > MAP_SIZE / 2 - $wide / 2) continue;
        foreach ($dots as [$a, $b]) $taken[] = [$a, $b, $px * 0.7];
        $seen[$name] = true;
        $pt = $px * 0.75;
        $down = $px * 0.36;
        $bx = $x - cos(deg2rad($angle)) * $wide / 2 + sin(deg2rad($angle)) * $down;
        $by = $y + sin(deg2rad($angle)) * $wide / 2 + cos(deg2rad($angle)) * $down;
        for ($i = 0; $i < 8; $i++) imagettftext($im, $pt, $angle, (int)round($bx + 2.4 * cos($i * M_PI / 4)), (int)round($by + 2.4 * sin($i * M_PI / 4)), $halo, $font, $name);
        imagettftext($im, $pt, $angle, (int)round($bx), (int)round($by), $ink, $font, $name);
    }
}
