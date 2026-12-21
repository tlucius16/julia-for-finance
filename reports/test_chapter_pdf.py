"""Render a synthetic report and check what happens on the next run."""

import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from chapter_pdf import render


class ChapterReportTests(unittest.TestCase):
    def write(self, name, *rows):
        with (self.folder / f"{name}.csv").open("w", encoding="utf-8", newline="") as f:
            csv.writer(f).writerows(rows)

    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.pdf = self.folder / "output" / "chapter.pdf"
        self.write("heading",
                   ["slug", "title", "subtitle", "takeaway", "chart_title", "table_title", "generated"],
                   ["10-test", "Synthetic run", "Two sessions", "Growth after costs",
                    "Portfolio value", "Positions", "2026-01-05T12:30:00Z"])
        self.write("chart", ["Date", "Fund"], ["Jan 2", 1.0], ["Jan 5", 1.1])
        self.write("table", ["Fund", "Weight"], ["Bond", "100%"])
        self.write("notes", ["note"], ["Synthetic observations."])

    def test_appendix_comes_from_the_current_run(self):
        render(self.folder, self.pdf)
        first = self.pdf.read_bytes()
        self.assertTrue(first.startswith(b"%PDF-"))
        self.assertNotIn(b"POSITION DETAIL", first)
        self.write("appendix", ["heading", "intro", "first_title", "second_title", "conclusion"],
                   ["Exposure report", "Same portfolio", "Weights", "Contributions", "Fully invested."])
        self.write("first", ["Position", "Weight"], ["Bond", "100%"])
        self.write("second", ["Position", "Profit"], ["Bond", "10%"])
        render(self.folder, self.pdf)
        updated = self.pdf.read_bytes()
        self.assertIn(b"Exposure report", updated)
        self.assertGreater(len(updated), len(first))

    def test_failed_run_leaves_previous_report_intact(self):
        render(self.folder, self.pdf)
        previous = self.pdf.read_bytes()
        self.write("chart", ["Date", "Fund"], ["Jan 2", 1.0], ["Jan 5", "NaN"])
        with self.assertRaisesRegex(ValueError, "finite values"):
            render(self.folder, self.pdf)
        self.assertEqual(self.pdf.read_bytes(), previous)
