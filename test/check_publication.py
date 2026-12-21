"""Audit a published market or offline edition without rerunning the models."""
import csv
from math import isclose, isfinite
from pathlib import Path
import sys

from pypdf import PdfReader


def table(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    assert rows, f"Empty table {path}"
    return rows


def read_pdf(path, pages, outlines=None):
    pdf = PdfReader(path)
    assert len(pdf.pages) == pages, (path, len(pdf.pages), pages)
    if outlines is not None:
        assert len(pdf.outline) == outlines, path
    return pdf


def norm(page):
    return " ".join(page.extract_text().split())


def check(root):
    pdf = root / "pdf"
    reports = sorted(pdf.glob("[0-9][0-9]-*.pdf"))
    assert [int(path.name[:2]) for path in reports] == list(range(1, 31))
    desk = sorted((pdf / "desk").glob("*.pdf"))
    assert len(desk) == 5
    chapter_pages = [len(PdfReader(f).pages) for f in reports]
    book = read_pdf(pdf / "quantitative-finance.pdf", 4 + 60 + sum(chapter_pages), 30)
    collection = read_pdf(pdf / "report-collection.pdf", sum(chapter_pages) + len(desk), 35)
    questions = read_pdf(pdf / "exercises.pdf", 31, 30)
    answers = read_pdf(pdf / "solutions.pdf", 31, 30)
    links = book.pages[1].get("/Annots", [])
    assert len(links) == 30
    for i, count in enumerate(chapter_pages):
        chapter = f"CHAPTER {i+1:02}"
        pos = 4 + 2 * i + sum(chapter_pages[:i])
        assert book.get_destination_page_number(book.outline[i]) == pos, chapter
        assert links[i].get_object()["/Dest"][0] == book.pages[pos].indirect_reference, chapter
        assert chapter in norm(book.pages[pos]) and chapter in norm(book.pages[pos+1]), chapter
        assert chapter in norm(questions.pages[i+1]) and "Problem 1" not in norm(questions.pages[i+1])
        solved = norm(answers.pages[i+1])
        assert chapter in solved and all(f"Problem {j}" in solved for j in (1, 2, 3)), chapter
        for j in range(count):
            summary = norm(PdfReader(reports[i]).pages[j])
            assert len(summary) > 120, reports[i]
            assert norm(book.pages[pos+2+j]).startswith(summary), (chapter, j)
            assert norm(collection.pages[sum(chapter_pages[:i])+j]).startswith(summary), (chapter, j)
    for j, f in enumerate(desk):
        assert norm(collection.pages[sum(chapter_pages)+j]).startswith(norm(read_pdf(f, 1).pages[0])), f

    strategies = sorted((root / "strategies").glob("*/summary.csv"))
    assert len(strategies) == 29
    atlas = read_pdf(pdf / "options-atlas.pdf", 1 + 2 * len(strategies), len(strategies))
    for i, file in enumerate(strategies):
        s = table(file)[0]
        folder = file.parent
        assert s["strategy"] == folder.name
        single = read_pdf(pdf / "strategies" / (folder.name + ".pdf"), 2)
        for name in ("curve", "sensitivity", "distribution", "history"):
            table(folder / (name + ".csv"))
        entry = sum(float(r["cost"]) - float(r["cash_flow"]) for r in table(folder / "legs.csv"))
        assert isclose(entry, float(s["entry_cost"]), abs_tol=0.005), folder
        crises = table(folder / "crises.csv")
        assert len(crises) == 8
        for first, second in ((single.pages[0], single.pages[1]), (atlas.pages[1+2*i], atlas.pages[2+2*i])):
            overview, stresses = norm(first), norm(second)
            assert s["title"] in overview and f"{entry:,.2f}" in overview, folder
            assert s["title"] in stresses and "Opening Greeks" in stresses, folder
            for r in crises:
                now, expiry = float(r["immediate"]), float(r["expiry"])
                assert isfinite(now) and isfinite(expiry)
                line = f"{r['event']} {float(r['move']):.1%} {r['rate_bp']} {now:,.2f} {expiry:,.2f}"
                assert line in stresses, (folder, line)
    print(f"{root}: verified 30 chapter reports, five desk reports, 90 solutions, "
          "29 strategies, 232 stress rows and all five collections.")


if __name__ == "__main__":
    check(Path(sys.argv[1] if len(sys.argv) > 1 else "output"))
