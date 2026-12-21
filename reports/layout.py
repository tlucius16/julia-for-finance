"""Shared vector drawing helpers for Julia for Finance reports."""
from pathlib import Path
from tempfile import NamedTemporaryFile
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import letter
from reportlab.lib.utils import simpleSplit

W, H = letter
L, R = 42, W - 42
INK, SUB, RULE, PALE = "#142D40", "#485F70", "#CFDADF", "#EEF4F5"
TEAL, RUST = "#007566", "#A14425"
SANS, BOLD, SERIF = "Helvetica", "Helvetica-Bold", "Times-Bold"


class Page:
    def text(self, x, y, msg, size=10, font=SANS, color=INK, align="left"):
        self.c.setFillColor(HexColor(color))
        self.c.setFont(font, size)
        draw = {"left": self.c.drawString, "right": self.c.drawRightString,
                "center": self.c.drawCentredString}
        draw[align](x, H - y, msg)

    def paragraph(self, y, msg, size=10, color=SUB, leading=14):
        for line in simpleSplit(msg, SANS, size, R - L):
            self.text(L, y, line, size, SANS, color)
            y += leading

    def line(self, x, y, end, bottom, color=RULE, width=0.65, dash=None):
        self.c.setStrokeColor(HexColor(color))
        self.c.setLineWidth(width)
        self.c.setDash(dash or [])
        self.c.line(x, H - y, end, H - bottom)

    def box(self, x, y, width, height, color):
        self.c.setFillColor(HexColor(color))
        self.c.rect(x, H - y - height, width, height, stroke=0, fill=1)

    def dot(self, x, y, radius, color):
        self.c.setFillColor(HexColor(color))
        self.c.circle(x, H - y, radius, fill=1, stroke=0)


def publish(buffer, output):
    output.parent.mkdir(exist_ok=True, parents=True)
    with NamedTemporaryFile(dir=output.parent, suffix=".pdf", delete=False) as tmp:
        path = Path(tmp.name)
    try:
        path.write_bytes(buffer.getvalue())
        path.replace(output)
    finally:
        path.unlink(missing_ok=True)
