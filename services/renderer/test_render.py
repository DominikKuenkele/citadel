import io
import re
import unittest
from pathlib import Path

from pypdf import PdfReader, PdfWriter
from pypdf.generic import RectangleObject

from rmscene import read_tree

from render import Unreadable, draw, render

# Annotations made on firmware 3.29: handwriting and five highlights on page 1, one in a colour
# rmscene doesn't know, and handwriting, two highlights and an erased stroke on page 2.
FIXTURE = Path(__file__).parent / "fixtures" / "remarkable.rmdoc"
FREEHAND = Path(__file__).parent / "fixtures" / "freehand-highlights.rm"


def article_pdf(pages: int) -> bytes:
    # The annotated article's pages: a visible page inside a larger one with printer's marks.
    writer = PdfWriter()
    for _ in range(pages):
        page = writer.add_blank_page(width=842, height=1191)
        page.cropbox = RectangleObject((42, 47, 586, 789))
    out = io.BytesIO()
    writer.write(out)
    return out.getvalue()


def drawn(page) -> bytes:
    contents = page.get_contents()
    return contents.get_data() if contents is not None else b""


class RenderTest(unittest.TestCase):
    def test_draws_onto_the_pages_annotated_and_no_others(self):
        rendered = PdfReader(io.BytesIO(render(article_pdf(11), FIXTURE.read_bytes())))
        self.assertEqual(len(rendered.pages), 11)
        self.assertEqual(drawn(rendered.pages[0]).count(b" re\nf"), 5)
        self.assertEqual(drawn(rendered.pages[1]).count(b" re\nf"), 2)
        self.assertEqual(drawn(rendered.pages[1]).count(b" RG\n"), 7)
        self.assertEqual(drawn(rendered.pages[2]), b"")

    def test_puts_a_highlight_over_the_words_it_marks(self):
        page = PdfReader(io.BytesIO(render(article_pdf(11), FIXTURE.read_bytes()))).pages[0]
        rectangles = [tuple(float(v) for v in m) for m in re.findall(rb"([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+) re\nf", drawn(page))]
        # Where pdftotext found "must be capable of" in the real article: x 171.5, top 351.7.
        x, bottom, _, height = min(rectangles, key=lambda r: abs(r[0] - 171.5) + abs(r[1] + r[3] - 351.7))
        self.assertAlmostEqual(x, 171.5, delta=2.5)
        self.assertAlmostEqual(bottom + height, 351.7, delta=2.5)

    def test_draws_a_stroke_thinner_and_thicker_as_it_was_pressed(self):
        page = PdfReader(io.BytesIO(render(article_pdf(11), FIXTURE.read_bytes()))).pages[1]
        widths = {float(w) for w in re.findall(rb"([\d.]+) w\n", drawn(page))}
        self.assertGreater(max(widths) / min(widths), 1.3, sorted(widths))

    def test_draws_freehand_highlights_evenly_and_flat_ended_behind_the_text(self):
        writer = PdfWriter()
        page = writer.add_blank_page(width=445, height=594)
        draw(page, read_tree(io.BytesIO(FREEHAND.read_bytes())))
        content = drawn(page)
        self.assertEqual(content.count(b"1 0.929 0.459 RG"), 19)
        # 30 device pixels wide, as measured in the device's export, with butt ends.
        self.assertEqual(set(re.findall(rb"\n([\d.]+) w\n", content)), {b"9.52"})
        self.assertEqual(content.count(b"0 J"), 19)
        self.assertIn(b"/Darken", str(page["/Resources"]["/ExtGState"]).encode())

    def test_draws_a_colour_rmscene_doesnt_know(self):
        page = PdfReader(io.BytesIO(render(article_pdf(11), FIXTURE.read_bytes()))).pages[0]
        self.assertIn(b"0.745 0.918 0.996 rg", drawn(page))

    def test_refuses_what_isnt_a_pdf(self):
        with self.assertRaises(Unreadable):
            render(b"", FIXTURE.read_bytes())

    def test_refuses_annotations_of_pages_the_pdf_lacks(self):
        with self.assertRaises(Unreadable):
            render(article_pdf(1), FIXTURE.read_bytes())


if __name__ == "__main__":
    unittest.main()
