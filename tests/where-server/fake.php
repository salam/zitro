<?php
// Plays the WiFi service, the register of buildings and the map tiles
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);
file_put_contents(getenv('FAKE_LOG'), $path . ' ' . file_get_contents('php://input') . "\n", FILE_APPEND);
function field(int $n, string|int $v): string { return is_int($v) ? num($n << 3) . num($v) : num($n << 3 | 2) . num(strlen($v)) . $v; }
function num(int $v): string { $s = ''; do { $s .= chr($v & 127 | ($v > 127 ? 128 : 0)); $v >>= 7; } while ($v); return $s; }
if ($path === '/wifi') {
    $known = str_contains(file_get_contents('php://input'), '00:11:22:33:44:55');
    http_response_code($known ? 200 : 404);
    echo $known ? '{"location":{"lat":47.391,"lng":8.046},"accuracy":30}' : '{"error":{"code":404}}';
} elseif (str_starts_with($path, '/rest/')) {
    $house = fn($n, $lat, $stat = 1004) => ['properties' => ['strname_deinr' => $n, 'ggdename' => 'Musterwil', 'gstat' => $stat], 'geometry' => ['type' => 'Point', 'coordinates' => [8.046, $lat]]];
    echo json_encode(['results' => str_contains($_GET['layers'], 'gebaeude') ? ($_GET['tolerance'] < 30 ? [] : [$house('Dorfstrasse 3', 47.3913), $house('Dorfstrasse 1', 47.3911), $house('Dorfstrasse 1.1', 47.391), $house('Dorfstrasse 1a.2', 47.391), $house('Abbruchweg 9', 47.391, 1007)]) : []]);
} else {
    // One tile, all water
    $shape = num(9) . num(0) . num(0) . num(26) . num(8192) . num(0) . num(0) . num(8192) . num(8191) . num(0) . num(15);
    echo field(3, field(1, 'water') . field(2, field(3, 3) . field(4, $shape)) . field(5, 4096) . field(15, 2));
}
