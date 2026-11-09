#!/usr/bin/env python3
"""Render the original geometric FileTriage icon; requires Pillow only for regeneration."""
from pathlib import Path
import json
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
assets = ROOT / "Assets.xcassets"
output = assets / "AppIcon.appiconset"
output.mkdir(parents=True, exist_ok=True)
image = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)
draw.rounded_rectangle((55, 55, 969, 969), radius=204, fill="#173E34")
draw.rounded_rectangle((65, 65, 959, 959), radius=194, outline="#41685C", width=3)
draw.rounded_rectangle((239, 244, 633, 692), radius=38, fill="#427B67")
draw.rounded_rectangle((312, 296, 706, 736), radius=38, fill="#B2DAC7")
draw.rounded_rectangle((380, 350, 773, 780), radius=38, fill="#F2F8F3")
draw.rounded_rectangle((439, 422, 644, 438), radius=8, fill="#A3C5B6")
draw.rounded_rectangle((439, 471, 694, 487), radius=8, fill="#C6DCCF")
draw.rounded_rectangle((439, 520, 644, 536), radius=8, fill="#C6DCCF")
draw.ellipse((585, 617, 829, 861), fill="#173E34")
draw.ellipse((599, 631, 815, 847), fill="#85D7B2")
draw.line([(651, 738), (690, 777), (765, 701)], fill="#173E34", width=24, joint="curve")
images = []
for size in [16, 32, 128, 256, 512]:
    for scale in [1, 2]:
        filename = f"icon_{size}x{size}@{scale}x.png"
        image.resize((size * scale, size * scale), Image.Resampling.LANCZOS).save(output / filename)
        images.append({"idiom": "mac", "size": f"{size}x{size}", "scale": f"{scale}x", "filename": filename})
(output / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2), encoding="utf-8")
(assets / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2), encoding="utf-8")
print("Generated all 10 macOS app icon variants")
