# Where is the egg?

The planned egg has no GPS. It tells zitro.spot which LTE cells and WiFi access points it hears and gets back a place, a circle for the accuracy, the nearest address and a street map. State: 30 December 2026, server side only; there is no egg firmware yet and nothing has been measured with a real egg.

## What the egg sends

`POST https://zitro.spot/api/where.php`, header `X-Zitro-Egg: <key>`:

```json
{"cells": [{"mcc": 228, "mnc": 1, "cell": 2650113, "pci": 7, "dbm": -89}, {"pci": 113, "dbm": -97}],
 "wifi":  [{"mac": "a4:91:b1:00:11:22", "dbm": -61, "ch": 6}, {"mac": "00:1f:9f:aa:bb:cc", "dbm": -74, "ch": 11}]}
```

- **Own cell first**, from `AT+QENG="servingcell"`. `cell` is the 28-bit cell identity as a decimal number (the modem prints it in hexadecimal), `dbm` the RSRP.
- **Neighbours** with PCI and RSRP only, from `AT+QENG="neighbourcell"`. The manuals of sister modules show no cell identity there; to be checked on the EG800K-EU.
- **WiFi** from a passive or active scan of the ESP32-S3; works without being connected. At least two access points. **Leave out networks whose name ends in `_nomap`**: their owners don't want to be used for this. The name itself is never sent.

Answer:

```json
{"found": true, "lat": 47.37178, "lon": 8.53879, "radius": 35, "from": "wifi", "title": "Bahnhofstrasse 42",
 "street": "Bahnhofstrasse 42", "town": "Zürich", "credit": []}
```

`title` is the first line for the screen, with «nahe» when the circle is larger than 50 m. `{"found": false}` when nothing is known. If `credit` has an entry, its text has to be readable on the egg (OpenCelliD's license asks for it), for example on the page with the cells.

Then the map: `POST https://zitro.spot/api/map.php` with `{"lat": …, "lon": …, "radius": …, "y": 196}`. It answers a baseline JPEG of 466 × 466 (20 to 60 KB). The place lies at x 233 and the given y; the circle has `radius / X-Metres-Per-Pixel` pixels. The egg draws circle, dot and address itself and names swisstopo as the source of the map.

Errors: 403 `unknown_egg`, 400 `bad_request`, 413 `too_big`, 429 `too_many` (600 a day and egg for each address), 404 `no_map` (outside Switzerland), 502 `no_tiles`, 503 `no_gd`.

## How the place is found

1. **WiFi**, if a service is set up: usually the exact one. It is ignored when it does not fit the heard cell (a router that moved house), or when the service only guessed from the address on the net.
2. **Cells:** the middle of the heard cells, strong ones count more. A neighbour is looked up by its PCI near the own cell and left out when two could be meant. The circle is the reach OpenCelliD knows for the own cell. No triangulation: the modem gives no running times.

How large the circles have to be is a careful guess until a real egg was carried around.

## Setting up the server

| What | How |
|---|---|
| Cells | Free account on opencellid.org, download the country file (`228.csv.gz`) from the downloads page, then `python3 -I scripts/make_cell_data.py cells.db 228.csv.gz` and upload it as `api/celldata/cells.db`. Again every few months. |
| Eggs that may ask | `EGG_KEYS` in the private `secrets.php`: SHA-256 of each key (`printf %s "$KEY" \| shasum -a 256`), separated by commas. Empty: nobody gets in. A key has 32 to 128 characters. To be replaced by the egg's security chip. |
| WiFi | `WIFI_LOCATE_URL` in the same file, e.g. `https://api.beacondb.net/v1/geolocate`. Empty: only cells. |
| PHP | 8.1 or newer with curl, gd (with FreeType), sqlite3. |

The table made from OpenCelliD is adapted material under CC BY-SA 4.0: whoever passes it on has to use the same license. It is not in this repository.

**Choice of the WiFi service.** BeaconDB is free, needs no key and says it does not record the access points that are asked for, but calls itself experimental and warns of thin coverage. Google's Geolocation API speaks nearly the same protocol, but its terms forbid use with a map that is not Google's. Unwired Labs (behind OpenCelliD) sells cells and WiFi; it speaks another protocol, so it would need a few lines of code.

## Who learns what

- **zitro.spot** keeps no places. It counts questions per egg and day, under a shortened hash of the key.
- **The WiFi service** gets the access points, from the address of our server, not of the egg. It does not get the cells.
- **swisstopo / geo.admin.ch** get the place to look up the address and the map tiles, also from our server.
- **OpenCelliD** learns nothing: the cells are looked up in our own copy.

Tests: `tests/run_all.sh where-server` (all services played locally).
