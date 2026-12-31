<?php
// Draws the map for the egg's round screen (466 px) from swisstopo's vector tiles, in the look of the Swiss national
// map: black houses, white streets with a dark edge, main roads yellow and salmon, railways red, brown contour lines, grey
// relief. swisstopo's finished pictures have names too small to read at that size. Needs PHP's gd.

const MAP_SIZE = 466;
const MAP_STREET_PX = 20;         // The screen has about 325 dots per inch: smaller names can't be read
const MAP_PLACE_PX = 23;
const MAP_HALO_PX = 4;            // White edge around names
const MAP_FINE = 2;               // Drawn twice as large and shrunk: gd's thick lines have no smooth edges
// As on the national map: streets upright; municipalities bold, towns in capitals; places that are none bold italic;
// quarters, hamlets, hills and water italic. Closest free typeface to swisstopo's Frutiger
const MAP_FONT = __DIR__ . '/fonts/OpenSans-CondensedRegular.ttf';
const MAP_FONT_ITALIC = __DIR__ . '/fonts/OpenSans-CondensedItalic.ttf';
const MAP_FONT_BOLD = __DIR__ . '/fonts/OpenSans-CondensedSemiBold.ttf';
const MAP_FONT_BOLD_ITALIC = __DIR__ . '/fonts/OpenSans-CondensedSemiBoldItalic.ttf';
const MAP_RELIEF = 'https://vectortiles.geo.admin.ch/tiles/ch.swisstopo.relief.vt/v1.0.0';
const MAP_RELIEF_M = 2.5;         // Metres per pixel from which on relief and contour lines help
const MAP_TILES = 'https://vectortiles.geo.admin.ch/tiles/ch.swisstopo.base.vt/v1.0.0';
const MAP_LAYERS = ['landcover', 'landuse', 'park', 'water', 'waterway', 'building', 'transportation', 'transportation_name', 'place',
    'landcover_pt', 'contour_line', 'water_name', 'mountain_peak', 'hillshade', 'administrative_unit'];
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
    return ['z' => $z, 'metres' => $metres, 'scale' => $scale, 'x0' => $x0, 'y0' => $y0, 'y' => $y];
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

/** Loads the tiles side by side: ["x/y" => bytes], those of the relief as "x/y/relief". A missing one leaves a gap */
function map_load(array $f, string $base, string $relief = ''): array {
    $multi = curl_multi_init();
    $all = [];
    $wanted = [];
    foreach (map_tiles($f) as [$x, $y]) {
        $wanted["$x/$y"] = "$base/{$f['z']}/$x/$y.pbf";
        if ($relief !== '' && $f['metres'] > MAP_RELIEF_M) $wanted["$x/$y/relief"] = "$relief/{$f['z']}/$x/$y.pbf";
    }
    foreach ($wanted as $at => $url) {
        $c = curl_init($url);
        curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_ENCODING => '', CURLOPT_TIMEOUT => 8, CURLOPT_CONNECTTIMEOUT => 3, CURLOPT_USERAGENT => WHERE_AGENT]);
        curl_multi_add_handle($multi, $c);
        $all[$at] = $c;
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
        elseif ($n === 4) foreach (pbf_fields($v) as $kind => $x) $values[] = $kind === 6 ? ($x >> 1) ^ -($x & 1) : ($kind === 1 || is_int($x) ? $x : null);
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

/** Order, width in metres, least width in pixels, kind; null: not drawn */
function map_street(array $a): ?array {
    // The national map colours by importance of the connection, not by size: is_route
    $route = match ($a['is_route'] ?? 0) { 5, 10 => 'salmon', 6, 7, 8 => 'yellow', default => 'street' };
    return match ($a['class'] ?? '') {
        'motorway' => [5, 14, 4.5, 'motorway'], 'trunk' => [4, 11, 4.0, 'motorway'], 'primary' => [3, 9, 3.0, $route],
        'secondary' => [3, 8, 2.8, $route], 'tertiary' => [2, 7, 2.4, $route], 'minor', 'minor_road', 'street', 'residential' => [$route === 'street' ? 1 : 2, 5.5, 1.6, $route],
        'service', 'pedestrian', 'busway' => [1, 4, 1.4, 'street'], 'track' => [0, 1, 0.8, 'track'], 'path', 'footway' => [0, 1, 0.7, 'path'],
        'rail' => [6, 1.5, 1.0, 'rail'], 'transit' => [6, 0.8, 0.8, 'tram'], default => null,
    };
}

/** The finished picture as JPEG */
function map_draw(array $f, array $tiles): string {
    $k = MAP_FINE;
    $size = MAP_SIZE * $k;
    $m = $f['metres'];
    $im = imagecreatetruecolor($size, $size);
    $c = [];
    foreach (['land' => [250, 251, 251], 'park' => [221, 236, 212], 'water' => [160, 212, 248], 'lake' => [205, 234, 253], 'shore' => [60, 150, 210], 'house' => [0, 0, 0], 'street' => [255, 255, 255],
        'yellow' => [253, 240, 120], 'salmon' => [245, 176, 148], 'motorway' => [248, 178, 60], 'edge' => [60, 60, 60], 'path' => [60, 60, 60], 'track' => [75, 75, 75], 'rail' => [205, 40, 45],
        'tram' => [205, 40, 45], 'contour' => [214, 178, 128], 'tree' => [126, 190, 90], 'ink' => [20, 20, 20], 'blue' => [30, 110, 170]] as $n => $rgb) $c[$n] = imagecolorallocate($im, ...$rgb);
    // Woods let the relief through. On a sheet of their own, or they'd be darker where two tiles overlap
    $woods = imagecreatetruecolor($size, $size);
    imagealphablending($woods, false);
    imagefill($woods, 0, 0, imagecolorallocatealpha($woods, 62, 160, 0, 127));
    $wood = imagecolorallocatealpha($woods, 62, 160, 0, 97);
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
    // Features of a layer in the picture: [type, attributes, paths in pixels, larger side in pixels]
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
                    if ($r >= -40 && $l <= $size + 40 && $b >= -40 && $t <= $size + 40) yield [$type, $about, $out, max($r - $l, $b - $t)];
                }
            } catch (UnexpectedValueException) {
            }
        }
    };

    // The ground: relief, woods, parks, contour lines, water
    $shade = [];
    foreach ($each('hillshade') as [$type, $about, $paths]) {
        $dark = min(15, -(int)($about['luminosity'] ?? 0));
        if ($type !== 3 || $dark < 1) continue;
        $shade[$dark] ??= imagecolorallocate($im, 251 - (int)(5.2 * $dark), 252 - (int)(4.3 * $dark), 252 - (int)(3.5 * $dark));
        map_area($im, $paths, $shade[$dark]);
    }
    foreach (['landuse', 'landcover'] as $name) {
        foreach ($each($name) as [$type, $about, $paths]) {
            $kind = $about['class'] ?? '';
            if ($type !== 3) continue;
            if ($kind === 'wood' || $kind === 'forest') map_area($woods, $paths, $wood);
            elseif (in_array($kind, ['grass', 'park', 'cemetery', 'pitch', 'garden', 'golf', 'zoo', 'camp_site', 'campsite', 'allotments'], true)) map_area($im, $paths, $c['park']);
        }
    }
    imagecopy($im, $woods, 0, 0, 0, 0, $size, $size);
    unset($woods);
    if ($m > MAP_RELIEF_M) {
        $step = $m > 9 ? 100 : 20;
        foreach ($each('contour_line') as [$type, $about, $paths]) {
            $height = $about['ele'] ?? null;
            if ($type !== 2 || !is_int($height) || $height % $step) continue;
            $line = in_array($about['class'] ?? '', ['ice', 'water'], true) ? $c['water'] : $c['contour'];
            foreach ($paths as $p) map_line($im, $p, ($height % 100 || $step === 100 ? 0.6 : 1.3) * $k, $line);
        }
    }
    foreach ($each('waterway') as [$type, $about, $paths]) {
        if ($type !== 2 || str_starts_with($about['class'] ?? '', 'shoreline_') || ($about['brunnel'] ?? '') === 'tunnel' || ($m > 9 && ($about['class'] ?? '') === 'stream')) continue;
        foreach ($paths as $p) map_line($im, $p, max(1.0, min(4, 2 / $m)) * $k, $c['shore']);
    }
    foreach ($each('water') as [$type, $about, $paths]) {
        if ($type !== 3) continue;
        map_area($im, $paths, $c[($about['class'] ?? '') === 'lake' ? 'lake' : 'water']);
    }
    if ($m < 1.5) foreach ($each('landcover_pt') as [$type, , $paths]) if ($type === 1) foreach ($paths as [[$x, $y]]) imagefilledellipse($im, (int)$x, (int)$y, 4 * $k, 4 * $k, $c['tree']);

    // Streets under the houses' edges: first all dark edges, then all fillings, so that crossings stay open
    $streets = [];
    foreach ($each('transportation') as [$type, $about, $paths]) {
        $s = $type === 2 && ($about['brunnel'] ?? '') !== 'tunnel' ? map_street($about) : null;
        if (!$s || ($s[0] === 0 && $m > ($s[3] === 'track' ? 6 : 3)) || ($s[0] === 1 && $m > 12) || ($s[0] === 2 && $m > 40) || ($s[3] === 'tram' && $m > 4)) continue;
        $streets[$s[0]][] = [max($s[2], $s[1] / $m) * $k, $s[3], $paths];
    }
    ksort($streets);
    $line = ($m > 6 ? 0.6 : 1.0) * $k;
    foreach ([true, false] as $edge) {
        foreach ($streets as $order => $group) {
            foreach ($group as [$w, $kind, $paths]) {
                $thin = $order === 0 || $order === 6;
                if ($edge && $thin) continue;
                foreach ($paths as $p) {
                    if ($order === 0 && $m < 6) map_dashes($im, $p, $w, ($kind === 'track' ? 7 : 4) * $k, 3 * $k, $c[$kind]);
                    else map_line($im, $p, $edge ? $w + 2 * $line : $w, $edge ? $c['edge'] : $c[$kind]);
                }
            }
        }
    }
    foreach ($each('building') as [$type, $about, $paths, $side]) {
        if ($type === 3 && $side >= 1 && !in_array($about['class'] ?? '', ['underground', 'coverage', 'covered_bridge', 'construction'], true)) map_area($im, $paths, $c['house']);
    }

    // Names last, on the smooth picture
    $done = imagecreatetruecolor(MAP_SIZE, MAP_SIZE);
    imagecopyresampled($done, $im, 0, 0, 0, 0, MAP_SIZE, MAP_SIZE, $size, $size);
    $ink = imagecolorallocate($done, 20, 20, 20);
    $blue = imagecolorallocate($done, 30, 105, 165);
    $names = [];
    $name = fn(array $a) => (string)($a['name:latin'] ?? $a['name'] ?? '');
    $towns = [];   // Names of municipalities, "Buchs (AG)" as "Buchs AG" and "Buchs"
    if ($m > 1.5) foreach ($each('administrative_unit') as [, $about]) {
        if (($about['class'] ?? '') === 'municipality') $towns[strtr($name($about), ['(' => '', ')' => ''])] = $towns[preg_replace('/ \(.*/', '', $name($about))] = true;
    }
    foreach ($each('place') as [$type, $about, $paths]) {
        $kind = $about['class'] ?? '';
        if ($type !== 1 || !isset($paths[0][0]) || $m <= 1.5 || in_array($kind, ['continent', 'country', 'state'], true)) continue;
        $text = $name($about);
        $town = isset($towns[$text]) && in_array($kind, ['city', 'town', 'village'], true);
        $font = $town ? MAP_FONT_BOLD : ($kind === 'village' || $kind === 'town' ? MAP_FONT_BOLD_ITALIC : MAP_FONT_ITALIC);
        $names[] = [(int)($about['rank'] ?? 50) - 1000, $town && $kind !== 'village' ? mb_strtoupper($text) : $text, $paths[0], MAP_PLACE_PX, $font, $ink];
    }
    foreach (['water_name', 'waterway'] as $layer) {
        foreach ($each($layer) as [$type, $about, $paths]) if ($type !== 3) foreach ($paths as $p) $names[] = [-500, $name($about), $p, MAP_STREET_PX, MAP_FONT_ITALIC, $blue];
    }
    if ($m > MAP_RELIEF_M) foreach ($each('mountain_peak') as [$type, $about, $paths]) if ($type === 1) $names[] = [-400, $name($about), $paths[0], MAP_STREET_PX, MAP_FONT_ITALIC, $ink];
    if ($m < 4) {
        foreach ($each('transportation_name') as [$type, $about, $paths]) {
            if ($type !== 2 || in_array($about['class'] ?? '', ['rail', 'transit'], true)) continue;
            $order = -(map_street($about)[0] ?? 0) * 10;
            foreach ($paths as $p) $names[] = [$order, $name($about), $p, MAP_STREET_PX, MAP_FONT, $ink];
        }
    }
    map_names($done, $names, $f['y']);
    ob_start();
    imagejpeg($done, null, 76);
    return (string)ob_get_clean();
}

/** A dashed line, as paths have on the national map */
function map_dashes(GdImage $im, array $p, float $w, float $on, float $off, int $colour): void {
    $at = 0.0;
    for ($i = 1; $i < count($p); $i++) {
        [$x1, $y1] = $p[$i - 1];
        [$x2, $y2] = $p[$i];
        $l = hypot($x2 - $x1, $y2 - $y1);
        if ($l < 0.01 || $l > 1e5) continue;
        for ($s = 0.0; $s < $l;) {
            $in = fmod($at + $s, $on + $off);
            $e = min($l, $s + ($in < $on ? $on : $on + $off) - $in + 0.01);
            if ($in < $on) map_line($im, [[$x1 + ($x2 - $x1) * $s / $l, $y1 + ($y2 - $y1) * $s / $l], [$x1 + ($x2 - $x1) * $e / $l, $y1 + ($y2 - $y1) * $e / $l]], $w, $colour);
            $s = $e;
        }
        $at += $l;
    }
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

/** Writes each name once, along its longest straight piece, never over another one or the egg's dot at height $dot */
function map_names(GdImage $im, array $names, int $dot): void {
    $halo = imagecolorallocate($im, 255, 255, 255);
    $taken = [[MAP_SIZE / 2, $dot, 14]];
    $spots = [];
    foreach ($names as [$order, $name, $path, $px, $font, $ink]) {
        if ($name === '' || mb_strlen($name) > 40) continue;
        $box = imagettfbbox($px * 0.75, 0, $font, $name);
        $wide = $box[2] - $box[0];
        if (count($path) === 1) {
            [$x, $y] = [$path[0][0] / MAP_FINE, $path[0][1] / MAP_FINE];
            $near = 14 + $px * 0.7;
            if (abs($x - MAP_SIZE / 2) < $wide / 2 + $near && abs($y - $dot) < $near) $y = $dot + ($y > $dot ? $near + 1 : -$near - 1);
            $spots[] = [$order, $name, $x, $y, 0.0, $wide, $px, $font, $ink];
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
        // Clear of the dot, if the street is long enough
        $free = array_values(array_filter($steps, fn($q) => abs(sin(deg2rad($angle)) * ($q[0] - MAP_SIZE / 2) + cos(deg2rad($angle)) * ($q[1] - $dot)) > 14 + $px * 0.7
            || hypot($q[0] - MAP_SIZE / 2, $q[1] - $dot) > $wide / 2 + 14 + $px * 0.7));
        if ($free) $spots[] = [$order - $best[0] / 1000, $name, ...$free[intdiv(count($free), 2)], ...[$angle, $wide, $px, $font, $ink]];
    }
    usort($spots, fn($a, $b) => $a[0] <=> $b[0]);
    $seen = [];
    foreach ($spots as [, $name, $x, $y, $angle, $wide, $px, $font, $ink]) {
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
        foreach ([MAP_HALO_PX / 2, MAP_HALO_PX] as $out) {
            for ($i = 0; $i < 16; $i++) imagettftext($im, $pt, $angle, (int)round($bx + $out * cos($i * M_PI / 8)), (int)round($by + $out * sin($i * M_PI / 8)), $halo, $font, $name);
        }
        imagettftext($im, $pt, $angle, (int)round($bx), (int)round($by), $ink, $font, $name);
    }
}
