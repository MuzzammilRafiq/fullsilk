"""Package the supplied artwork as a native macOS Assets.car icon catalog using sips + actool."""
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

build = Path(".build")
icon = build / "FullSilk.icon"
assets = icon / "Assets"
assets.mkdir(exist_ok=True, parents=True)
shutil.copyfile("resources/icons/icon.json", icon / "icon.json")

# Resize to 1024x1024 sRGB PNG using macOS native sips (no ImageMagick needed).
subprocess.run(
    [
        "sips",
        "-s",
        "format",
        "png",
        "-z",
        "1024",
        "1024",
        "resources/fullsilk-icon.png",
        "--out",
        str(assets / "Artwork.png"),
    ],
    check=True,
    stdout=subprocess.DEVNULL,
)


def compile_icon(source: Path, output: Path):
    subprocess.run(
        [
            "xcrun",
            "actool",
            str(source),
            "--compile",
            str(output),
            "--platform",
            "macosx",
            "--minimum-deployment-target",
            "15.0",
            "--app-icon",
            "FullSilk",
            "--standalone-icon-behavior",
            "all",
            "--output-partial-info-plist",
            str(output / "Icon.plist"),
            "--target-device",
            "mac",
            "--optimization",
            "space",
            "--output-format",
            "human-readable-text",
            "--warnings",
            "--errors",
        ],
        check=True,
    )


out = build / "icon-output"
out.mkdir(exist_ok=True, parents=True)
with tempfile.TemporaryDirectory(dir=build) as temp:
    root = Path(temp).resolve()
    compile_icon(icon.resolve(), root)
    rendered = root / "Rendered.iconset"
    subprocess.run(
        ["iconutil", "-c", "iconset", "-o", str(rendered), str(root / "FullSilk.icns")],
        check=True,
    )
    catalog = root / "Assets.xcassets"
    appicon = catalog / "FullSilk.appiconset"
    appicon.mkdir(parents=True)
    info = {"author": "xcode", "version": 1}
    (catalog / "Contents.json").write_text(json.dumps({"info": info}))
    images = []
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            size = f"{points}x{points}"
            name = f"icon_{size}" + ("@2x" if scale == 2 else "") + ".png"
            shutil.copyfile(rendered / name, appicon / name)
            images.append(dict(idiom="mac", filename=name, size=size, scale=f"{scale}x"))
    (appicon / "Contents.json").write_text(json.dumps(dict(info=info, images=images)))
    compile_icon(catalog, out.resolve())
    subprocess.run(["assetutil", "--validate-file", str(out / "Assets.car")], check=True)
