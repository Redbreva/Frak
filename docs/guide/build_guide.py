#!/usr/bin/env python3
"""Builds the game's A4 PDF user guide from the Markdown file next to this script, with WordCraft.

    python3 docs/guide/build_guide.py

The Markdown (*_UserGuide.md in this folder) is the master copy: edit the wording there.
The PDF is written to the top of the repository with the same name. The same script is used by
every game in the collection; only the Markdown differs.

Front matter (between --- lines at the top):
    title:    the game's name, large on the title page
    subtitle: the edition and version line under it
    cover:    the picture on the title page (a path from this folder)
    cover_alt: its description
    palette:  three colours, dark, mid and light (RRGGBB), for headings and tables

The paragraphs before the first # heading are the blurb, in small print at the foot of the
title page. After that:
    # and ## and ### headings; paragraphs; **bold**, *italic*, `code` and [links](url);
    "- " bullets ("  - " one level in); "1. " numbered steps;
    pipe tables (the first row is the header);
    a picture table (every cell "![caption](file)"), or one picture on its own line;
    ``` fenced code;
    \\blank on its own line (an empty line) and \\pagebreak (the next heading starts a page).
"""

import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCES = [p for p in glob.glob(os.path.join(HERE, "*_UserGuide.md"))]
if len(SOURCES) != 1:
    sys.exit("expected one *_UserGuide.md in " + HERE)
SRC = SOURCES[0]
OUT = os.path.abspath(os.path.join(HERE, "..", "..", os.path.basename(SRC)[:-3] + ".pdf"))
CLI = shutil.which("wordcraft-cli") or os.path.expanduser("~/.local/bin/wordcraft-cli")

FONT = "Helvetica Neue"
MONO = "Menlo"
A4_W, A4_H = 595.3, 841.9
MARGIN = 54
TEXT_W = A4_W - 2 * MARGIN
TEXT_H = A4_H - 2 * MARGIN
BLURB_H = 170  # the band at the foot of the title page
COVER_MAX_H = 370  # the room left for the picture under the title lines


def cover_width(path, width):
    """The cover's width, narrowed if need be so that its height fits the title page."""
    r = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path], capture_output=True, text=True)
    px = dict(re.findall(r"pixel(Width|Height): (\d+)", r.stdout))
    if "Width" not in px or "Height" not in px:
        return width
    return min(width, COVER_MAX_H * int(px["Width"]) / int(px["Height"]))


cmds = []


def c(command, **params):
    cmds.append({"command": command, "params": params} if params else command)


def run(script_cmds, file=None, save=None):
    tmp = tempfile.mkdtemp()
    path = os.path.join(tmp, "guide.json")
    job = {"commands": script_cmds, "save": save}
    if file:
        job["file"] = file
    with open(path, "w", encoding="utf-8") as f:
        json.dump(job, f)
    r = subprocess.run([CLI, "run", "--script", path], capture_output=True, text=True)
    shutil.rmtree(tmp)
    if r.returncode != 0:
        sys.stderr.write(r.stdout + r.stderr)
        sys.exit(r.returncode)


def setup(dark, mid, light):
    c("layout.size", name="A4")
    c("layout.margins", top=MARGIN, bottom=MARGIN, left=MARGIN, right=MARGIN)
    c("styles.modify", style="Normal", chr={"font": FONT, "size": 10.5, "color": "222222"}, para={"spaceAfter": 6})
    c("styles.modify", style="Heading 1",
      chr={"font": FONT, "size": 24, "bold": False, "color": dark},
      para={"spaceBefore": 12, "spaceAfter": 8, "keepNext": True, "keepLines": True})
    c("styles.modify", style="Heading 2",
      chr={"font": FONT, "size": 15, "bold": True, "color": mid},
      para={"spaceBefore": 14, "spaceAfter": 6, "keepNext": True, "keepLines": True})
    c("styles.modify", style="Heading 3",
      chr={"font": FONT, "size": 12, "bold": True, "color": dark},
      para={"spaceBefore": 10, "spaceAfter": 4, "keepNext": True, "keepLines": True})
    # Tables: a header row in the dark colour, alternate rows in the light one,
    # a thick outer border and thin inner lines.
    c("table.newStyle", name="Guide Table",
      para={"spaceAfter": 0},
      wholeTable={"borders": [
          {"edges": "outside", "style": "single", "width": 1.5, "color": dark},
          {"edges": "inside", "style": "single", "width": 0.5, "color": mid}]},
      headerRow={"fill": dark, "bold": True, "color": "FFFFFF"},
      bandedRows={"fill": light})


INLINE = re.compile(r"(\*\*\*[^*]+\*\*\*|\*\*[^*]+\*\*|\*[^*\s][^*]*\*|`[^`]+`|\[[^\]]+\]\([^)]+\))")


def inline(text):
    """Text with **bold**, *italic*, `code` and [links](url). Each span's formatting is
    cleared after it (format.resetChar), so no direct formatting is left on plain text."""
    for p in INLINE.split(text):
        if not p:
            continue
        if p.startswith("***"):
            c("format.bold", value=True)
            c("format.italic", value=True)
            c("text.insert", text=p[3:-3])
        elif p.startswith("**"):
            c("format.bold", value=True)
            c("text.insert", text=p[2:-2])
        elif p.startswith("*") and p.endswith("*") and len(p) > 2:
            c("format.italic", value=True)
            c("text.insert", text=p[1:-1])
        elif p.startswith("`"):
            c("format.font", name=MONO)
            c("format.size", size=9.5)
            c("text.insert", text=p[1:-1])
        elif p.startswith("["):
            m = re.fullmatch(r"\[([^\]]+)\]\(([^)]+)\)", p)
            c("insert.link", url=m.group(2), text=m.group(1))
        else:
            c("text.insert", text=p)
            continue
        c("format.resetChar")


def strip_markup(text):
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    return re.sub(r"\*+|`", "", text)


first_block = True
break_next = False
heading_count = 0      # headings so far, to name one between builds
last_heading = 0
forced_breaks = set()  # headings that start a new page so the table under them stays whole
heading_text = {}      # heading -> its text
group_start = {}       # heading -> the first of the headings stacked directly above it
content_since_heading = True
tables = []            # (header line, first cell of the last row, heading, rows) for each data table


def paragraph(style, text="", align=None, extra=None):
    global first_block, break_next
    if not first_block:
        c("text.newParagraph")
    first_block = False
    c("para.bullets", off=True)
    c("para.numbering", off=True)
    c("para.style", style=style)
    c("para.keepNext", value=style.startswith("Heading"))
    c("format.resetChar")
    c("para.align", value=align or "left")
    # Paragraph settings carry on into the next paragraph, so each is set every time.
    global heading_count, last_heading, content_since_heading
    brk = break_next and style.startswith("Heading")
    if style.startswith("Heading"):
        heading_count += 1
        # A heading straight under another heading moves with it.
        group_start[heading_count] = heading_count if content_since_heading else group_start[last_heading]
        last_heading = heading_count
        heading_text[heading_count] = strip_markup(text)
        content_since_heading = False
        brk = brk or heading_count in forced_breaks
    else:
        content_since_heading = True
    c("para.pageBreakBefore", value=brk)
    if brk:
        break_next = False
    if extra:
        extra()
    inline(text)


def plain_line(cells):
    return " ".join(strip_markup(x) for x in cells if x).strip()


def cells_of(row):
    return [x.strip() for x in row.strip().strip("|").split("|")]


PIC = re.compile(r"!\[(.*?)\]\((.*?)\)")


def picture(cell, width):
    m = PIC.fullmatch(cell)
    caption, path = m.group(1), os.path.abspath(os.path.join(HERE, m.group(2)))
    c("para.align", value="center")
    c("para.spacing", before=4, after=2)
    c("insert.picture", path=path, width=width, alt=caption)
    c("text.newParagraph")
    c("para.align", value="center")
    c("para.spacing", before=0, after=10)
    c("format.italic", value=True)
    c("text.insert", text=caption)
    c("format.resetChar")


def table(rows):
    global first_block
    header, body = cells_of(rows[0]), [cells_of(r) for r in rows[2:]]
    pics = all(PIC.fullmatch(x) for x in header)
    if pics:
        body = [header] + body
        header = None
    n_rows = len(body) + (0 if pics else 1)
    n_cols = len(body[0])
    if not first_block:
        c("text.newParagraph")
    first_block = False
    c("para.style", style="Normal")
    c("para.pageBreakBefore", value=False)
    if pics:
        c("insert.table", rows=n_rows, cols=n_cols)
        c("table.borders", kind="none")
    else:
        c("insert.table", rows=n_rows, cols=n_cols, style="Guide Table")
        c("table.look", headerRow=True, bandedRows=True, firstColumn=False)
        c("table.properties", headerRow=True, allowBreak=False)
    all_rows = ([header] if header else []) + body
    if not pics:
        tables.append((plain_line(header), strip_markup(body[-1][0]), group_start.get(last_heading, 0), n_rows, last_heading))
    for ri, row in enumerate(all_rows):
        for ci, cell in enumerate(row):
            if ri or ci:
                c("text.tab")
            if pics:
                if cell:
                    picture(cell, min(220, TEXT_W / n_cols - 12))
            else:
                c("para.spacing", before=2, after=2)
                c("format.resetChar")
                # A table of up to 20 rows stays on one page (each row keeps with the next).
                c("para.keepNext", value=n_rows <= 20 and ri < n_rows - 1)
                if ri == 0 and header:
                    # Set directly: the Normal style's colour would win over the table style's.
                    c("format.bold", value=True)
                    c("format.color", color="FFFFFF")
                    c("text.insert", text=cell.replace("**", ""))
                    c("format.resetChar")
                else:
                    inline(cell)
    c("caret.docEnd")


def title_page(meta, blurb, dark, mid):
    """A borderless two-row table filling the first page: name, edition and picture at the top,
    the blurb at the foot."""
    global first_block

    def plain(size, color, bold=False):
        c("format.font", name=FONT)
        c("format.size", size=size)
        c("format.color", color=color)
        c("format.bold", value=bold)
        c("format.italic", value=False)

    c("para.style", style="Normal")
    c("insert.table", rows=2, cols=1)
    c("table.borders", kind="none")
    c("table.cellMargins", top=0, left=0, bottom=0, right=0)
    c("table.properties", width=TEXT_W, rowHeight=TEXT_H - BLURB_H - 24, rowHeightRule="exact", valign="top")
    c("para.align", value="center")
    c("para.spacing", before=24, after=4)
    plain(44, dark)
    c("text.insert", text=meta["title"])
    c("text.newParagraph")
    c("para.spacing", before=0, after=4)
    plain(16, "595959")
    c("text.insert", text=meta["subtitle"])
    c("text.newParagraph")
    c("para.spacing", before=0, after=30)
    plain(16, mid, bold=True)
    c("text.insert", text="User Guide")
    c("text.newParagraph")
    c("para.spacing", before=0, after=0)
    cover = os.path.join(HERE, meta["cover"])
    c("insert.picture", path=cover, width=cover_width(cover, float(meta.get("cover_width", TEXT_W))),
      alt=meta.get("cover_alt", meta["title"]))
    c("text.tab")
    c("table.properties", rowHeight=BLURB_H, rowHeightRule="exact", valign="bottom")
    for i, para in enumerate(blurb):
        if i:
            c("text.newParagraph")
        c("para.align", value="left")
        c("para.spacing", before=0, after=5)
        plain(9, "404040")
        c("text.insert", text=strip_markup(para))
    c("caret.docEnd")
    # The title page's direct formatting must not carry on into the guide.
    c("format.resetChar")
    first_block = True


def build():
    global break_next, first_block, heading_count, last_heading
    cmds.clear()
    tables.clear()
    global content_since_heading
    first_block, break_next, heading_count, last_heading = True, False, 0, 0
    content_since_heading = True
    group_start.clear()
    text = open(SRC, encoding="utf-8").read()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    meta = dict(re.findall(r'^(\w+):\s*"?(.*?)"?\s*$', m.group(1), re.M))
    dark, mid, light = meta["palette"].split()
    lines = text[m.end():].split("\n")
    first_head = next(i for i, ln in enumerate(lines) if ln.startswith("# "))
    blurb = [ln.strip() for ln in lines[:first_head] if ln.strip() and not ln.startswith("\\")]
    lines = lines[first_head:]
    setup(dark, mid, light)
    title_page(meta, blurb, dark, mid)
    break_next = True
    i = 0
    while i < len(lines):
        ln = lines[i]
        s = ln.strip()
        if not s:
            i += 1
        elif s == "\\blank":
            paragraph("Normal", "")
            i += 1
        elif s == "\\pagebreak":
            break_next = True
            i += 1
        elif ln.startswith("### "):
            paragraph("Heading 3", ln[4:])
            i += 1
        elif ln.startswith("## "):
            paragraph("Heading 2", ln[3:])
            i += 1
        elif ln.startswith("# "):
            paragraph("Heading 1", ln[2:])
            i += 1
        elif s.startswith("```"):
            i += 1
            while i < len(lines) and not lines[i].strip().startswith("```"):
                code = lines[i]
                paragraph("Normal", "", extra=lambda: (
                    c("para.spacing", before=0, after=0), c("para.indent"),
                    c("format.font", name=MONO), c("format.size", size=9.5)))
                c("text.insert", text=code)
                c("format.resetChar")
                i += 1
            c("para.spacing", before=0, after=6)
            i += 1
        elif ln.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(lines[i])
                i += 1
            table(rows)
        elif PIC.fullmatch(s):
            paragraph("Normal", "")
            picture(s, float(meta.get("picture_width", 360)))
            i += 1
        elif re.match(r"\s+- ", ln):
            paragraph("Normal", s[2:], extra=lambda: (c("para.bullets"), c("para.listLevel", level=1)))
            i += 1
        elif ln.startswith("- "):
            paragraph("Normal", ln[2:], extra=lambda: c("para.bullets"))
            i += 1
        elif re.match(r"\d+\. ", ln):
            body = re.sub(r"^\d+\. ", "", ln)
            paragraph("Normal", body, extra=lambda: c("para.numbering", kind="numbered"))
            i += 1
        else:
            paragraph("Normal", s)
            i += 1
    c("insert.footer", preset="pageNumber")
    c("file.properties", title=meta["title"] + " User Guide", subject=meta["subtitle"], author="Redbreva")
    return meta


PDFTEXT = """import PDFKit
let d = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
for i in 0..<d.pageCount { print(d.page(at: i)?.string ?? "", terminator: "\\u{0C}") }
"""


def split_tables():
    """Headings above small tables that the PDF splits across two pages (WordCraft does not keep
    a table's rows together, and repeats the header row on the next page). Reads the PDF's text
    with PDFKit; returns an empty set if Swift is not there to do it."""
    swift = shutil.which("swift")
    if not swift:
        print("note: swift not found, so split tables were not checked")
        return set()
    tmp = tempfile.mkdtemp()
    src = os.path.join(tmp, "pdftext.swift")
    open(src, "w").write(PDFTEXT)
    r = subprocess.run([swift, src, OUT], capture_output=True, text=True)
    shutil.rmtree(tmp)
    pages = [[ln.strip() for ln in p.split("\n")] for p in r.stdout.split("\f")]
    found = set()
    seen = {}
    for header, last_cell, heading, n_rows, own in tables:
        hits = [i for i, p in enumerate(pages) for ln in p if ln == header]
        k = seen.get(header, 0)
        if k >= len(hits):
            continue
        page = hits[k]
        seen[header] = k + 1
        # Only the start of the cell: a long cell wraps onto more lines.
        whole = any(ln.startswith(last_cell[:15]) for ln in pages[page][pages[page].index(header):])
        if not whole:
            seen[header] = k + 2  # the repeated header on the next page belongs to this table
        # The table's own heading should be on the same page as the table starts.
        above = [i for i in range(page + 1) if heading_text.get(own) in pages[i]] if own else [page]
        apart = bool(above) and max(above) < page
        if (not whole or apart) and n_rows <= 30 and heading:
            found.add(heading)
    return found


def main():
    for attempt in range(5):
        meta = build()
        make_pdf(meta)
        more = split_tables() - forced_breaks
        if not more:
            break
        print("tables split across pages: starting", len(more), "heading(s) on a new page")
        forced_breaks.update(more)


def make_pdf(meta):
    tmp = tempfile.mkdtemp()
    docx = os.path.join(tmp, "guide.docx")
    run(cmds, save=[docx])
    # Second pass: no page number on the title page.
    r = subprocess.run([CLI, "inspect", docx], capture_output=True, text=True, check=True)
    sect = json.loads(r.stdout)["sections"][0]["props"]
    sect["titlePage"] = True
    final = os.path.join(tmp, "final.docx")
    run([{"command": "layout.pageSetup", "params": {"section": sect}}], file=docx, save=[final])
    # --strict refuses to write the PDF if a character can't be drawn or a picture is missing.
    r = subprocess.run([CLI, "convert", final, OUT, "--strict"], capture_output=True, text=True)
    if r.returncode != 0:
        shutil.rmtree(tmp)
        sys.exit(r.stdout + r.stderr)
    info = subprocess.run([CLI, "info", final], capture_output=True, text=True).stdout
    shutil.rmtree(tmp)
    print("wrote", OUT, "pages:", json.loads(info).get("pages"))


if __name__ == "__main__":
    main()
