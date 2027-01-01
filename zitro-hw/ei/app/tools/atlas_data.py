#!/usr/bin/env python3
"""Outlines and names for the map between the street map and the globe, and the skins of Earth, Sun, Moon and planets.
Writes Resources/atlas. Needs Pillow and the net.
  Outlines and names: Natural Earth 5.1.2, public domain.
  Earth: NASA Blue Marble (Goddard Space Flight Center Scientific Visualization Studio), public domain.
  Sun, Moon, planets, Saturn's ring: Solar System Scope, CC BY 4.0 (made smaller here).
Usage: tools/atlas_data.py [folder that keeps the downloads]

atlas.bin, little endian: "ZATL", u32 paths; per path u8 layer, u8 least map zoom * 10, u16 0, u32 points, then the first point as i32 longitude, i32 latitude in 1/2000 degree
and each further one as i16, i16 from the one before.
Layers: 0 land, 1 lake, 2 river, 3 border, 4 disputed or unclear border.
Names follow the rule of the stick's ISS view (docs/features/iss.md): whole territories get one, disputed regions inside a country don't."""
import json, math, os, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

NE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/"
SKINS = "https://www.solarsystemscope.com/textures/download/"
EARTH = "https://svs.gsfc.nasa.gov/vis/a000000/a002900/a002915/bluemarble-2048.png"
FILES = ["ne_10m_land", "ne_10m_lakes", "ne_10m_lakes_europe", "ne_10m_rivers_lake_centerlines", "ne_10m_rivers_europe",
         "ne_10m_admin_0_boundary_lines_land", "ne_10m_populated_places", "ne_50m_admin_0_countries"]
BODIES = {"sun": "2k_sun", "mercury": "2k_mercury", "venus": "2k_venus_atmosphere", "moon": "2k_moon", "mars": "2k_mars", "jupiter": "2k_jupiter",
          "saturn": "2k_saturn", "uranus": "2k_uranus", "neptune": "2k_neptune"}
SHORT = {"Volksrepublik China": "China", "Republik China": "Taiwan", "Republik Zypern": "Zypern", "Republik Moldau": "Moldau",
         "Freiburg im Üechtland": "Freiburg", "Biel/Bienne": "Biel"}
SILENT = {"Türkische Republik Nordzypern", "Somaliland", "Westsahara", "Siachen-Gletscher", "Antarktika", "Britisches Territorium im Indischen Ozean"}
FINE = 0.006                             # degrees a point may be off: 650 m
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "atlas")
keep = sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp()


def fetch(job):
    file, url = job
    path = os.path.join(keep, file)
    if not os.path.exists(path):
        subprocess.run(["curl", "-sfL", "-m", "120", "-A", "Mozilla/5.0", "-o", path, url], check=True)


def features(name):
    with open(os.path.join(keep, name + ".geojson"), encoding="utf-8") as f:
        for x in json.load(f)["features"]:
            if x["geometry"]:
                yield {k.lower(): v for k, v in x["properties"].items()}, x["geometry"]


def paths(g):
    c = g["coordinates"]
    return {"LineString": lambda: [c], "MultiLineString": lambda: c, "Polygon": lambda: c, "MultiPolygon": lambda: [r for p in c for r in p]}[g["type"]]()


def thin(p, tol):
    """Douglas-Peucker without recursion; a ring keeps its first and last point and the one farthest from them."""
    if len(p) < 3:
        return p
    k = math.cos(math.radians(max(-85, min(85, p[len(p) // 2][1]))))
    q = [(x[0] * k, x[1]) for x in p]
    good, todo = {0, len(p) - 1}, [(0, len(p) - 1)]
    if p[0] == p[-1]:
        far = max(range(len(q)), key=lambda i: (q[i][0] - q[0][0]) ** 2 + (q[i][1] - q[0][1]) ** 2)
        good.add(far)
        todo = [(0, far), (far, len(p) - 1)]
    while todo:
        a, b = todo.pop()
        (ax, ay), (bx, by) = q[a], q[b]
        dx, dy = bx - ax, by - ay
        n, worst, at = dx * dx + dy * dy, tol * tol, 0
        for i in range(a + 1, b):
            x, y = q[i][0] - ax, q[i][1] - ay
            t = max(0, min(1, (x * dx + y * dy) / n)) if n else 0
            d = (x - t * dx) ** 2 + (y - t * dy) ** 2
            if d > worst:
                worst, at = d, i
        if at:
            good.add(at)
            todo += [(a, at), (at, b)]
    return [p[i] for i in sorted(good)]


def main():
    os.makedirs(OUT, exist_ok=True)
    jobs = [(n + ".geojson", NE + n + ".geojson") for n in FILES] + [(v + ".jpg", SKINS + v + ".jpg") for v in BODIES.values()]
    with ThreadPoolExecutor(6) as p:
        list(p.map(fetch, jobs + [("ring.png", SKINS + "2k_saturn_ring_alpha.png"), ("bm.png", EARTH)]))
    out = []

    def add(layer, zoom, g, tol, least=0):
        for p in paths(g) if layer != 1 else [r[0] for r in ([g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"])]:
            p = thin([x[:2] for x in p], tol)
            ring = layer < 2
            if len(p) < (4 if ring else 2) or (ring and max(max(x[i] for x in p) - min(x[i] for x in p) for i in (0, 1)) < least):
                continue
            q = [(round(p[0][0] * 2000), round(p[0][1] * 2000))]
            for x, y in p[1:]:
                x, y, (a, b) = round(x * 2000), round(y * 2000), q[-1]
                n = max(abs(x - a), abs(y - b)) // 32000 + 1
                q += [(a + (x - a) * i // n, b + (y - b) * i // n) for i in range(1, n + 1)]
            out.append(struct.pack("<BBHIii", layer, max(0, min(255, round(zoom * 10))), 0, len(q), *q[0]) + b"".join(struct.pack("<hh", x - a, y - b) for (a, b), (x, y) in zip(q, q[1:])))

    for a, g in features("ne_10m_land"): add(0, 0, g, FINE, 0.02)
    for n in ("ne_10m_lakes", "ne_10m_lakes_europe"):
        for a, g in features(n): add(1, a.get("min_zoom") or a["scalerank"], g, FINE, 0.05)
    for n in ("ne_10m_rivers_lake_centerlines", "ne_10m_rivers_europe"):
        for a, g in features(n):
            zoom = a.get("min_zoom") or a["scalerank"]
            if a.get("featurecla") != "Lake Centerline" and zoom <= 9: add(2, zoom, g, FINE)
    for a, g in features("ne_10m_admin_0_boundary_lines_land"):
        if a["featurecla"] not in ("Overlay limit", "Lease limit"):
            add(3 if a["featurecla"].startswith("International") else 4, 0, g, FINE)
    with open(os.path.join(OUT, "atlas.bin"), "wb") as f:
        f.write(b"ZATL" + struct.pack("<I", len(out)) + b"".join(out))

    names = []
    say = lambda t: SHORT.get(t, t).replace("ß", "ss")
    for a, _ in features("ne_50m_admin_0_countries"):
        if a["type"] != "Dependency" and a["name_de"] not in SILENT:
            names.append([say(a["name_de"]), round(a["label_y"], 3), round(a["label_x"], 3), a["min_label"], 0])
    for a, g in features("ne_10m_populated_places"):
        if a["min_zoom"] <= 9 and "station" not in a["featurecla"].lower():
            x, y = g["coordinates"][:2]
            names.append([say(a["name_de"] or a["name"]), round(y, 3), round(x, 3), a["min_zoom"], 1])
    names.sort(key=lambda n: (n[4], n[3]))
    with open(os.path.join(OUT, "names.json"), "w", encoding="utf-8") as f:
        json.dump(names, f, ensure_ascii=False, separators=(",", ":"))

    Image.open(os.path.join(keep, "bm.png")).convert("RGB").save(os.path.join(OUT, "earth.jpg"), quality=84)
    for n, file in BODIES.items():
        Image.open(os.path.join(keep, file + ".jpg")).convert("RGB").resize((1024, 512), Image.LANCZOS).save(os.path.join(OUT, n + ".jpg"), quality=82)
    Image.open(os.path.join(keep, "ring.png")).convert("RGBA").resize((256, 1), Image.LANCZOS, box=(0, 40, 2048, 85)).save(os.path.join(OUT, "ring.png"))
    print(len(out), "paths,", sum(struct.unpack_from("<I", x, 4)[0] for x in out), "points,", len(names), "names")


main()
