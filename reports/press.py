"""Vector typography, line charts and tables for the downloadable course."""
import csv
import math
from datetime import datetime, timezone
from pathlib import Path
from io import BytesIO

from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen.canvas import Canvas
from layout import Page, H, L, R, INK, TEAL, RUST, RULE, SUB, SANS, BOLD, SERIF, publish

ACCENTS = [TEAL, "#3261A3", RUST, "#72409D", "#9A7812", "#38501A"]
STAMP = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")


def read(path):
    with Path(path).open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def num(v):
    try:
        x = float(v)
    except (ValueError, TypeError):
        return str(v).replace("_", " ") or "—"
    if not math.isfinite(x):
        return "n/a"
    if x == 0:
        return "0"
    if abs(x) >= 1e6 or abs(x) < 0.0001:
        return f"{x:.3g}"
    if x.is_integer():
        return f"{x:,.0f}"
    return f"{x:,.{2 if abs(x)>100 else 5 if abs(x)<0.1 else 4}f}".rstrip("0").rstrip(".")


class Press(Page):
    def __init__(self, title):
        self.stream = BytesIO()
        self.c = Canvas(self.stream, pagesize=letter, pageCompression=1)
        self.c.setTitle(title)
        self.c.setAuthor("Julia for Finance")
        self.title = title

    def save(self, path):
        self.c.save()
        publish(self.stream, Path(path))

    def fit(self, msg, x, y, width=R-L, size=11, font=SANS, color=INK, align="left"):
        point = min(size, size * width / max(1, self.c.stringWidth(msg, font, size)))
        self.text(x, y, msg, point, font, color, align)

    def start(self, label, title, tag, footer=None, mark=True):
        n = self.c.getPageNumber()
        if mark:
            self.c.bookmarkPage(str(n))
            self.c.addOutlineEntry(title, str(n))
        self.box(L, 30, 16, 9, TEAL)
        self.fit("JULIA FOR FINANCE    /    " + label.upper(), L+22, 39, 340, 8.8, BOLD)
        self.fit(tag.upper(), R, 39, 162, 8.5, BOLD, TEAL, "right")
        self.line(L, 52, R, 52)
        self.fit(title, L, 89, size=28, font=SERIF)
        self.line(L, 750, R, 750)
        self.fit(footer or STAMP, L, 767, 472, 8.5, SANS, SUB)
        self.text(R, 767, f"{n:02d}", 9, BOLD, TEAL, "right")

    def grid(self, y, rows, height=152, size=9.5):
        if not rows:
            return
        headers = [key.replace("_", " ") for key in rows[0]]
        body = [list(row.values()) for row in rows]
        step = min(25, height/len(body))
        raw = [max(self.c.stringWidth(str(v), BOLD, size) for v in col)+14
               for col in zip(headers,*body)]
        space = R-L-sum(raw)
        widths = [w + space/len(raw) if space >= 0 else w*(R-L)/sum(raw) for w in raw]
        for i, row in enumerate([headers]+body):
            yy = y+step*i
            if i and i%2 == 0:
                self.box(L, yy-step+6, R-L, step, "#F2F7F8")
            x = L
            for j, (v,w) in enumerate(zip(row,widths)):
                self.fit(str(v), x+4 if j == 0 else x+w-4, yy, w-9, size if i else size-0.5,
                         SANS if i and j else BOLD, INK if i else SUB, "right" if j else "left")
                x+=w
            if i in (0,len(body)):
                self.line(L, yy+6, R, yy+6, SUB if not i else RULE)

    def chart(self, y, rows, height=137):
        keys = list(rows[0])
        series = keys[1:]
        if not 1 <= len(series) <= len(ACCENTS):
            raise ValueError("Supply between one and six series")
        columns = [[float(row[name]) for row in rows] for name in series]
        values = [x for col in columns for x in col if math.isfinite(x)]
        lo, hi = min(values), max(values)
        pad = (hi-lo)*.07 or .01
        lo,hi = lo-pad,hi+pad
        labels = [r[keys[0]] for r in rows]
        try:
            xs = list(map(float,labels))
            if min(xs)==max(xs):
                raise ValueError
            labels = list(map(num,xs))
        except ValueError:
            xs = list(range(len(rows)))
        a,b=min(xs),max(xs)
        left=L+58
        X=lambda value: left+(R-left)*(value-a)/(b-a)
        Y=lambda value: y+height*(hi-value)/(hi-lo)
        for i in range(5):
            v=lo+(hi-lo)*i/4
            self.line(left,Y(v),R,Y(v))
            self.fit(num(v),left-7,Y(v)+3,51,8.2,SANS,SUB,"right")
        if lo<0<hi:
            self.line(left,Y(0),R,Y(0),SUB,.8,[2,2])
        prev=-100
        for t in [a+(b-a)*i/4 for i in range(5)]:
            i=min(range(len(xs)),key=lambda i:abs(xs[i]-t))
            if X(xs[i])-prev<64:
                continue
            self.fit(labels[i][:10],X(xs[i]),y+height+15,56,8.2,SANS,SUB,
                     "right" if xs[i]==b else "center")
            prev=X(xs[i])
        self.fit(keys[0].replace("_"," "), (left+R)/2,y+height+29,310,8.5,BOLD,SUB,"center")
        area=(R-L)/len(series)
        for j,(key,col) in enumerate(zip(series,columns)):
            color=ACCENTS[j]
            xx=L+j*area
            self.line(xx,y-17,xx+13,y-17,color,2)
            self.fit(key.replace("_"," "),xx+18,y-14,area-21,8.7,BOLD,color)
            path=self.c.beginPath()
            drawing=False
            for x,v in zip(xs,col):
                if math.isfinite(v):
                    (path.lineTo if drawing else path.moveTo)(X(x),H-Y(v))
                    drawing=True
                else:
                    drawing=False
            self.c.setStrokeColor(HexColor(color))
            self.c.setLineWidth(1.4)
            self.c.setDash([])
            self.c.drawPath(path)
            if len(xs)<=20:
                for x,v in zip(xs,col):
                    if math.isfinite(v):
                        self.dot(X(x),Y(v),2.2,color)

    def band(self, y, fields):
        self.box(L,y,R-L,51,INK)
        width=(R-L)/len(fields)
        for j,(label,value) in enumerate(fields):
            x=L+j*width+10
            self.fit(label.upper(),x,y+16,width-18,8,BOLD,"#BBDAD9")
            self.fit(str(value),x,y+38,width-18,14,BOLD,"#FFFFFF")

    def end(self):
        self.c.showPage()
