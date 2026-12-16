from pathlib import Path
from io import BytesIO
import cairosvg
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
svg = ROOT / 'assets' / 'vektor_icon.svg'
rendered = cairosvg.svg2png(url=str(svg), output_width=720, output_height=720)
mark = Image.open(BytesIO(rendered)).convert('RGBA')
foreground = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
foreground.alpha_composite(mark, ((1024 - mark.width)//2, (1024 - mark.height)//2))
foreground.save(ROOT / 'assets' / 'vektor_icon_foreground.png', optimize=True)
full = Image.new('RGBA', (1024, 1024), '#141a1b')
full.alpha_composite(foreground)
full.convert('RGB').save(ROOT / 'assets' / 'vektor_icon.png', optimize=True)
print('Vektor Android launcher icon assets generated.')
