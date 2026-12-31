<?php
$bad = 0;
function check(bool $ok, string $what): void { global $bad; if (!$ok) { $bad++; echo "FAIL $what\n"; } }
function ask(string $page, mixed $body, ?string $key = null, string $method = 'POST'): array {
    $c = curl_init(getenv('SITE_URL') . "/$page"); $heads = [];
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_CUSTOMREQUEST => $method, CURLOPT_POSTFIELDS => is_string($body) ? $body : json_encode($body), CURLOPT_HTTPHEADER => ['X-Zitro-Egg: ' . ($key ?? getenv('KEY'))],
        CURLOPT_HEADERFUNCTION => function ($c, $h) use (&$heads) { $p = explode(':', $h, 2); if (isset($p[1])) $heads[strtolower($p[0])] = trim($p[1]); return strlen($h); }]);
    $a = curl_exec($c); return [curl_getinfo($c, CURLINFO_RESPONSE_CODE), $a, $heads, json_decode($a, true)];
}
$own = ['mcc' => 228, 'mnc' => 1, 'cell' => 256001, 'pci' => 7, 'dbm' => -80];
$wifi = [['mac' => '00:11:22:33:44:55', 'dbm' => -50], ['mac' => '10:11:22:33:44:55', 'dbm' => -60]];
$log = getenv('TEMP') . '/asked.log';

foreach (['where.php', 'map.php'] as $p) {
    check(ask($p, '', null, 'GET')[0] === 405, "$p GET"); check(ask($p, [], '')[0] === 403 && ask($p, [], str_repeat('x', 40))[0] === 403, "$p stranger");
    check(ask($p, 'no json')[0] === 400 && ask($p, str_repeat(' ', 17000))[0] === 413, "$p bad body");
}
check(!str_contains((string)@file_get_contents($log), '/wifi') , 'strangers cause no questions elsewhere');
[$s, , $h, $j] = ask('where.php', ['cells' => [$own], 'wifi' => $wifi]);
check($s === 200 && $j == ['found' => true, 'lat' => 47.391, 'lon' => 8.046, 'radius' => 30, 'from' => 'wifi', 'title' => 'Dorfstrasse 1', 'street' => 'Dorfstrasse 1', 'town' => 'Musterwil', 'credit' => []], 'WiFi: ' . json_encode($j));
check(str_contains($h['cache-control'], 'no-store'), 'never cached');
$j = ask('where.php', ['cells' => [$own]])[3];
check($j['from'] === 'cells' && $j['radius'] === 2000 && $j['lat'] === 47.39 && str_starts_with($j['title'], 'nahe ') && str_contains($j['credit'][0]['text'], 'OpenCelliD'), 'cells: ' . json_encode($j));
check(!str_contains(file_get_contents($log), '256001'), 'the WiFi service never hears about the cells');
check(ask('where.php', ['wifi' => [['mac' => '20:11:22:33:44:55'], ['mac' => '30:11:22:33:44:55']]])[3] === ['found' => false], 'nothing known');
check(ask('where.php', (object)[])[3] === ['found' => false], 'nothing heard');

[$s, $a, $h] = ask('map.php', ['lat' => 47.391, 'lon' => 8.046, 'radius' => 118, 'y' => 196]);
$im = @imagecreatefromstring($a);
check($s === 200 && $h['content-type'] === 'image/jpeg' && $im && imagesx($im) === 466 && imagesy($im) === 466 && (float)$h['x-metres-per-pixel'] === 1.0 && str_contains($h['x-credit'], 'swisstopo'), 'map');
if ($im) { $c = imagecolorsforindex($im, imagecolorat($im, 233, 233)); check($c['blue'] > 215 && $c['red'] < 180, 'the water of the tile is there'); }
check(!str_contains(file_get_contents($log), '/tiles/relief/'), 'no relief on a map of a few streets');
check(ask('map.php', ['lat' => 47.391, 'lon' => 8.046, 'radius' => 2000])[0] === 200 && str_contains(file_get_contents($log), '/tiles/relief/'), 'relief on a wide map');
check(ask('map.php', ['lat' => 52.5, 'lon' => 13.4, 'radius' => 50])[0] === 404 && ask('map.php', ['lat' => '47', 'lon' => 8, 'radius' => 50])[0] === 400, 'map: abroad, nonsense');

$file = glob(getenv('TEMP') . '/count/egg-*-where-*')[0]; file_put_contents($file, '600');
check(ask('where.php', ['cells' => [$own]])[0] === 429, 'too many');
foreach (glob(getenv('TEMP') . '/count/*') as $f) check(preg_match('/^\d+$/', file_get_contents($f)) === 1, 'only numbers are kept');
echo $bad ? "$bad failed\n" : "api: ok\n";
exit($bad ? 1 : 0);
