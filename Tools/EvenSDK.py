"""Install the optional, pinned web SDK for a local bridge build. No install scripts."""
import base64
import hashlib
import io
from pathlib import Path
import tarfile
import tempfile
import urllib.request

URL = "https://registry.npmjs.org/@evenrealities/even_hub_sdk/-/even_hub_sdk-0.0.16.tgz"
DIGEST = "8/qMR4W3vna6xAM5/dFDmKoTR98D7Vo3TDBrtS0JgdUSvBVyAnUXuhODI3H587fI2TfLbp4T+FNT3EdkB3+Big=="
WEB = Path(__file__).resolve().parents[1] / "Bridge" / "web"


PACKAGES = [
    (URL, DIGEST, {"LICENSE": "NOTICE", "dist/index.js": "even.js"}),
    ("https://registry.npmjs.org/@evenrealities/pretext/-/pretext-0.1.4.tgz",
     "gSZk/uxIhZW3geOM5bP1IS0s1sg7cA7KLLpBDgH9T1+ZNHMIFTMcgQN1qw4+/Xi/rcxsDsWZ7UZndIS/s4fRcA==",
     {"dist/font_measure.js": "pretext.js"}),
]


def verified_files(url, digest, files, temp):
    with urllib.request.urlopen(url, timeout=30) as download:
        contents = download.read(2_000_000)
    if hashlib.sha512(contents).digest() != base64.b64decode(digest):
        raise SystemExit("Even package checksum mismatch. No files changed.")
    with tarfile.open(fileobj=io.BytesIO(contents), mode="r:gz") as archive:
        for name, output in files.items():
            item = archive.getmember("package/" + name)
            if not item.isfile() or item.size > 1_000_000:
                raise SystemExit("Unexpected SDK contents.")
            (temp / output).write_bytes(archive.extractfile(item).read())


def install():
    # Verify both packages before replacing anything. Never run package scripts.
    with tempfile.TemporaryDirectory(dir=WEB.parent) as temp:
        for url, digest, files in PACKAGES:
            verified_files(url, digest, files, Path(temp))
        for name in ("NOTICE", "even.js", "pretext.js"):
            (Path(temp) / name).replace(WEB / name)
    print("Even Hub SDK 0.0.16 and Pretext 0.1.4 verified. Rebuild the bridge to include G2 support.")


if __name__ == "__main__":
    install()
