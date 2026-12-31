"""A made-up export in OpenCelliD's format, run through the real import."""
import gzip, sqlite3, subprocess, sys
temp = sys.argv[1]
def row(radio, cell, unit, lat, lon, reach, samples, mnc=1, area=100):
    return f"{radio},228,{mnc},{area},{cell},{unit},{lon},{lat},{reach},{samples},1,1600000000,1700000000,0"
rows = [
    "radio,mcc,net,area,cell,unit,lon,lat,range,samples,changeable,created,updated,averageSignal",
    row("LTE", 256001, 7, 47.3900, 8.0450, 600, 50),
    row("LTE", 256001, 9, 47.0000, 8.0000, 600, 3, area=101),     # the same cell, seen less often: loses
    row("LTE", 512001, 113, 47.3960, 8.0450, 800, 40),
    row("LTE", 512001, 113, 46.0000, 7.0000, 800, 40, mnc=2),     # same numbers, another network
    row("LTE", 768001, 200, 47.3950, 8.0500, 500, 30),            # PCI 200 twice nearby: can't be told apart
    row("LTE", 768257, 200, 47.3850, 8.0400, 500, 30),
    row("LTE", 1024001, 0, 47.5000, 8.2000, 0, 1),                # PCI 0 = unknown, one sample
    row("LTE", 1280001, -1, 47.6000, 8.3000, 1000, 1),            # one mast: a cell seen once, far off, ...
    row("LTE", 1280002, -1, 47.4000, 8.1000, 5000, 49),           # ... and one heard often
    row("LTE", 1536001, -1, 47.4000, 8.1000, 1000, 20), row("LTE", 1536002, -1, 47.5000, 8.1000, 1000, 20),  # the two disagree
    row("GSM", 5, "", 47.39, 8.04, 600, 50), row("LTE", 9, -1, 0, 0, 600, 50), row("LTE", 2 ** 28, 1, 47, 8, 1, 1),
]
with gzip.open(f"{temp}/228.csv.gz", "wt") as f:
    f.write("\n".join(rows) + "\n")
subprocess.run([sys.executable, "-I", "../../scripts/make_cell_data.py", f"{temp}/cells.db", f"{temp}/228.csv.gz"], check=True)
db = sqlite3.connect(f"{temp}/cells.db")
got = db.execute("SELECT mnc, cell, pci, lat FROM cells ORDER BY 1, 2").fetchall()
want = [(1, 256001, 7, 47.39), (1, 512001, 113, 47.396), (1, 768001, 200, 47.395), (1, 768257, 200, 47.385), (1, 1024001, None, 47.5), (1, 1280001, None, 47.6), (1, 1280002, None, 47.4), (1, 1536001, None, 47.4), (1, 1536002, None, 47.5), (2, 512001, 113, 46.0)]
assert got == want, got
with open(f"{temp}/empty.csv", "w") as f: f.write(rows[0] + "\n")
r = subprocess.run([sys.executable, "-I", "../../scripts/make_cell_data.py", f"{temp}/cells.db", f"{temp}/empty.csv"], capture_output=True, text=True)
assert r.returncode and db.execute("SELECT count(*) FROM cells").fetchone()[0] == 10, "an empty export must not replace the table"
print("cells: ok")
