import io
import json
import zipfile

from pypdf import PageObject, PdfReader, PdfWriter
from pypdf.errors import PyPdfError
from pypdf.generic import DecodedStreamObject, DictionaryObject, NameObject
from rmscene import read_tree, scene_items as si

# Strokes are recorded at the screen's 227 dpi on the page at its own size, whatever the zoom,
# from the middle of the visible page's top edge.
SCALE = 227 / 72

COLORS = {
    si.PenColor.BLACK: (0, 0, 0),
    si.PenColor.GRAY: (0.5, 0.5, 0.5),
    si.PenColor.WHITE: (1, 1, 1),
    si.PenColor.YELLOW: (1, 0.92, 0.23),
    si.PenColor.GREEN: (0.3, 0.69, 0.31),
    si.PenColor.PINK: (0.91, 0.12, 0.39),
    si.PenColor.BLUE: (0.13, 0.59, 0.95),
    si.PenColor.RED: (0.96, 0.26, 0.21),
    si.PenColor.GRAY_OVERLAP: (0.5, 0.5, 0.5),
    si.PenColor.HIGHLIGHT: (1, 0.92, 0.23),
    si.PenColor.GREEN_2: (0.55, 0.85, 0.35),
    si.PenColor.CYAN: (0, 0.74, 0.83),
    si.PenColor.MAGENTA: (0.85, 0.2, 0.75),
    si.PenColor.YELLOW_2: (1, 0.84, 0),
}

HIGHLIGHTERS = {si.Pen.HIGHLIGHTER_1, si.Pen.HIGHLIGHTER_2}

# As the device's own PDF export draws highlights: opaque, darkening, so the text stays black.
HIGHLIGHT_COLORS = {
    si.PenColor.YELLOW: (1, 0.929, 0.459),
    si.PenColor.GREEN: (0.675, 1, 0.522),
    # Unknown to rmscene, a colour firmware 3.29 added.
    14: (0.745, 0.918, 0.996),
}


# Firmware newer than rmscene brings new colours, and an unknown one would drop the whole
# block with its stroke.
def _unknown_color(cls, value):
    member = int.__new__(cls, value)
    member._name_, member._value_ = f"UNKNOWN_{value}", value
    return member


si.PenColor._missing_ = classmethod(_unknown_color)
ERASERS = {si.Pen.ERASER, si.Pen.ERASER_AREA}


class Unreadable(Exception):
    pass


def render(pdf: bytes, rmdoc: bytes) -> bytes:
    try:
        return rendered(pdf, rmdoc)
    except (zipfile.BadZipFile, json.JSONDecodeError, KeyError) as problem:
        raise Unreadable(f"The annotations can't be read: {problem}") from problem
    except PyPdfError as problem:
        raise Unreadable(f"The PDF can't be read: {problem}") from problem


def rendered(pdf: bytes, rmdoc: bytes) -> bytes:
    with zipfile.ZipFile(io.BytesIO(rmdoc)) as bundle:
        names = bundle.namelist()
        contents = [n for n in names if n.endswith(".content") and "/" not in n]
        if len(contents) != 1:
            raise Unreadable("The bundle has no single .content file.")
        document = contents[0].removesuffix(".content")
        content = json.loads(bundle.read(contents[0]))
        pages, original = pages_of(content)
        writer = PdfWriter(clone_from=PdfReader(io.BytesIO(pdf)))
        for index, page_id in enumerate(pages):
            name = f"{document}/{page_id}.rm"
            if name not in names or index >= len(original) or original[index] < 0:
                continue
            if original[index] >= len(writer.pages):
                raise Unreadable(f"Page {index + 1} refers to a page the PDF doesn't have.")
            draw(writer.pages[original[index]], read_tree(io.BytesIO(bundle.read(name))))
    out = io.BytesIO()
    writer.write(out)
    return out.getvalue()


# Pages added on the device have no original page; they map to -1 and are left out.
def pages_of(content: dict) -> tuple[list[str], list[int]]:
    if "pages" in content:
        pages = content["pages"]
        return pages, content.get("redirectionPageMap", list(range(len(pages))))
    if "cPages" in content:
        listed = [p for p in content["cPages"]["pages"] if "deleted" not in p]
        return [p["id"] for p in listed], [p.get("redir", {}).get("value", -1) for p in listed]
    raise Unreadable("The .content file lists no pages.")


def draw(page, tree) -> None:
    box = page.cropbox
    left, top = float(box.left) + float(box.width) / 2, float(box.top)
    scale = SCALE

    def point(x, y):
        return left + x / scale, top - y / scale

    ops, states = [], {}

    def state(highlight):
        return states.setdefault(highlight, f"/CitadelS{len(states)}")

    for item in items(tree.root):
        if isinstance(item, si.Line):
            if item.tool in ERASERS or len(item.points) < 1:
                continue
            red, green, blue = color_of(item)
            if item.tool in HIGHLIGHTERS:
                # Even and flat-ended, as in the device's own export.
                ops.append(f"q {state(True)} gs {red:.3f} {green:.3f} {blue:.3f} RG 0 J 1 j")
                ops.append(f"{thickness(item.tool, item.points[0].width) / scale:.2f} w")
                first, *rest = item.points
                ops.append("{:.2f} {:.2f} m".format(*point(first.x, first.y)))
                for p in rest or [first]:
                    ops.append("{:.2f} {:.2f} l".format(*point(p.x, p.y)))
                ops.append("S Q")
                continue
            ops.append(f"q {state(False)} gs {red:.3f} {green:.3f} {blue:.3f} RG 1 J 1 j")
            # Each segment at its own width, as the device stores the pressure in each point's.
            pairs = list(zip(item.points, item.points[1:])) or [(item.points[0], item.points[0])]
            for a, b in pairs:
                ops.append(f"{thickness(item.tool, (a.width + b.width) / 2) / scale:.2f} w")
                ops.append("{:.2f} {:.2f} m {:.2f} {:.2f} l S".format(*point(a.x, a.y), *point(b.x, b.y)))
            ops.append("Q")
        elif isinstance(item, si.GlyphRange):
            red, green, blue = color_of(item)
            ops.append(f"q {state(True)} gs {red:.3f} {green:.3f} {blue:.3f} rg")
            for r in item.rectangles:
                x, y = point(r.x, r.y)
                ops.append(f"{x:.2f} {y - r.h / scale:.2f} {r.w / scale:.2f} {r.h / scale:.2f} re f")
            ops.append("Q")
    if not ops:
        return

    overlay = PageObject.create_blank_page(width=float(page.mediabox.width), height=float(page.mediabox.height))
    overlay.mediabox = page.mediabox
    overlay[NameObject("/Resources")] = DictionaryObject(
        {
            NameObject("/ExtGState"): DictionaryObject(
                {
                    NameObject(name): DictionaryObject(
                        {NameObject("/Type"): NameObject("/ExtGState"), NameObject("/BM"): NameObject("/Darken" if highlight else "/Normal")}
                    )
                    for highlight, name in states.items()
                }
            )
        }
    )
    stream = DecodedStreamObject()
    stream.set_data("\n".join(ops).encode())
    overlay[NameObject("/Contents")] = stream
    page.merge_page(overlay)


def items(group):
    for child in group.children.values():
        if isinstance(child, si.Group):
            yield from items(child)
        else:
            yield child


# Measured against the device's own export of ballpoint writing at two sizes; other pens
# are drawn at a quarter of their width until they are measured too.
def thickness(tool, width: float) -> float:
    if tool in (si.Pen.BALLPOINT_1, si.Pen.BALLPOINT_2):
        return 0.261 * width + 0.22
    return width / 4


# Their RGBA reads as black for highlights, so colours go by name; one rmscene doesn't name
# yet is drawn yellow when it highlights and black otherwise.
def color_of(item) -> tuple[float, float, float]:
    if isinstance(item, si.GlyphRange) or item.tool in HIGHLIGHTERS:
        return HIGHLIGHT_COLORS.get(item.color, HIGHLIGHT_COLORS[si.PenColor.YELLOW])
    return COLORS.get(item.color, (0, 0, 0))
