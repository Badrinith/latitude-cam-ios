# Writes the chosen Barrel icon into the app: light, dark and tinted, every size, and the launch icon. Run: python3 build.py
import io, pathlib, re
from PIL import Image
from playwright.sync_api import sync_playwright
src = open('gen.py').read(); exec(src[:src.index('ICON={}')])        # band(), scale(), svg()
OUT = pathlib.Path('../../Latitude2/App/Assets.xcassets')

def art(small, mode):
    n1, n2, ticks, w = (6, 5, 6, 62) if small else (11, 9, 12, 40)     # fewer, wider ribs and a wider line where pixels are few
    line = '#fff' if mode == 'tinted' else A
    metal = '' if mode == 'light' else 'filter:brightness(.42) contrast(1.15)' if mode == 'dark' else 'filter:brightness(.38)'
    black = '' if mode == 'light' else 'filter:brightness(.7)'
    marks = '#1a1b1d' if mode == 'light' else '#f2f2f0'
    layer = lambda f, h: f'<div style="position:absolute;inset:0;{f}">{h}</div>'
    return (layer(metal, band(240, 330, 'metal') + band(870, 170, 'metal')) + layer(black, band(-10, 250, 'black', n1) + band(570, 300, 'black', n2))
            + scale(400, 150, ticks, marks, 3 if small else 4)
            + svg(f'<defs><filter id=f><feGaussianBlur stdDeviation=10 /></filter></defs><rect x={512-w/2-3} y=240 width={w+6} height=330 rx=6 fill="{line}" filter="url(#f)" opacity=.6 />'
                  f'<rect x={512-w/2} y=240 width={w} height=330 fill="{line}"/>'))

with sync_playwright() as p:
    g = p.chromium.launch(channel='chrome').new_page(viewport={'width': 1024, 'height': 1024}); pics = {}
    for mode in ('light', 'dark', 'tinted'):
        for small in (False, True):
            g.set_content(f'<body style="margin:0;background:#000;overflow:hidden">{art(small, mode)}</body>')
            im = Image.open(io.BytesIO(g.screenshot())).convert('RGB')
            pics[mode, small] = im.convert('L').convert('RGB') if mode == 'tinted' else im
for f in (OUT / 'AppIcon.appiconset').glob('*.png'):
    mode = 'dark' if 'Dark' in f.name else 'tinted' if 'Tinted' in f.name else 'light'
    m = re.search(r'(\d+)pt@(\d)x', f.name); px = int(m[1]) * int(m[2]) if m else 1024
    pics[mode, px < 90].resize((px, px), Image.LANCZOS).save(f)
pics['light', False].resize((312, 312), Image.LANCZOS).save(OUT / 'LaunchIcon.imageset/LaunchIcon.png')
sheet = Image.new('RGB', (1000, 420), '#808488')
for i, mode in enumerate(('light', 'dark', 'tinted')):
    sheet.paste(pics[mode, False].resize((280, 280), Image.LANCZOS), (30 + i * 320, 20))
    for px, x in ((60, 0), (87, 80), (40, 190)): sheet.paste(pics[mode, True].resize((px, px), Image.LANCZOS), (30 + i * 320 + x, 315))
sheet.save('/private/tmp/claude-501/s/537832797605/scratchpad/icon/final.png')
