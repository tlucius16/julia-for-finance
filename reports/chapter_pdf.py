"""Summaries for Chapters 10-13. All figures come from the active Julia run."""

import csv
import os
from io import BytesIO
from math import isfinite
from pathlib import Path
import sys
from types import SimpleNamespace

from reportlab.lib.pagesizes import letter
from reportlab.lib.colors import HexColor
from reportlab.lib.utils import simpleSplit
from reportlab.pdfgen.canvas import Canvas

from layout import Page, publish, L, R, H, INK, SUB, RULE, TEAL, RUST, SANS, BOLD, SERIF


def read(folder, file):
    with (folder / f"{file}.csv").open(encoding="utf-8-sig", newline="") as src:
        return list(csv.reader(src))


class Summary(Page):
    def __init__(self, folder, stream):
        fields, values = read(folder, "heading")
        self.info = SimpleNamespace(**dict(zip(fields, values)))
        self.folder = folder
        self.c = Canvas(stream, pagesize=letter, pageCompression=1)
        self.c.setTitle(self.info.title)
        self.c.setAuthor("Julia for Finance")
        self.c.setCreator("Julia for Finance")

    def fit(self, text, width, font, size):
        return min(size, size * width / max(1, self.c.stringWidth(text, font, size)))

    def chart(self):
        header, *data = read(self.folder, "chart")
        labels = [r[0] for r in data]
        values = [[float(v) for v in col] for col in list(zip(*data))[1:]]
        if len(data) < 2 or not all(isfinite(v) for col in values for v in col):
            raise ValueError("Chart requires at least two rows of finite values")
        lo, hi = min(map(min, values)), max(map(max, values))
        pad = (hi - lo) * 0.045 or 1
        lo, hi = lo - pad, hi + pad
        left = L + 52
        # Every trading session has equal width, including the ones next to holidays.
        def x(i):
            return left + (R - left) * i / (len(data) - 1)
        def y(v):
            return 383 - 136 * (v - lo) / (hi - lo)
        for i in range(5):
            v = lo + i * (hi - lo) / 4
            self.line(left, y(v), R, y(v))
            self.text(left - 7, y(v) + 3, f"{v:,.2f}" if hi - lo < 10 else f"{v:,.1f}",
                      8.5, SANS, SUB, "right")
        if lo < 0 < hi:
            self.line(left, y(0), R, y(0), SUB, 0.8, [3, 2])
        for i in sorted({round((len(labels) - 1) * k / 4) for k in range(5)}):
            align = "right" if i == len(labels) - 1 else "center"
            self.text(x(i), 400, labels[i], 8.5, SANS, SUB, align)
        palette = [TEAL, "#2962A0", RUST, "#714D96", "#967200"]
        box = (R - L) / len(values)
        for j, (name, col) in enumerate(zip(header[1:], values)):
            color = palette[j]
            xx = L + j * box
            dash = [4, 3] if len(data) < 100 and j == 2 else []
            self.line(xx, 228, xx + 14, 228, color, 1.9, dash)
            self.text(xx + 19, 231, name, self.fit(name, box - 23, BOLD, 9), BOLD, color)
            p = self.c.beginPath()
            p.moveTo(x(0), H - y(col[0]))
            for i, v in enumerate(col[1:], 1):
                p.lineTo(x(i), H - y(v))
            self.c.setStrokeColor(HexColor(color))
            self.c.setLineWidth(1.2 if len(data) > 100 else 1.8)
            self.c.setDash(dash)
            self.c.drawPath(p)

    def table(self, name="table", start=458, height=130):
        header, *data = read(self.folder, name)
        header = [t.replace("_", " ") for t in header]
        heights = min(26, height / len(data))
        widths = [max(self.c.stringWidth(t, BOLD, 9.5) for t in col) + 14
                  for col in zip(header, *data)]
        spare = (R - L - sum(widths)) / len(widths)
        widths = [w + spare for w in widths]
        for i, row in enumerate([header] + data):
            y = start + heights * i
            font, color = (SANS, INK) if i else (BOLD, SUB)
            x = L
            for j, txt in enumerate(row):
                if txt in ("-0.0", "-0.0%"):
                    txt = txt[1:]
                width = widths[j]
                face = font if j else BOLD
                size = self.fit(txt, width - 8, face, 9.6 if i else 8.8)
                self.text(x + (width if j else 0), y, txt, size, face, color, "right" if j else "left")
                x += width
            self.line(L, y + 7, R, y + 7, RULE if i else SUB)

    def header(self, title, tag):
        h = self.info
        self.c.bookmarkPage(tag)
        self.c.addOutlineEntry(title, tag)
        self.box(L, 30, 16, 9, TEAL)
        self.text(L + 23, 39, f"JULIA FOR FINANCE    /    CHAPTER {h.slug[:2]}", 8.7, BOLD)
        self.text(R, 39, tag, 8.7, BOLD, TEAL, "right")
        self.line(L, 52, R, 52)
        self.text(L, 89, title, self.fit(title, R-L, SERIF, 31), SERIF)
        self.line(L, 752, R, 752)
        self.text(L, 769, f"Run  {h.generated[:16].replace('T', ' ')} UTC", 8, SANS, SUB)
        sample = "SYNTHETIC INPUTS ONLY" if os.getenv("FINANCE_SAMPLE")=="synthetic" else "EDUCATIONAL MODEL"
        self.text(R, 769, sample + "    /    USD", 8, BOLD, SUB, "right")

    def appendix(self):
        keys, values = read(self.folder, "appendix")
        a = SimpleNamespace(**dict(zip(keys, values)))
        self.header(a.heading, "POSITION DETAIL")
        self.paragraph(114, a.intro, 10.5, SUB, 14)
        self.text(L, 177, a.first_title, 17, SERIF)
        self.table("first", 202, 208)
        self.text(L, 452, a.second_title, 17, SERIF)
        self.table("second", 478, 145)
        self.line(L, 649, R, 649, TEAL, 1.5)
        self.text(L, 670, "INTERPRETATION", 9, BOLD, TEAL)
        self.paragraph(692, a.conclusion, 10.4, INK, 14)
        self.c.showPage()

    def draw(self):
        h = self.info
        self.header(h.title, "INVESTMENT COMMITTEE" if h.slug.startswith("13") else "RUN SUMMARY")
        self.paragraph(110, h.subtitle, 10, SUB, 13)
        self.box(L, 136, R-L, 48, INK)
        lines = simpleSplit(h.takeaway, BOLD, 10.6, R-L-25)
        for i, line in enumerate(lines):
            self.text(L+12, 164 - 6.5 * (len(lines)-1) + 13*i, line, 10.6, BOLD, "#FFFFFF")
        self.text(L, 210, h.chart_title, self.fit(h.chart_title, R-L, SERIF, 17), SERIF)
        self.chart()
        self.text(L, 434, h.table_title, self.fit(h.table_title, R-L, SERIF, 17), SERIF)
        self.table()
        self.text(L, 623, "Reading the results", 16.5, SERIF)
        for i, (note,) in enumerate(read(self.folder, "notes")[1:]):
            y = 645 + 36 * i
            self.text(L, y, f"0{i+1}", 9, BOLD, TEAL)
            for j, line in enumerate(simpleSplit(note, SANS, 9.7, R-L-27)):
                self.text(L+26, y + 12*j, line, 9.7, SANS, SUB)
        self.c.showPage()
        if (self.folder / "appendix.csv").exists():
            self.appendix()
        self.c.save()


def render(folder, output):
    stream = BytesIO()
    Summary(folder, stream).draw()
    publish(stream, output)


if __name__ == "__main__":
    render(Path(sys.argv[1]), Path(sys.argv[2]))
