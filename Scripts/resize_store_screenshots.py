from pathlib import Path
from PIL import Image

source = Path("Assets/AppStore/Screenshots")
output = source / "AppStore"
output.mkdir(parents=True, exist_ok=True)

for path in source.glob("*.png"):
    image = Image.open(path).convert("RGB")
    target_size = (1067, 800)
    canvas = Image.new("RGB", (1280, 800), (32, 36, 42))
    canvas.paste(image.resize(target_size, Image.Resampling.LANCZOS), ((1280 - target_size[0]) // 2, 0))
    canvas.save(output / path.name, optimize=True)
