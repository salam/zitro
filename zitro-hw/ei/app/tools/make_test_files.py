#!/usr/bin/env python3
"""Writes the office files for the tests of the viewers (Tests/files). Everything in them is invented. Needs openpyxl and macOS (textutil)."""
import datetime as d, pathlib, subprocess, tempfile, zipfile
from openpyxl import Workbook
out = pathlib.Path(__file__).parent.parent / "Tests/files"; out.mkdir(exist_ok=True)
w = Workbook(); s = w.active; s.title = "Teilnehmer"
s.append(["Name", "Geburtstag", "Beitrag", "Bezahlt", "Start", "Anteil", "Bemerkung"])
for i, (n, b, k, z, t, p, x) in enumerate([("Nora Keller", d.date(2015, 3, 9), 25, True, d.time(10, 20), 0.25, "isst kein Fleisch"), ("Jürg Müller", d.date(1980, 12, 31), 1234.5, False, d.time(8, 5), 0.5, None), ("Grosi", d.date(1949, 2, 28), 0, True, None, 0.125, "bringt Kuchen & Tee <viel>"), ("Beat", None, 40, False, None, None, "zwei\nZeilen")]):
    s.append([n, b, k, z, t, p, x]); r = i + 2; s.cell(r, 2).number_format = "DD.MM.YYYY"; s.cell(r, 3).number_format = '[$CHF-807] #,##0.00'; s.cell(r, 5).number_format = "hh:mm"; s.cell(r, 6).number_format = "0.0%"
h = w.create_sheet("Geheim"); h.append(["Passwort"]); h.append(["nicht zeigen"]); h.sheet_state = "hidden"
m = w.create_sheet("Material"); m["A1"] = "Was"; m["C1"] = "Anzahl"; m["A2"] = "Seil"; m["C2"] = 3; m["A4"] = "Karte"; m["C4"] = 12
w.save(out / "Teilnehmer.xlsx")
with tempfile.TemporaryDirectory() as t:
    p = pathlib.Path(t) / "a.html"; p.write_text("<html><meta charset=utf-8><body><h1>Wanderung am Samstag</h1><p>Wir treffen uns um <b>zehn</b> Uhr beim Bahnhof.</p><ul><li>Warme Jacke</li><li>Wasser &amp; Brot</li></ul><table><tr><td>Bahn</td><td>10:20</td></tr></table></body></html>", encoding="utf-8")
    subprocess.run(["textutil", "-convert", "docx", "-output", str(out / "Programm.docx"), str(p)], check=True)
P = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
with zipfile.ZipFile(out / "Vortrag.pptx", "w", zipfile.ZIP_DEFLATED) as z:          # the smallest one: slide2.xml comes first in the order
    z.writestr("ppt/presentation.xml", f'<?xml version="1.0"?><p:presentation {P}><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId1"/></p:sldIdLst></p:presentation>')
    z.writestr("ppt/_rels/presentation.xml.rels", '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide2.xml"/></Relationships>')
    for n, l in ((1, ["Danke", "Fragen?"]), (2, ["Der Musterberg", "2100 Meter hoch"])):
        z.writestr(f"ppt/slides/slide{n}.xml", f'<?xml version="1.0"?><p:sld {P}><p:cSld><p:spTree>' + "".join(f"<p:sp><p:txBody><a:p><a:r><a:t>{x}</a:t></a:r></a:p></p:txBody></p:sp>" for x in l) + "</p:spTree></p:cSld></p:sld>")
