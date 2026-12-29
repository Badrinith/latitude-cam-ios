"""Draws the App Store images from the app's own screens: python3 compose.py <shots folder> (shoot.sh fills it: phone/ and duo/).
A strip of film runs behind every phone and joins up from one image to the next. Its frames are cut from the app's viewfinder."""
import subprocess, sys, tempfile
from pathlib import Path
from PIL import Image
S = Path(sys.argv[1]).resolve(); OUT = Path(__file__).parent.parent; TMP = Path(tempfile.mkdtemp())
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
SET = [('viewfinder', 'The film is<br>the camera', 'red'), ('films', '24 films, live<br>in the viewfinder', 'black'),
       ('luts', 'Six LUTs, and<br>room for yours', 'white'), ('controls', 'Turn the scale,<br>feel each click', 'red'),
       ('video', '4K video on<br>the same films', 'black'), ('night', 'A film for<br>every light', 'white'),
       ('editor', 'Edit it all<br>with one dial', 'red'), ('roll', 'Every photo<br>lands on a roll', 'black')]
GROUND = dict(red=('#d9201a', '#fff', '#0b0b0b'), black=('#000', '#fff', '#262626'), white=('#fff', '#000', '#0b0b0b'))   # ground, type, film
VIEW = {'phone': (20, 262, 1300, 1700), 'duo': (22, 256, 1960, 1500)}   # the viewfinder inside each screen, clear of any words
for kind, box in VIEW.items():
    for n in ('viewfinder', 'films', 'luts', 'controls', 'night', 'video'): Image.open(S/kind/f'{n}.png').convert('RGB').crop((300, 280, 1000, 1780) if (kind, n) == ('phone', 'video') else (30, 460, 1955, 1420) if n == 'video' else (20, 590, 1300, 1868) if (kind, n) == ('phone', 'viewfinder') else (*box[:3], 1200) if (kind, n) == ('duo', 'controls') else (*box[:3], 1540) if kind == 'phone' else box).save(TMP/f'{kind}-{n}.jpg', quality=93)

def page(w, h, kind, shot, words, ground, frames, device, top, size, strip, name):
    """device: the phone's width; strip: the film's height; frames: [(picture, centre x, width)], all in parts of the image's width."""
    bg, ink, film = GROUND[ground]; iw, ih = Image.open(S/kind/f'{shot}.png').size
    dw = device*w; dh = dw*ih/iw; bez = dw*(.018 if kind == 'phone' else .011); r = dw*(.135 if kind == 'phone' else .035)
    dy = top*w; sh = strip*w; sy = dy+dh*(.385 if kind == 'phone' else .46)-sh/2; hole = sh*.085; pitch = w/round(w/(sh*.16))
    cells = ''.join(f'<img src="file://{TMP}/{kind}-{f}.jpg" style="left:{(c-fw/2)*w}px;width:{fw*w}px;top:{sh*.155}px;height:{sh*.69}px">' for f, c, fw in frames)
    svg = (f'<svg width="{w}" height="{sh}" style="position:absolute;left:0;top:0"><defs><pattern id="p" width="{pitch}" height="{sh}" patternUnits="userSpaceOnUse">'
           + ''.join(f'<rect x="{pitch*.24}" y="{y}" width="{pitch*.52}" height="{hole}" rx="{hole*.22}" fill="{bg}"/>' for y in (sh*.035, sh-sh*.035-hole)) + f'</pattern></defs><rect width="{w}" height="{sh}" fill="url(#p)"/></svg>')
    html = f'''<meta charset="utf-8"><style>*{{margin:0}}body{{width:{w}px;height:{h}px;overflow:hidden;background:{bg};position:relative}}
h1{{position:absolute;left:0;right:0;text-align:center;font:700 {size*w}px/1.02 "DIN Alternate";letter-spacing:-.015em;color:{ink}}}
.s{{position:absolute;left:0;top:{sy}px;width:{w}px;height:{sh}px;background:{film}}}.s img{{position:absolute;object-fit:cover;border-radius:{sh*.012}px}}
.d{{position:absolute;left:{(w-dw)/2-bez}px;top:{dy-bez}px;padding:{bez}px;border-radius:{r+bez}px;background:#050505;box-shadow:0 0 0 {max(2,dw*.0035)}px #6b6b6b,0 {dw*.03}px {dw*.09}px rgba(0,0,0,.45)}}
.d img{{display:block;width:{dw}px;height:{dh}px;border-radius:{r}px}}</style>
<h1 style="top:0;height:{dy-bez}px;display:flex;align-items:center;justify-content:center"><span>{words}</span></h1><div class="s">{svg}{cells}</div><div class="d"><img src="file://{S}/{kind}/{shot}.png"></div>'''
    f = TMP/'p.html'; f.write_text(html); png = TMP/'p.png'
    subprocess.run([CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files', f'--user-data-dir={TMP}/c', '--force-device-scale-factor=1',
                    f'--window-size={w},{h}', f'--screenshot={png}', f'file://{f}'], check=True, capture_output=True, timeout=60)
    i = Image.open(png).convert('RGB'); assert i.size == (w, h), (name, i.size)
    (OUT/name).parent.mkdir(exist_ok=True); i.save(OUT/name, quality=93, subsampling=0); print(name)

JOIN = ['controls', 'night', 'viewfinder', 'video', 'night', 'luts', 'controls', 'viewfinder', 'luts']   # the frame across each seam
for folder, w, h, kind, k in (('store-6.9', 1320, 2868, 'phone', dict(device=.74, top=.47, size=.118, strip=.44)), ('store-6.3', 1206, 2622, 'phone', dict(device=.74, top=.47, size=.118, strip=.44)),
                              ('store-duo', 2853, 2007, 'duo', dict(device=.72, top=.165, size=.052, strip=.32))):
    if len(sys.argv) > 2 and folder not in sys.argv[2:]: continue
    seam = .22 if kind == 'phone' else .24
    for n, (shot, words, ground) in enumerate(SET):
        if kind == 'duo': words = words.replace('<br>', ' ')
        page(w, h, kind, shot, words, ground, [(JOIN[n], 0, seam), (JOIN[n+1], 1, seam)], name=f'{folder}/{n+1:02}-{shot}.jpg', **k)
if len(sys.argv) < 3 or 'promo' in sys.argv[2:]:
    page(5244, 2950, 'duo', 'viewfinder', 'The film is the camera', 'red', [('luts', .1, .27), ('night', .9, .27)], device=.5, top=.16, size=.066, strip=.255, name='creative/header.png')   # App Store Connect takes the header as PNG only
    page(3840, 2560, 'phone', 'films', '24 films, live in the viewfinder', 'red', [('controls', .015, .235), ('viewfinder', .27, .235), ('night', .73, .235), ('video', .985, .235)], device=.33, top=.16, size=.064, strip=.4, name='creative/search.jpg')
