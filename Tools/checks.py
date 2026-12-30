"""Generate public-domain fixtures from scratch in a temporary directory."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile
import sys


def exercise(binary, directory):
    setup = '<container><rootfile full-path="Books/story.opf"/></container>'
    manifest = """<package xmlns:dc="http://purl.org/dc/elements/1.1/">
    <metadata><dc:title>Moon &amp; Sea</dc:title><dc:creator>River Gray</dc:creator></metadata><manifest>
    <item id="b" href="b.xhtml" media-type="application/xhtml+xml"/>
    <item id="a" href="../a.xhtml" media-type="application/xhtml+xml"/></manifest>
    <spine><itemref idref="a"/><itemref linear="no" idref="b"/><itemref idref="b"/></spine></package>"""
    page = """<html xmlns="http://www.w3.org/1999/xhtml"><body><p>First 🌙</p>
    <script>Ignored</script><span hidden="hidden">Hidden</span></body></html>"""
    for case in ("valid", "valid-stored", "valid-font", "mixed", "font-as-chapter",
                 "traversal", "encrypted", "entity", "empty", "oversize", "broken", "remote"):
        path = directory / case
        with ZipFile(path, "w", ZIP_STORED if case == "valid-stored" else ZIP_DEFLATED) as book:
            book.writestr("META-INF/container.xml", setup)
            link = {"traversal": "../../a.xhtml", "remote": "https://example.org/a",
                    "font-as-chapter": "face.otf"}.get(case, "../a.xhtml")
            book.writestr("Books/story.opf", manifest.replace("../a.xhtml", link))
            content = {"entity": '<!DOCTYPE html [<!ENTITY x "unsafe">]>' + page, "oversize": "x"*4_000_001}.get(case, page)
            book.writestr("a.xhtml", content if case != "empty" else "")
            book.writestr("Books/b.xhtml", """<html><body>
            <h1><strong>Second</strong> 🌊</h1><p>First 🌙</p><h2> First <span>🌙</span></h2></body></html>""")
            if case == "encrypted":
                book.writestr("META-INF/encryption.xml", "<encryption/>")
            if case in ("valid-font", "mixed", "font-as-chapter"):
                book.writestr("Books/face.otf", page)
                refs = ["Books/face.otf"] + (["Books/b.xhtml"] if case == "mixed" else [])
                notice = ''.join(f'<EncryptedData><CipherData><CipherReference URI="{uri}"/>'
                                 '</CipherData></EncryptedData>' for uri in refs)
                book.writestr("META-INF/encryption.xml", f"<encryption>{notice}</encryption>")
        if case == "broken":
            path.write_bytes(path.read_bytes()[:-5])
    run([binary, directory], check=True)


if __name__ == "__main__":
    with TemporaryDirectory() as temp:
        exercise(sys.argv[1], Path(temp))
