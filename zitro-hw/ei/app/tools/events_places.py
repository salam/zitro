#!/usr/bin/env python3
"""Swiss postcodes with place and coordinates for «Anlässe»: writes ../Resources/events/events-plz.csv.
Source: Amtliches Ortschaftenverzeichnis, swisstopo (open government data, source must be named)."""
import csv, io, pathlib, sys, urllib.request, zipfile
URL = "https://data.geo.admin.ch/ch.swisstopo-vd.ortschaftenverzeichnis_plz/ortschaftenverzeichnis_plz/ortschaftenverzeichnis_plz_4326.csv.zip"
raw = pathlib.Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else urllib.request.urlopen(URL).read()
z = zipfile.ZipFile(io.BytesIO(raw)); name = next(n for n in z.namelist() if n.endswith(".csv"))
rows = list(csv.DictReader(io.StringIO(z.read(name).decode("utf-8-sig")), delimiter=";"))
share = lambda r: float(r["Adressenanteil"].split()[0] or 0)
rows.sort(key=lambda r: (r["PLZ4"], int(r["Zusatzziffer"]), -share(r)))          # the main place of a postcode comes first
seen, out = set(), []
for r in rows:
    k = (r["PLZ4"], r["Ortschaftsname"])
    if k not in seen: seen.add(k); out.append(f'{k[0]};{k[1]};{float(r["N"]):.3f};{float(r["E"]):.3f}')
to = pathlib.Path(__file__).parent.parent / "Resources/events"; to.mkdir(exist_ok=True)
(to / "events-plz.csv").write_text("\n".join(out) + "\n"); print(len(out))
