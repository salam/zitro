#!/usr/bin/env python3
"""Builds the table behind zitro.spot/api/where.php: where the LTE cells of a country are.

Input: OpenCelliD exports (https://opencellid.org/downloads.php, free account), one file per country code
(MCC), e.g. 228.csv.gz for Switzerland. License CC BY-SA 4.0: whoever shows a place from it has to name
OpenCelliD, and a table made from it may only be passed on under the same license.

Output: one SQLite file (upload to webpage2/api/celldata/cells.db, not committed). Only LTE cells are kept, the
egg's modem hears nothing else. A cell is known by country, network and its 28-bit cell identity; the area code
is left out, networks renumber it.

Usage: python3 -I scripts/make_cell_data.py <cells.db> <228.csv.gz> [more.csv.gz ...]
"""
import csv
import gzip
import os
import sqlite3
import sys

COLUMNS = ["radio", "mcc", "net", "area", "cell", "unit", "lon", "lat", "range", "samples", "changeable", "created",
           "updated", "averageSignal"]


def rows(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8", newline="") as f:
        for number, line in enumerate(csv.reader(f), 1):
            if not line or line[0] == "radio":  # The full export has a header, country files may not
                continue
            if len(line) < 10:
                sys.exit(f"{path}:{number}: {len(line)} columns, expected {len(COLUMNS)}. Is this an OpenCelliD export?")
            c = dict(zip(COLUMNS, line))
            if c["radio"] != "LTE":
                continue
            try:
                mcc, mnc, cell = int(c["mcc"]), int(c["net"]), int(c["cell"])
                lat, lon, reach, samples = float(c["lat"]), float(c["lon"]), int(float(c["range"] or 0)), int(c["samples"] or 0)
                pci = int(c["unit"]) if c["unit"] not in ("", "-1") else None
            except ValueError:
                continue
            if not (0 < cell < 2 ** 28 and -90 <= lat <= 90 and -180 <= lon <= 180) or (lat == 0 and lon == 0):
                continue
            # 0 is a real PCI, but also what many phones send when they don't know it
            yield mcc, mnc, cell, pci if pci is not None and 0 < pci <= 503 else None, lat, lon, max(0, reach), max(0, samples)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    out, inputs = sys.argv[1], sys.argv[2:]
    temp = out + ".new"
    if os.path.exists(temp):
        os.remove(temp)
    db = sqlite3.connect(temp)
    db.execute("CREATE TABLE cells (mcc INTEGER, mnc INTEGER, cell INTEGER, pci INTEGER, lat REAL, lon REAL,"
               " reach INTEGER, samples INTEGER, PRIMARY KEY (mcc, mnc, cell)) WITHOUT ROWID")
    for path in inputs:
        # The same cell under two area codes: the one seen more often
        db.executemany("INSERT INTO cells VALUES (?,?,?,?,?,?,?,?) ON CONFLICT DO UPDATE SET pci=excluded.pci, lat=excluded.lat,"
                       " lon=excluded.lon, reach=excluded.reach, samples=excluded.samples WHERE excluded.samples > samples", rows(path))
    db.execute("CREATE INDEX by_pci ON cells (mcc, mnc, pci, lat) WHERE pci IS NOT NULL")
    db.commit()
    count, with_pci = db.execute("SELECT count(*), count(pci) FROM cells").fetchone()
    per_net = db.execute("SELECT mcc, mnc, count(*) FROM cells GROUP BY mcc, mnc ORDER BY 3 DESC LIMIT 6").fetchall()
    db.close()
    if not count:
        os.remove(temp)
        sys.exit("No LTE cells found, nothing written.")
    os.replace(temp, out)
    print(f"{count} LTE cells, {with_pci} with a PCI, {os.path.getsize(out) // 1024} KB: "
          + ", ".join(f"{m}-{n:02d}: {k}" for m, n, k in per_net))


if __name__ == "__main__":
    main()
