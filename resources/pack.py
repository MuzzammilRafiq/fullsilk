"""Package language badges, theme gallery, and license notices into app resources."""
import json
import lzma
import plistlib
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

build = Path(".build")
build.mkdir(parents=True, exist_ok=True)

icons = json.loads(Path("resources/icons/languages.json").read_text())
packed_icons = lzma.compress(plistlib.dumps(icons, fmt=plistlib.FMT_BINARY))
assert plistlib.loads(lzma.decompress(packed_icons)) == icons
(build / "Languages.xz").write_bytes(packed_icons)

gallery = {
    key: json.loads(Path(f"resources/gallery/{key}.json").read_text())
    for key in ("palettes", "families", "contrast")
}
(build / "Themes.xz").write_bytes(
    lzma.compress(json.dumps(gallery, separators=(",", ":")).encode("utf-8"))
)

license_note = (
    "FullSilk\n"
    "Built with the Silk programming language and native macOS AppKit/TextKit.\n"
    "Icons derived from Material Icon Theme (MIT License).\n"
)
(build / "ThirdParty.txt").write_text(license_note)

with ZipFile(build / "Licenses.zip", "w", ZIP_DEFLATED, compresslevel=9) as zf:
    zf.write(Path("resources/icons/LICENSE-Material.txt"), "LICENSE-Material.txt")
    zf.write(build / "ThirdParty.txt", "ThirdParty.txt")
