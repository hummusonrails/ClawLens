"""Check local Markdown links and accessible README images offline."""
from pathlib import Path
import re
from urllib.parse import unquote, urlsplit


root = Path(__file__).resolve().parents[1]
guides = sorted(root.glob("*.md")) + sorted((root / "Docs").rglob("*.md")) + [root / "Bridge/README.md", root / "Glasses/README.md"]
errors = []
checked = 0


def check_link(page, link):
    global checked
    url = urlsplit(link)
    if url.scheme in ("https", "mailto"):
        return
    checked += 1
    target = (page.parent / unquote(url.path)).resolve() if url.path else page
    if url.scheme or url.netloc or root not in target.parents or not target.is_file():
        errors.append(f"{page.relative_to(root)} has a missing or invalid local link to {link}")
    elif url.fragment:
        headings = re.findall(r"^#+\s+(.+)$", target.read_text(encoding="utf-8"), re.MULTILINE)
        anchors = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in headings}
        if unquote(url.fragment) not in anchors:
            errors.append(f"{page.relative_to(root)} has a missing heading link to {link}")


for page in guides:
    text = page.read_text(encoding="utf-8")
    for image, label, link in re.findall(r"(!?)\[([^\]]*)\]\(([^\s)]+)\)", text):
        if image and not label.strip():
            errors.append(f"Add image alt text to {page.relative_to(root)}")
        check_link(page, link)
    for href in re.findall(r'<a\s+[^>]*?\bhref="([^"]+)"', text, re.I):
        check_link(page, href)
    for tag in re.findall(r"<img\s+[^>]+>", text):
        if not re.search(r'\balt="[^"]+"', tag):
            errors.append(f"Add image alt text to {page.relative_to(root)}")
        for source in re.findall(r'\bsrc="([^"]+)"', tag):
            check_link(page, source)

if errors:
    raise SystemExit("\n".join(errors))
print(f"Checked {checked} local links in {len(guides)} guides.")
