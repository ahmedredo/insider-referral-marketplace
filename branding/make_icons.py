"""Draws the ProLink logo (the "classic link": two chain links on a navy tile) and writes every icon the
app, the website and the stores need. Run from the repository root:  python branding/make_icons.py

The drawing matches branding/prolink-logo.svg (a 110 x 110 design grid). Each image is drawn 4x larger and
scaled down, for smooth edges.
"""
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
NAVY = (11, 18, 32, 255)        # #0B1220
TEAL = (44, 197, 178, 255)      # #2CC5B2, the app's brand colour (dark theme)
LIGHT = (232, 255, 249, 255)    # #E8FFF9
SS = 4                          # supersampling

# On the 110-unit grid: two links 50 x 24 (stroke 9), centred on the diagonal, turned 45 degrees.
LINKS = [((43, 67), TEAL), ((67, 43), LIGHT)]


def _draw_links(img: Image.Image, ox: float, oy: float, unit: float) -> None:
    for (cx, cy), colour in LINKS:
        layer = Image.new('RGBA', img.size, (0, 0, 0, 0))
        x, y = ox + cx * unit, oy + cy * unit
        # PIL draws the outline inside the box; the SVG stroke is centred on the path, so grow the box by half
        hw, hh, w = (25 + 4.5) * unit, (12 + 4.5) * unit, 9 * unit
        ImageDraw.Draw(layer).rounded_rectangle((x - hw, y - hh, x + hw, y + hh), radius=hh, outline=colour, width=round(w))
        img.alpha_composite(layer.rotate(45, resample=Image.BICUBIC, center=(x, y)))


def logo(size: int, *, tile: str = 'rounded', art: float = 1.0, background=None) -> Image.Image:
    """tile: 'rounded' (transparent corners), 'square' (full bleed, for iOS and the stores) or 'none' (links only).
    art: how much of the image the 110-unit design spans (smaller = more padding)."""
    s = size * SS
    img = Image.new('RGBA', (s, s), background or (0, 0, 0, 0))
    span = s * art
    unit = span / 110
    o = (s - span) / 2
    if tile == 'rounded':
        ImageDraw.Draw(img).rounded_rectangle((o, o, o + span - 1, o + span - 1), radius=26 * unit, fill=NAVY)
    elif tile == 'square':
        ImageDraw.Draw(img).rectangle((0, 0, s, s), fill=NAVY)
    _draw_links(img, o, o, unit)
    return img.resize((size, size), Image.LANCZOS)


def save(img: Image.Image, path: Path, opaque: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    (img.convert('RGB') if opaque else img).save(path)
    print('wrote', path.relative_to(ROOT), img.size)


def main() -> None:
    res = ROOT / 'mobile/android/app/src/main/res'
    # Android, older launchers: the rounded tile
    for d, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        save(logo(px, art=0.92), res / f'mipmap-{d}/ic_launcher.png')
    # Android 8+: adaptive icon = navy background + the links inside the 66 dp safe circle of a 108 dp canvas
    for d, px in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
        save(logo(px, tile='none', art=72 / 108), res / f'mipmap-{d}/ic_launcher_foreground.png')

    # iOS: full-bleed squares with no transparency (iOS rounds the corners itself)
    ios = ROOT / 'mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for f in ios.glob('Icon-App-*.png'):
        pt, scale = re.match(r'Icon-App-([\d.]+)x[\d.]+@(\d)x\.png', f.name).groups()
        save(logo(round(float(pt) * int(scale)), tile='square'), f, opaque=True)

    # Website: favicon (16/32/48) and the home-screen icon for iPhones
    web = ROOT / 'web/public'
    logo(256, art=1.0).save(web / 'favicon.ico', sizes=[(16, 16), (32, 32), (48, 48)])
    print('wrote web/public/favicon.ico')
    save(logo(180, tile='square'), web / 'apple-touch-icon.png', opaque=True)

    # Stores
    store = ROOT / 'branding/store'
    save(logo(512, tile='square'), store / 'google-play-icon-512.png', opaque=True)
    save(logo(1024, tile='square'), store / 'app-store-icon-1024.png', opaque=True)
    save(feature_graphic(), store / 'google-play-feature-1024x500.png', opaque=True)
    save(logo(1024, art=1.0), ROOT / 'branding/prolink-logo-1024.png')


def font(name: str, px: int) -> ImageFont.FreeTypeFont:
    for f in (name, 'arialbd.ttf' if 'b' in name else 'arial.ttf'):
        try:
            return ImageFont.truetype(f'C:/Windows/Fonts/{f}', px)
        except OSError:
            continue
    return ImageFont.load_default(px)


def feature_graphic() -> Image.Image:
    """Google Play's 1024 x 500 banner: the links, the name and the slogan on navy."""
    w, h = 1024, 500
    img = Image.new('RGBA', (w * SS, h * SS), NAVY)
    mark = logo(300, tile='none', art=1.0).resize((300 * SS, 300 * SS), Image.LANCZOS)
    img.alpha_composite(mark, (90 * SS, 100 * SS))
    d = ImageDraw.Draw(img)
    x = 430 * SS
    d.text((x, 128 * SS), 'Pro', font=font('segoeuib.ttf', 110 * SS), fill=LIGHT)
    pro_w = d.textlength('Pro', font=font('segoeuib.ttf', 110 * SS))
    d.text((x + pro_w, 128 * SS), 'Link', font=font('segoeuib.ttf', 110 * SS), fill=TEAL)
    d.text((x, 280 * SS), 'Get help from people', font=font('seguisb.ttf', 42 * SS), fill=LIGHT)
    d.text((x, 332 * SS), 'inside the company.', font=font('seguisb.ttf', 42 * SS), fill=TEAL)
    d.text((x, 396 * SS), 'CV reviews · Guidance · Referrals', font=font('segoeui.ttf', 28 * SS), fill=(160, 174, 192, 255))
    return img.resize((w, h), Image.LANCZOS)


if __name__ == '__main__':
    main()
