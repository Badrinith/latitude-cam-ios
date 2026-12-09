"""Build the Latitude 2 design-direction pages.

    python3 design/directions/build.py

Writes NN-slug.html, icons/NN-slug.svg and index.html next to this file. Every page is self-contained
(system fonts only, inline SVG, placeholder imagery drawn in SVG). Stops before writing if any text colour
pair in any direction fails WCAG AA.
"""
import math, os
from directions import D

OUT = os.path.dirname(os.path.abspath(__file__))

# ---------- contrast ----------------------------------------------------------------------------------

def lum(h):
    h = h.lstrip("#"); c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]

def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)

PAIRS = [("fg", "bg", 4.5, "Text on background"), ("fg", "surf", 4.5, "Text on surface"), ("fg", "surf2", 4.5, "Text on raised surface"),
         ("mut", "bg", 4.5, "Secondary text on background"), ("mut", "surf", 4.5, "Secondary text on surface"),
         ("acct", "bg", 4.5, "Accent text on background"), ("acct", "surf", 4.5, "Accent text on surface"),
         ("onacc", "acc", 4.5, "Text on lit control"), ("clip", "bg", 3.0, "Clip mark on background")]

def checks(t):
    rows = [(lbl, a, b, ratio(t[a], t[b]), need) for a, b, need, lbl in PAIRS]
    if not t.get("outline"):
        rows.append(("Lit control against background", "acc", "bg", ratio(t["acc"], t["bg"]), 3.0))
    else:
        rows.append(("Lit control outline (fg) against background", "fg", "bg", ratio(t["fg"], t["bg"]), 3.0))
    return rows

bad = [(d["name"], m, r[0], round(r[3], 2)) for d in D for m in ("dark", "light") for r in checks(d[m]) if r[3] < r[4]]
assert not bad, f"WCAG failures: {bad}"

# ---------- shared pieces -----------------------------------------------------------------------------

DEFS = """<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>
<linearGradient id="gSky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2D4E74"/><stop offset=".58" stop-color="#E8A25C"/><stop offset="1" stop-color="#F6D29A"/></linearGradient>
<linearGradient id="gWater" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6E8497"/><stop offset="1" stop-color="#26343F"/></linearGradient>
<linearGradient id="gChrome" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F4F4F2"/><stop offset=".5" stop-color="#9C9C98"/><stop offset="1" stop-color="#E2E2DE"/></linearGradient>
</defs></svg>"""

def scene(sun=290, cls="", style=""):
    # Generic placeholder landscape; never a real photograph.
    return (f'<svg class="sc {cls}" style="{style}" viewBox="0 0 400 300" preserveAspectRatio="xMidYMid slice" aria-hidden="true">'
            f'<rect width="400" height="300" fill="url(#gSky)"/><circle cx="{sun}" cy="172" r="24" fill="#FFF1C9"/>'
            '<path d="M0 190L60 150L120 175L200 118L270 168L330 140L400 176V300H0Z" fill="#6E6A84"/>'
            '<path d="M0 222Q90 182 170 212T400 202V300H0Z" fill="#3E4A3C"/><rect y="238" width="400" height="62" fill="url(#gWater)"/>'
            '<path d="M38 238l11-44 11 44zM62 238l8-32 8 32z" fill="#26302A"/></svg>')

FILM = {  # CSS filters standing in for stock looks on the placeholder scene
    "Gold 200": "sepia(.28) saturate(1.25) hue-rotate(-8deg)", "Portrait 160": "saturate(.8) brightness(1.06) contrast(.92)",
    "Portrait 400": "saturate(.9) brightness(1.03)", "Ultra 400": "saturate(1.45) contrast(1.1)", "Vivid 100": "saturate(1.6) contrast(1.18)",
    "Mint 400": "hue-rotate(14deg) saturate(.85) brightness(1.05)", "Hamp 400": "grayscale(1) contrast(1.15)", "Velvet 50": "saturate(1.7) contrast(1.25)",
    "Tungsten 500": "hue-rotate(28deg) saturate(.9) brightness(.95)", "Instant 600": "sepia(.18) contrast(.82) brightness(1.1)",
}
FAMILY_COL = {"Colour negative": "#FFC400", "Cinema": "#E8432D", "Slide": "#2F6BFF", "B&W": "#E9E9E9", "Instant": "#19B5A5"}

G = {  # 24 x 24 line glyphs, drawn with the direction's stroke width and cap
    "camera": '<path d="M3.5 8h3.2l1.8-2.8h7l1.8 2.8h3.2v11h-17z"/><circle cx="12" cy="13.2" r="3.6"/>',
    "aperture": '<circle cx="12" cy="12" r="9"/><path d="M9 6.8h6l3 5.2-3 5.2H9l-3-5.2z"/>',
    "focus": '<path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/><circle cx="12" cy="12" r="2"/>',
    "wb": '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.3 5.3l2.1 2.1M16.6 16.6l2.1 2.1M5.3 18.7l2.1-2.1M16.6 7.4l2.1-2.1"/>',
    "film": '<path d="M5 5h10v15H5zM15 8h4v9h-4M8 3v2M12 3v2M7 9h6"/>',
    "roll": '<path d="M3 6h18v12H3zM3 9h18M3 15h18M6 6v3M10 6v3M14 6v3M18 6v3M6 15v3M10 15v3M14 15v3M18 15v3"/>',
    "recipe": '<path d="M6 3h9l3 3v15H6zM9 10h6M9 14h6M9 18h4"/>',
    "develop": '<path d="M9 3h6M10 3v6L5 19.5h14L14 9V3M7.5 14.5h9"/>',
    "share": '<path d="M12 3v12M8 7l4-4 4 4M5 11v9h14v-9"/>',
    "compare": '<path d="M4 5h16v14H4zM12 3v18"/><path d="M4 5h8v14H4z" fill="currentColor" stroke="none" opacity=".35"/>',
    "undo": '<path d="M9 14L4 9l5-5M4 9h10a6 6 0 010 12h-3"/>',
    "redo": '<path d="M15 14l5-5-5-5M20 9H10a6 6 0 000 12h3"/>',
    "settings": '<path d="M4 6.5h9M17.5 6.5H20M4 12h3M11.5 12H20M4 17.5h11M19.5 17.5h.5"/><circle cx="15.2" cy="6.5" r="2.2"/><circle cx="9.2" cy="12" r="2.2"/><circle cx="17.2" cy="17.5" r="2.2"/>',
    "swap": '<path d="M5 8h14l-3.5-3.5M19 16H5l3.5 3.5"/>',
    "check": '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    "lock": '<path d="M6.5 11h11v9h-11zM9 11V8a3 3 0 016 0v3"/>',
    "chev": '<path d="M9 5l7 7-7 7"/>', "back": '<path d="M15 5l-7 7 7 7"/>', "close": '<path d="M6 6l12 12M18 6L6 18"/>',
    "layers": '<path d="M12 3l9 5-9 5-9-5zM3 13l9 5 9-5"/>', "storage": '<path d="M4 6h16v5H4zM4 13h16v5H4zM7 8.5h.01M7 15.5h.01"/>',
    "haptic": '<path d="M9 4h6v16H9zM5 8v8M19 8v8M2 10v4M22 10v4"/>', "info": '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.01"/>',
    "display": '<path d="M7 3h10v18H7zM10 18h4"/>', "nocam": '<path d="M3.5 8h3.2l1.8-2.8h7l1.8 2.8h3.2v11h-17zM3 3l18 18"/>',
}

def gl(name, size=24, cls=""):
    return f'<svg class="gl {cls}" width="{size}" height="{size}" viewBox="0 0 24 24" aria-hidden="true">{G[name]}</svg>'

# ---------- icons -------------------------------------------------------------------------------------

def latitude_icon(i, variant="default", size=1024):
    """Liquid Glass icon: a lens whose front element is a glass sphere showing only parallels; one amber
    parallel is the horizon. A knurled barrel with a focus scale and an amber index mark makes it a camera lens.
    variant: default | dark | tinted | clear. Below 60 pt the detail drops to barrel, rim and amber line."""
    C, R, K = 512, 282, .3
    small = size < 60
    if small: R = 300
    pal = {"default": dict(bg=("#24406E", "#060A12"), rim=("#fff", .85, .08, .45), par="#fff", pa=.32, amb="#FFB057", core="#FFE3B0", glass=.09, bar="#121A28", knurl="#33435F", tick="#AEB9C9"),
           "dark":    dict(bg=("#0B0F17", "#000000"), rim=("#fff", .55, .05, .25), par="#fff", pa=.2, amb="#FFB057", core="#FFE3B0", glass=.06, bar="#0C0E12", knurl="#262A31", tick="#8A9099"),
           "tinted":  dict(bg=("#121417", "#050506"), rim=("#9CC8FF", .7, .1, .35), par="#9CC8FF", pa=.28, amb="#CFE5FF", core="#FFFFFF", glass=.06, bar="#14171C", knurl="#2E3C4E", tick="#9CC8FF"),
           "clear":   dict(bg=None, rim=("#fff", .9, .15, .5), par="#fff", pa=.4, amb="#FFFFFF", core="#FFFFFF", glass=.16, bar="rgba(255,255,255,.16)", knurl="rgba(255,255,255,.42)", tick="#FFFFFF")}[variant]
    def par(lat):  # (centre y, rx, ry) of a parallel seen from a little above the equator
        a = math.radians(lat); rx = R * math.cos(a); return C - R * math.sin(a) * .94, rx, rx * K
    def arc(lat, front):
        y, rx, ry = par(lat)
        return f"M{C-rx:.1f} {y:.1f}A{rx:.1f} {ry:.1f} 0 0 {0 if front else 1} {C+rx:.1f} {y:.1f}"
    rc, r1, r2, r3 = pal["rim"]
    o = ['<defs>']
    if pal["bg"]:
        o.append(f'<linearGradient id="{i}b" x1=".2" y1="0" x2=".8" y2="1"><stop offset="0" stop-color="{pal["bg"][0]}"/><stop offset="1" stop-color="{pal["bg"][1]}"/></linearGradient>')
    o.append(f'<linearGradient id="{i}r" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{rc}" stop-opacity="{r1}"/><stop offset=".55" stop-color="{rc}" stop-opacity="{r2}"/><stop offset="1" stop-color="{rc}" stop-opacity="{r3}"/></linearGradient>'
             f'<radialGradient id="{i}g" cx=".5" cy=".78" r=".75"><stop offset="0" stop-color="#fff" stop-opacity="{pal["glass"]*1.8}"/><stop offset="1" stop-color="#fff" stop-opacity="{pal["glass"]*.3}"/></radialGradient>'
             f'<radialGradient id="{i}w" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="{pal["amb"]}" stop-opacity=".55"/><stop offset="1" stop-color="{pal["amb"]}" stop-opacity="0"/></radialGradient>'
             f'<filter id="{i}f" x="-.2" y="-.6" width="1.4" height="2.2"><feGaussianBlur stdDeviation="{6 if small else 14}"/></filter>'
             f'<clipPath id="{i}c"><circle cx="{C}" cy="{C}" r="{R}"/></clipPath></defs>')
    o.append(f'<rect width="1024" height="1024" fill="url(#{i}b)"/>' if pal["bg"] else '')
    # lens barrel: smooth inner band with the focus scale, knurled outer grip, amber index mark at 12 o'clock
    o.append(f'<circle cx="{C}" cy="{C}" r="{R+50}" fill="none" stroke="{pal["bar"]}" stroke-width="{108 if small else 100}"/>')
    if small:
        o.append(f'<circle cx="{C}" cy="{C}" r="{R+72}" fill="none" stroke="{pal["knurl"]}" stroke-width="52" stroke-dasharray="14 16"/>')
    else:
        o.append(f'<circle cx="{C}" cy="{C}" r="{R+74}" fill="none" stroke="{pal["knurl"]}" stroke-width="48" stroke-dasharray="7 9"/>'
                 f'<circle cx="{C}" cy="{C}" r="{R+100}" fill="none" stroke="url(#{i}r)" stroke-width="4"/>'
                 f'<circle cx="{C}" cy="{C}" r="{R+48}" fill="none" stroke="#000" stroke-opacity=".35" stroke-width="3"/>')
        for k in range(-7, 8):
            if k == 0: continue
            x1, y1 = polar(C, C, R + 14, k * 9); x2, y2 = polar(C, C, R + (38 if k % 3 == 0 else 28), k * 9)
            o.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{pal["tick"]}" stroke-opacity=".7" stroke-width="{6 if k % 3 == 0 else 4}" stroke-linecap="round"/>')
    t = 30 if small else 20
    o.append(f'<path d="M{C} {C-R-12}l{t} {-t*1.5}h{-2*t}z" fill="{pal["amb"]}"/>')
    o.append(f'<circle cx="{C}" cy="{C}" r="{R}" fill="url(#{i}g)"/>')
    y, rx, ry = par(-24)
    o.append(f'<g clip-path="url(#{i}c)"><ellipse cx="{C}" cy="{y+ry*1.6:.1f}" rx="{rx*.95:.1f}" ry="{ry*2.4:.1f}" fill="url(#{i}w)"/>')
    if not small:
        for lat in (58, 32, 6, -50):
            o.append(f'<path d="{arc(lat, False)}" fill="none" stroke="{pal["par"]}" stroke-opacity="{pal["pa"]*.35:.2f}" stroke-width="5"/>'
                     f'<path d="{arc(lat, True)}" fill="none" stroke="{pal["par"]}" stroke-opacity="{pal["pa"]}" stroke-width="7" stroke-linecap="round"/>')
        o.append(f'<path d="{arc(-24, False)}" fill="none" stroke="{pal["amb"]}" stroke-opacity=".14" stroke-width="6"/>')
    o.append('</g>')
    w = 70 if small else 30
    o.append(f'<path d="{arc(-24, True)}" fill="none" stroke="{pal["amb"]}" stroke-width="{w*2.2}" opacity=".55" filter="url(#{i}f)"/>'
             f'<path d="{arc(-24, True)}" fill="none" stroke="{pal["amb"]}" stroke-width="{w}"/>'
             f'<path d="{arc(-24, True)}" fill="none" stroke="{pal["core"]}" stroke-width="{w*.32:.0f}" opacity=".9"/>')
    o.append(f'<circle cx="{C}" cy="{C}" r="{R}" fill="none" stroke="url(#{i}r)" stroke-width="{30 if small else 12}"/>')
    if not small:
        o.append(f'<path d="M{C-R*.74:.0f} {C-R*.3:.0f}A{R*.82:.0f} {R*.82:.0f} 0 0 1 {C-R*.3:.0f} {C-R*.74:.0f}" fill="none" stroke="#fff" stroke-opacity="{.32 if variant != "dark" else .2}" stroke-width="12" stroke-linecap="round"/>')
    return "".join(o)

def icon(d, variant="default", size=1024):
    i = f"i{d['n']}{variant}{'s' if size < 60 else ''}"; s = d["slug"]
    if s == "glass":
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="Latitude 2 icon, {d["name"]} direction">{latitude_icon(i, variant, size)}</svg>'
    body = {
     "instrument": f'''<defs><radialGradient id="{i}a" cx=".35" cy=".3" r=".9"><stop offset="0" stop-color="#4A4E55"/><stop offset="1" stop-color="#111214"/></radialGradient></defs>
<rect width="1024" height="1024" fill="url(#{i}a)"/><circle cx="512" cy="540" r="352" fill="none" stroke="#8D9096" stroke-width="64" stroke-dasharray="7 11"/>
<circle cx="512" cy="540" r="300" fill="#1B1C1F"/><circle cx="512" cy="540" r="300" fill="none" stroke="#3A3D42" stroke-width="4"/>
{''.join(f'<line x1="512" y1="262" x2="512" y2="{292 if k%3 else 312}" stroke="#ECEAE4" stroke-width="{6 if k%3 else 10}" transform="rotate({k*15} 512 540)"/>' for k in range(-6,7))}
<path d="M512 150l34 60h-68z" fill="#F2A93B"/><line x1="512" y1="540" x2="640" y2="330" stroke="#F2A93B" stroke-width="18" stroke-linecap="round"/><circle cx="512" cy="540" r="34" fill="#ECEAE4"/>''',
     "slab": f'''<rect width="1024" height="1024" fill="#FFE600"/><rect x="132" y="132" width="760" height="760" fill="none" stroke="#000" stroke-width="56"/>
<rect x="132" y="612" width="760" height="56" fill="#000"/><text x="190" y="560" font-family="Arial Black,Helvetica Neue,sans-serif" font-weight="900" font-size="330" fill="#000">L2</text>''',
     "raster": f'''<rect width="1024" height="1024" fill="#FFFFFF"/><circle cx="430" cy="590" r="270" fill="#0A0A0A"/><path d="M430 590V320A270 270 0 0 1 700 590Z" fill="#E3170A"/>
<rect x="96" y="586" width="832" height="8" fill="#0A0A0A"/><rect x="760" y="140" width="128" height="128" fill="#E3170A"/>''',
     "safelight": f'''<defs><radialGradient id="{i}g"><stop offset="0" stop-color="#FF5A4D"/><stop offset=".45" stop-color="#B3170C"/><stop offset="1" stop-color="#0A0505" stop-opacity="0"/></radialGradient></defs>
<rect width="1024" height="1024" fill="#0A0505"/><circle cx="512" cy="470" r="420" fill="url(#{i}g)"/><circle cx="512" cy="470" r="150" fill="#FF3B2F"/>
<rect x="0" y="720" width="1024" height="10" fill="#FF3B2F"/><text x="512" y="880" text-anchor="middle" font-family="Menlo,monospace" font-size="92" fill="#FF9C8F" letter-spacing="20">2</text>''',
     "glass": "",
     "rangefinder": f'''<defs><pattern id="{i}p" width="18" height="18" patternUnits="userSpaceOnUse"><rect width="18" height="18" fill="#1B1917"/><circle cx="9" cy="9" r="4" fill="#24211E"/></pattern>
<linearGradient id="{i}c" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F4F4F2"/><stop offset=".5" stop-color="#9C9C98"/><stop offset="1" stop-color="#E2E2DE"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#{i}p)"/><rect y="150" width="1024" height="300" fill="url(#{i}c)"/><rect y="440" width="1024" height="10" fill="#6B6A66"/>
<rect x="180" y="215" width="210" height="150" rx="16" fill="#151617"/><rect x="640" y="230" width="140" height="120" rx="14" fill="#151617"/><rect x="200" y="232" width="60" height="30" rx="8" fill="#5A6E80" opacity=".6"/>
<circle cx="512" cy="740" r="150" fill="#C9A35B"/><circle cx="512" cy="740" r="150" fill="none" stroke="#7A5A1E" stroke-width="10" stroke-dasharray="4 10"/><circle cx="512" cy="740" r="46" fill="#1B1917"/>''',
     "folio": f'''<rect width="1024" height="1024" fill="#F4EFE6"/><text x="512" y="760" text-anchor="middle" font-family="Didot,Bodoni 72,serif" font-size="720" fill="#1C1915">L</text>
<rect x="150" y="820" width="724" height="14" fill="#7A1E26"/><text x="512" y="200" text-anchor="middle" font-family="Didot,Bodoni 72,serif" font-style="italic" font-size="86" fill="#7A1E26">No. 2</text>''',
     "carton": f'''<rect width="1024" height="1024" fill="#FFC400"/><path d="M0 700L700 0H880L0 880Z" fill="#E8432D"/><path d="M0 880L880 0H1024V40L40 1024H0Z" fill="#2F6BFF"/>
<circle cx="680" cy="680" r="210" fill="#FFFFFF"/><text x="680" y="770" text-anchor="middle" font-family="Futura,Trebuchet MS,sans-serif" font-weight="800" font-size="270" fill="#121212">2</text>''',
     "scope": f'''<defs><filter id="{i}f"><feGaussianBlur stdDeviation="8"/></filter></defs><rect width="1024" height="1024" fill="#050807"/>
{''.join(f'<line x1="{x}" y1="0" x2="{x}" y2="1024" stroke="#12301F" stroke-width="4"/><line x1="0" y1="{x}" x2="1024" y2="{x}" stroke="#12301F" stroke-width="4"/>' for x in range(128,1024,128))}
<path id="{i}w" d="M80 700C200 700 230 420 330 420S430 640 520 640 620 260 720 260 840 600 944 600" fill="none" stroke="#3DFF9A" stroke-width="22" stroke-linecap="round"/>
<use href="#{i}w" filter="url(#{i}f)" opacity=".8"/><line x1="80" y1="300" x2="944" y2="300" stroke="#FF5577" stroke-width="8" stroke-dasharray="24 16"/>''',
     "pebble": f'''<defs><radialGradient id="{i}c" cx=".38" cy=".32" r=".8"><stop offset="0" stop-color="#FFA08C"/><stop offset="1" stop-color="#D9533C"/></radialGradient>
<filter id="{i}s" x="-.3" y="-.3" width="1.6" height="1.6"><feDropShadow dx="0" dy="36" stdDeviation="40" flood-color="#5A3A2C" flood-opacity=".35"/></filter></defs>
<rect width="1024" height="1024" fill="#EDE8E3"/><ellipse cx="512" cy="530" rx="320" ry="290" fill="url(#{i}c)" filter="url(#{i}s)"/>
<circle cx="512" cy="530" r="118" fill="#2B2622"/><circle cx="512" cy="530" r="118" fill="none" stroke="#F7F4F0" stroke-width="14"/><circle cx="470" cy="488" r="26" fill="#F7F4F0" opacity=".7"/>''',
    }[s]
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="Latitude 2 icon, {d["name"]} direction">{body}</svg>'

def iconbox(d, size, variant="default", cls=""):
    return f'<span class="ib {cls}" style="width:{size}px;height:{size}px">{icon(d, variant, size)}</span>'

# ---------- controls ----------------------------------------------------------------------------------

KEYS = [("Speed", "1/125"), ("ISO", "400"), ("ƒ", "1.8"), ("Focus", "AF"), ("WB", "5600")]

def key(d, lab, val, on=False, style=""):
    return f'<div class="key kv-{d["keys"]}{" on" if on else ""}" style="{style}" role="button" aria-label="{lab} {val}"><i>{lab}</i><b>{val}</b></div>'

def polar(cx, cy, r, a):
    a = math.radians(a); return cx + r * math.sin(a), cy - r * math.cos(a)

def lens(d, cx, cy, r):
    k = d["shutter"]; inner = f'<div class="lz">{scene(200)}</div>'
    if k == "square":
        return f'<div class="abs shut sh-square" style="left:{cx-r}px;top:{cy-r}px;width:{2*r}px;height:{2*r}px">{inner}</div>'
    return f'<div class="abs shut sh-{k}" style="left:{cx-r}px;top:{cy-r}px;width:{2*r}px;height:{2*r}px" role="button" aria-label="Release: rest to lock, press to shoot">{inner}</div>'

def dial_arc(d):
    cx, cy, R1, R2 = 195, 215, 176, 205
    p = lambda r, a: "%.1f %.1f" % polar(cx, cy, r, a)
    band = f'M{p(R2,-74)}A{R2} {R2} 0 0 1 {p(R2,74)}L{p(R1,74)}A{R1} {R1} 0 0 0 {p(R1,-74)}Z'
    s = [f'<path d="{band}" class="band"/>']
    if d["knurl"]:
        for k in range(-72, 73, 3):
            x1, y1 = polar(cx, cy, R2 - 7, k); x2, y2 = polar(cx, cy, R2, k)
            s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="kn"/>')
    vals = ["1/15", "1/30", "1/60", "1/125", "1/250", "1/500", "1/1000"]
    for j, v in enumerate(vals):
        a = (j - 3) * 17; x, y = polar(cx, cy, 186, a)
        s.append(f'<text x="{x:.1f}" y="{y:.1f}" transform="rotate({a} {x:.1f} {y:.1f})" class="{"tv on" if j == 3 else "tv"}">{v}</text>')
        for m in (1, 2):
            if j < 6:
                b = a + m * 17 / 3
                if d["slug"] == "pebble":
                    x1, y1 = polar(cx, cy, R1 + 4, b); s.append(f'<circle cx="{x1:.1f}" cy="{y1:.1f}" r="1.6" class="tk"/>')
                else:
                    x1, y1 = polar(cx, cy, R1, b); x2, y2 = polar(cx, cy, R1 + 6, b)
                    s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="tk"/>')
    s.append('<path d="M195 9l-7-9h14z" class="idx"/>')
    keys = "".join(key(d, l, v, i == 0, "left:%.0fpx;top:%.0fpx" % (polar(195, 845, 138, a)[0] - 29, polar(195, 845, 138, a)[1] - 22))
                   for i, ((l, v), a) in enumerate(zip(KEYS, (-62, -31, 0, 31, 62))))
    return f'<svg class="abs dial glass0" style="left:0;top:630px" width="390" height="214" viewBox="0 0 390 214">{"".join(s)}</svg>{keys}{lens(d,195,777,33)}'

def dial_ruler(d, drum=False):
    vals = ["1/15", "1/30", "1/60", "1/125", "1/250", "1/500", "1/1000"]
    s = []
    if drum:
        for j, v in enumerate(vals):
            th = (j - 3) * 26; x = 195 + 165 * math.sin(math.radians(th)); c = math.cos(math.radians(th))
            s.append(f'<span class="dv{" on" if j == 3 else ""}" style="left:{x:.0f}px;transform:translateX(-50%) scaleX({c:.2f});opacity:{.35 + .65 * c:.2f}">{v}</span>')
        body = f'<div class="abs drum" style="left:8px;right:8px;top:638px;height:50px">{"".join(s)}<i class="ix"></i></div>'
    else:
        t = []
        for k in range(-24, 25):
            x = 195 + k * 24 / 1
            if not -2 < x < 392: continue
            major = k % 3 == 0
            t.append(f'<line x1="{x}" y1="{26 if major else 36}" x2="{x}" y2="50" class="{"tm" if major else "tk"}"/>')
            if major and 0 <= k // 3 + 3 < 7:
                t.append(f'<text x="{x}" y="17" class="{"tv on" if k == 0 else "tv"}">{vals[k // 3 + 3]}</text>')
        t.append('<line x1="195" y1="22" x2="195" y2="54" class="idxl"/>')
        body = f'<svg class="abs ruler" style="left:0;top:636px" width="390" height="56" viewBox="0 0 390 56">{"".join(t)}</svg>'
    keys = "".join(key(d, l, v, i == 0, f"left:{14 + i*74}px;top:698px;width:66px") for i, (l, v) in enumerate(KEYS))
    return body + keys + lens(d, 195, 779, 30)

def dial_segment(d):
    segs = "".join(f'<i class="{"f" if k < 7 else ""}{" cur" if k == 6 else ""}"></i>' for k in range(13))
    keys = "".join(key(d, l, v, i == 0, f"left:{12 + i*74}px;top:700px;width:68px") for i, (l, v) in enumerate(KEYS))
    return (f'<div class="abs segv" style="left:14px;top:628px"><b>1/125</b><i class="lab">Shutter speed</i></div>'
            f'<div class="abs seg" style="left:13px;top:676px">{segs}</div>' + keys + lens(d, 195, 782, 28))

def meter(d, h=300):
    bars = [14, 22, 30, 40, 52, 60, 66, 58, 48, 40, 30, 22, 30, 18]
    rows = "".join(f'<rect x="0" y="{k*20}" width="{b/66*22:.1f}" height="14" rx="1.5" class="{"mc" if k < 2 else "mb"}"/>' for k, b in enumerate(bars))
    return (f'<div class="abs meter" style="left:10px;top:40px"><svg width="22" height="{h-20}" viewBox="0 0 22 280">{rows}'
            '<line x1="0" y1="37" x2="22" y2="37" class="ml"/></svg><span class="mcl">2.1%</span></div>')

def readings(top, left=12, right=12):
    return (f'<div class="abs read" style="left:{left}px;right:{right}px;top:{top}px"><span>1/125</span><span>ƒ1.8</span><span>ISO 400<em>A</em></span><span>5600 K</span><span>EV −⅓</span></div>')

def statusbar():
    return '<div class="sb"><span>9:41</span><span class="bt"><i></i></span></div><div class="island"></div>'

def under(inner):
    """The screen a sheet opened from, dimmed behind it."""
    return f'<div class="abs under" aria-hidden="true">{inner}</div><i class="abs scrim"></i>'

def camera(d):
    dial = {"arc": dial_arc, "ruler": dial_ruler, "drum": lambda d: dial_ruler(d, True), "segment": dial_segment}[d["dial"]](d)
    return (f'<div class="abs bd">{scene()}</div>{statusbar()}'
            f'<div class="abs pill" style="top:54px">Gold 200 · Frame 12 · RAW + HEIF</div>'
            f'<div class="abs frame" style="top:100px;height:520px">{scene(cls="vf")}{meter(d)}{readings(482)}</div>'
            + dial)

def duo(d):
    cx, cy = 880, 600; s = []
    p = lambda r, a: "%.1f %.1f" % (cx - r * math.cos(math.radians(a)), cy - r * math.sin(math.radians(a)))
    s.append(f'<path d="M{p(272,0)}A272 272 0 0 1 {p(272,90)}L{p(236,90)}A236 236 0 0 0 {p(236,0)}Z" class="band"/>')
    vals = ["1/30", "1/60", "1/125", "1/250", "1/500"]
    for j, v in enumerate(vals):
        a = 14 + j * 15.5; x, y = (cx - 254 * math.cos(math.radians(a)), cy - 254 * math.sin(math.radians(a)))
        s.append(f'<text x="{x:.1f}" y="{y:.1f}" transform="rotate({a-90} {x:.1f} {y:.1f})" class="{"tv on" if j == 2 else "tv"}">{v}</text>')
    if d["knurl"]:
        for k in range(2, 89, 3):
            x1, y1 = cx - 265 * math.cos(math.radians(k)), cy - 265 * math.sin(math.radians(k)); x2, y2 = cx - 272 * math.cos(math.radians(k)), cy - 272 * math.sin(math.radians(k))
            s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="kn"/>')
    keys = ""
    for i, ((l, v), a) in enumerate(zip(KEYS, (10, 28, 46, 64, 82))):
        x, y = cx - 188 * math.cos(math.radians(a)), cy - 188 * math.sin(math.radians(a))
        keys += key(d, l, v, i == 0, f"left:{x-24:.0f}px;top:{y-24:.0f}px;width:48px;height:48px;border-radius:50%;padding:0")
    return (f'<div class="abs bd">{scene()}</div><div class="abs frame" style="left:0;top:0;width:800px;height:600px">{scene(cls="vf")}{meter(d)}'
            f'{readings(556, 12, 330)}</div><div class="abs pill" style="top:16px;left:400px">Gold 200 · Frame 12 · RAW + HEIF</div>'
            f'<svg class="abs dial" style="left:0;top:0" width="880" height="600" viewBox="0 0 880 600">{"".join(s)}</svg>{keys}'
            f'<div class="abs key kv-{d["keys"]} sw44" style="left:826px;top:12px;width:44px;height:44px;padding:0" role="button" aria-label="Move dial to the left">{gl("swap",22)}</div>'
            + lens(d, 822, 542, 42) + '<i class="abs fold"></i>')

def slider(d, lab, val, v, grad=None, kind=None, start=50):
    """start: where the fill begins, in % (50 for +/- values, 0 for a level like Haptic strength)."""
    k = kind or d["slider"]; x = 50 + v * 50
    trk = f' style="background:{grad}"' if grad else ""
    if k == "track":
        lo, hi = sorted((start, x)); fill = "" if grad else f'<i class="fl" style="left:{lo}%;width:{hi-lo}%"></i>'
        inner = f'<i class="tr"{trk}></i>{fill}<i class="kb" style="left:{x}%"></i>'
    elif k == "ruler":
        inner = f'<i class="ru"{trk}></i><i class="nd" style="left:{x}%"></i>'
    elif k == "bar":
        lo, hi = sorted((start, x)); fill = "" if grad else f'<i class="fl" style="left:{lo}%;width:{hi-lo}%"></i>'
        inner = f'<i class="bx"{trk}></i>{fill}<i class="bm" style="left:{x}%"></i>'
    else:
        inner = f'<i class="dt"{trk}></i><i class="dm" style="left:{x}%"></i>'
    return (f'<div class="sl sl-{k}" role="slider" aria-label="{lab}" aria-valuetext="{val}"><div class="slh"><span class="lab">{lab}</span>'
            f'<span class="sv">{val}</span></div><div class="slt">{inner}</div></div>')

GROUPS = ["Film", "Light", "Curve", "Colour", "Mixer", "Grade", "Detail", "Optics", "Crop", "Masks", "Effects", "Retouch"]
HUES = ["#E5484D", "#F27A2E", "#F5C542", "#4CB15B", "#2DB5B0", "#3E7BFA", "#8E5CF7", "#E05BB5"]
HUE_N = ["Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta"]

def wheel(d, name, val, dx, dy, col):
    k = d["wheel"]
    return (f'<div class="wh"><div class="wd wd-{k}"><i class="pk" style="left:calc(50% + {dx}px);top:calc(50% + {dy}px);background:{col}"></i>'
            f'{"<i class=cl style=--a:" + str(round(math.degrees(math.atan2(dy, dx)) , 1)) + "deg;width:" + str(round(math.hypot(dx, dy))) + "px></i>" if k == "cross" else ""}</div>'
            f'<span class="lab">{name}</span><span class="wv">{val}</span></div>')

def editor(d, panel):
    act = {"light": "Light", "mixer": "Mixer", "grade": "Grade"}[panel]
    grp = "".join(f'<span class="g{" on" if g == act else ""}"{f" style=margin-left:-{(GROUPS.index(act)-2)*62}px" if i == 0 and GROUPS.index(act) > 2 else ""}>{g}</span>' for i, g in enumerate(GROUPS))  # scroll the active group into view
    if panel == "light":
        body = "".join(slider(d, *a) for a in [("Exposure", "+0.30", .15), ("Contrast", "+12", .12), ("Highlights", "−40", -.4),
                                               ("Shadows", "+25", .25), ("Whites", "0", 0), ("Blacks", "−8", -.08)])
    elif panel == "mixer":
        sw = "".join(f'<span class="sw sw-{d["swatch"]}{" on" if i == 1 else ""}" style="background:{c}" role="button" aria-label="{n}"></span>' for i, (c, n) in enumerate(zip(HUES, HUE_N)))
        body = (f'<div class="swr">{sw}</div><div class="swl"><span class="lab">Orange</span><span class="lab">OKLCH · brightness held</span></div>'
                + slider(d, "Hue", "+8", .16, "linear-gradient(90deg,#E5484D,#F27A2E,#F5C542)")
                + slider(d, "Saturation", "−15", -.3, "linear-gradient(90deg,#8A8A8A,#F27A2E)")
                + slider(d, "Brightness", "+5", .1, "linear-gradient(90deg,#3B2110,#F27A2E,#FFD9BF)")
                + '<p class="p note">Skin sits in orange. Keep brightness here and change hue freely.</p>')
    else:
        body = (f'<div class="whr">{wheel(d,"Shadows","H 205 · S 14",-14,8,"#4F7FD6")}{wheel(d,"Midtones","H 30 · S 6",6,-5,"#D6A05A")}'
                f'{wheel(d,"Highlights","H 48 · S 10",14,-10,"#EBC86A")}</div>' + slider(d, "Balance", "−10", -.1) + slider(d, "Blending", "50", 0))
    return (f'{statusbar()}<div class="abs tb" style="top:52px">{btn_icon("close","Close")}<span class="tbm">{btn_icon("undo","Undo")}{btn_icon("redo","Redo")}'
            f'{btn_icon("compare","Hold to compare")}</span><span class="tbs acct">Save</span></div>'
            f'<div class="abs pic" style="top:104px">{scene(240, style="filter:" + FILM["Gold 200"])}</div>'
            f'<div class="abs grp grp-{d["groups"]}" style="top:404px">{grp}</div><div class="abs pnl" style="top:458px">{body}</div>'
            f'<div class="abs btm" style="top:768px"><span>Recipes</span><span>Copy</span><span>Paste</span><span>Reset</span></div>')

def btn_icon(g, label):
    return f'<span class="bi" role="button" aria-label="{label}">{gl(g,22)}</span>'

def stock(d, name, iso, on=False, fam="Colour negative"):
    k = d["stock"]; ph = scene(220, style="filter:" + FILM.get(name, "none"))
    col = FAMILY_COL[fam]
    if k == "canister":
        inner = f'<span class="sp sp-c">{ph}</span><b>{name}</b><i class="lab">ISO {iso}</i>'
    elif k == "strip":
        inner = f'<span class="sp sp-s"><span class="hol"></span>{ph}<span class="hol"></span></span><b>{name}</b><i class="lab">ISO {iso}</i>'
    elif k == "box":
        inner = f'<span class="sp sp-b"><span class="bb" style="background:{col}">{iso}</span>{ph}</span><b>{name}</b><i class="lab">{fam}</i>'
    elif k == "square":
        inner = f'<span class="sp sp-q">{ph}<em>{name}</em></span><i class="lab">ISO {iso}</i>'
    else:
        inner = f'<span class="sp sp-r">{ph}</span><b>{name}</b><i class="lab">ISO {iso}</i>'
    ck = f'<i class="ck">{gl("check", 14)}</i>' if on else ""
    return f'<div class="stk{" on" if on else ""}" role="button" aria-label="{name}"{' aria-pressed="true"' if on else ""}>{ck}{inner}</div>'

def picker(d):
    fams = "".join(f'<span class="chip{" on" if i == 0 else ""}">{f} <em>{n}</em></span>' for i, (f, n) in enumerate([("Colour negative", 8), ("Cinema", 2), ("Slide", 4), ("B&W", 5), ("Instant", 2)]))
    cards = "".join(stock(d, n, i, n == "Gold 200") for n, i in [("Gold 200", 200), ("Portrait 160", 160), ("Portrait 400", 400), ("Ultra 400", 400), ("Vivid 100", 100), ("Mint 400", 400)])
    return (f'{under(camera(d))}{statusbar()}<div class="abs sheet" style="top:236px"><i class="grab"></i>'
            f'<div class="ttl" style="font-size:28px">Film</div><div class="lab" style="margin-top:4px">21 stocks · in the style of, not a match</div>'
            f'<div class="chips">{fams}</div><div class="stks">{cards}</div>{slider(d, "Strength", "80%", .6)}'
            f'<div class="btn" style="margin-top:12px">Use for this roll</div></div>')

ROLLS = [("Roll 04", "Gold 200", 24, "3 Dec", 290), ("Roll 03", "Hamp 400", 36, "28 Nov", 120), ("Roll 02", "Velvet 50", 12, "21 Nov", 340), ("Roll 01", "Tungsten 500", 18, "14 Nov", 60)]

def gallery(d):
    k = d["gallery"]; items = []
    for i, (n, f, c, dt, sun) in enumerate(ROLLS):
        ph = lambda s=sun, f=f: scene(s, style="filter:" + FILM[f])
        meta = f'<span class="lab">{f}<br>{c} frames · {dt}</span>'
        if k == "grid":
            items.append(f'<div class="rc"><span class="rcp">{ph()}</span><b>{n}</b>{meta}</div>')
        elif k == "list":
            th = "".join(f'<span class="rt">{scene(sun + j * 40, style="filter:" + FILM[f])}</span>' for j in range(3))
            items.append(f'<div class="row rl"><span class="rts">{th}</span><span class="rlt"><b>{n}</b>{meta}</span>{gl("chev",18)}</div>')
        elif k == "sheet":
            fr = "".join(f'<span class="sf">{scene(sun + j * 50, style="filter:" + FILM[f])}<em>{j+1:02d}</em></span>' for j in range(4))
            items.append(f'<div class="rs"><div class="rsh"><b>{n}</b>{meta}</div><div class="strip">{fr}</div></div>')
        else:
            cls = "sx big" if i == 0 else "sx"
            items.append(f'<div class="{cls}"><span class="rcp">{ph()}</span><b>{n}</b>{meta}</div>')
    return (f'{statusbar()}<div class="abs hd" style="top:56px"><div><div class="ttl">Rolls</div><div class="lab">4 rolls · 1.2 GB</div></div>'
            f'<span class="hdb">{btn_icon("settings","Settings")}{btn_icon("camera","Camera")}</span></div>'
            f'<div class="abs gal gal-{k}" style="top:150px">{"".join(items)}</div>')

def roll(d):
    fr = ""
    for j in range(15):
        dot = '<i class="cd" aria-label="Lost highlights"></i>' if j in (3, 10) else ""
        fr += f'<span class="cf">{scene(60 + (j * 37) % 300, style="filter:" + FILM["Gold 200"])}{dot}<em>{j+1:02d}</em></span>'
    return (f'{statusbar()}<div class="abs hd" style="top:52px">{btn_icon("back","Rolls")}<div style="flex:1;margin-left:6px"><div class="ttl" style="font-size:28px">Roll 04</div>'
            f'<div class="lab">Gold 200 · 24 frames · 3 Dec</div></div>{btn_icon("develop","The negative")}</div>'
            f'<div class="abs cleg lab" style="top:138px"><i class="cd"></i>Lost highlights</div>'
            f'<div class="abs cs{" sp" if d["gallery"] == "sheet" else ""}" style="top:166px">{fr}</div>'
            f'<div class="abs two" style="top:742px"><span class="btn sec">{gl("share",20)} Share recipe</span><span class="btn">Develop roll</span></div>')

def toggle(on=True):
    return f'<span class="tg{" on" if on else ""}" role="switch" aria-checked="{str(on).lower()}"><i></i></span>'

def settings(d):
    def row(g, t, v="", tg=None):
        right = toggle(tg) if tg is not None else f'<span class="rv">{v}</span>{gl("chev",16)}'
        return f'<div class="sr">{gl(g,22)}<span class="st">{t}</span>{right}</div>'
    return (f'{statusbar()}<div class="abs hd" style="top:56px"><div class="ttl">Settings</div></div><div class="abs set" style="top:130px">'
            f'<div class="grpbox">{row("aperture","Controls","Dial right")}{row("layers","Saved layers","RAW + HEIF")}{row("film","Film and develop","Gold 200")}</div>'
            f'<div class="grpbox">{row("display","Display and HDR","HDR on")}{row("haptic","Haptics and sound","Medium")}{row("storage","Storage","1.2 GB")}</div>'
            f'<div class="grpbox">{row("info","About","2.0 (114)")}</div></div>')

def export(d):
    dest = "".join(f'<span{" class=on" if i == 0 else ""}>{t}</span>' for i, t in enumerate(["Web", "Wide colour", "HDR", "Print"]))
    def row(t, v): return f'<div class="sr"><span class="st">{t}</span><span class="rv">{v}</span>{gl("chev",16)}</div>'
    return (f'{under(editor(d, "light"))}{statusbar()}<div class="abs sheet" style="top:190px"><i class="grab"></i>'
            f'<div class="ttl" style="font-size:28px">Export</div><div class="lab" style="margin-top:4px">1 frame · Roll 04 / 12</div>'
            f'<div class="segc" style="margin-top:18px">{dest}</div><div class="grpbox" style="margin-top:14px">{row("Format","HEIF 10-bit")}{row("Size","12 MP")}{row("Fit colours","Perceptual")}</div>'
            f'<div class="oor"><div class="slh"><span class="lab">Out of range after render</span><span class="sv">0.8%</span></div><div class="oorb"><i style="width:8%"></i></div></div>'
            f'<p class="p" style="margin:12px 2px">The negative is always kept. Export makes a copy.</p>'
            f'<div class="btn" style="margin-top:10px">Export</div><div class="btn sec" style="margin-top:10px">{gl("share",20)} Share</div></div>')

def splash(d):
    if d["slug"] == "glass":
        # Spec: the photo, with one glass card.
        sb = statusbar().replace('class="sb"', 'class="sb tsb"')
        return (f'<div class="abs tph">{scene()}</div>{sb}<div class="abs glass tcard scard">{iconbox(d,104)}<div class="ttl wm">Latitude <span class="acct">2</span></div>'
                f'<div class="lab">One renderer · every negative kept</div></div>')
    return (f'{statusbar()}<div class="abs spl">{iconbox(d,120)}<div class="ttl wm">Latitude <span class="acct">2</span></div>'
            f'<div class="lab">One renderer · every negative kept</div></div>')

def tour(d, step):
    if step == 1:
        ill = (f'<svg width="300" height="220" viewBox="0 0 300 220"><path d="M30 200A140 140 0 0 1 270 200" class="tvar" stroke-width="34" fill="none"/>'
               + "".join(f'<line x1="{150+122*math.sin(math.radians(a)):.1f}" y1="{214-122*math.cos(math.radians(a)):.1f}" x2="{150+108*math.sin(math.radians(a)):.1f}" y2="{214-108*math.cos(math.radians(a)):.1f}" class="tk"/>' for a in range(-60, 61, 10))
               + '<path d="M95 70Q150 40 205 70" class="arr"/><path d="M198 58l9 13-15 3" class="arr"/><path d="M150 82l-7-10h14z" class="idx"/></svg>')
        h, b = "Turn the ring", "Tap a key — speed, ISO, aperture, focus or white balance — then turn the glass ring. It ticks each third of a stop."
    elif step == 2:
        ill = f'<div class="tl">{lens(d,0,0,0).replace("left:0px;top:0px;width:0px;height:0px","position:relative;width:150px;height:150px")}<span class="lab tla">Rest · locks</span><span class="lab tlb">Press · shoots</span></div>'
        h, b = "Rest, then press the lens", "Resting a finger locks exposure and focus. Press to take the picture. The lens shows the centre, magnified."
    else:
        ill = f'<div class="tc">{gl("camera",88)}</div>'
        h, b = "Allow the camera", "Latitude needs the camera to take pictures. There is no account, and your photos stay on this iPhone."
    dots = "".join(f'<i class="{"on" if s == step else ""}"></i>' for s in (1, 2, 3))
    foot = "One payment. No subscription." if step == 3 else "Skip"
    if d["slug"] == "glass":
        # Spec: a full-bleed photo with one glass card; glass page dots, the current one amber.
        sb = statusbar().replace('class="sb"', 'class="sb tsb"')
        return (f'<div class="abs tph">{scene()}</div>{sb}'
                f'<div class="abs till tgill" style="top:96px;left:0;right:0">{ill}</div>'
                f'<div class="abs glass tcard"><div class="lab">{step} of 3</div><div class="ttl" style="font-size:28px">{h}</div><p class="p">{b}</p>'
                f'<div class="glass tdots" role="img" aria-label="Page {step} of 3">{dots}</div><div class="btn">{"Allow camera" if step == 3 else "Next"}</div>'
                + (f'<div class="tfoot lab">{foot}</div>' if step == 3 else f'<div class="tskip" role="button">{foot}</div>') + '</div>')
    return (f'{statusbar()}<div class="abs tour"><div class="lab">{step} of 3</div><div class="till">{ill}</div><div class="ttl" style="font-size:31px">{h}</div>'
            f'<p class="p">{b}</p><div class="dots">{dots}</div><div class="btn">{"Allow camera" if step == 3 else "Next"}</div>'
            f'<div class="lab" style="text-align:center;margin-top:12px">{"One payment. No subscription." if step == 3 else "Skip"}</div></div>')

def phone(inner, cap, cls=""):
    return f'<figure class="pf"><div class="ph"><div class="scr {cls}">{inner}<i class="home"></i></div></div><figcaption>{cap}</figcaption></figure>'

def duo_frame(d, cap):
    return f'<figure class="pf"><div class="ph duo"><div class="scr duos">{duo(d)}</div></div><figcaption>{cap}</figcaption></figure>'

def assets(d):
    empt = lambda g, t, p, b: f'<div class="emp">{gl(g,44)}<div class="ttl" style="font-size:22px">{t}</div><p class="p">{p}</p>{b}</div>'
    badges = ['<span class="bdg">AUTO</span>', f'<span class="bdg">{gl("lock",12)}HELD</span>', '<span class="bdg out">FIXED</span>', '<span class="bdg">CARD</span>',
              '<span class="bdg out"><i class="cd"></i>Lost highlights</span>', '<span class="bdg">RAW</span>', '<span class="bdg">48 MP</span>', '<span class="bdg">HDR</span>',
              '<span class="bdg on">Frame 12</span>', '<span class="bdg out">Not calibrated</span>', '<span class="bdg">ΔE 1.8 avg · 4.2 max</span>',
              '<span class="bdg clip">2.1% clipped</span>', '<span class="bdg out">In the style of</span>', '<span class="bdg">Modelled on · stage B</span>']
    glyphs = "".join(f'<span class="gc">{gl(g,28)}<i class="lab">{g}</i></span>' for g in ["camera", "aperture", "focus", "wb", "film", "roll", "recipe", "develop", "share", "compare", "undo", "settings", "swap", "layers", "lock"])
    return (f'<div class="board scr0"><div class="bc"><div class="lab">Empty states</div><div class="emps">'
            + empt("roll", "No rolls yet", "Take a picture and it lands here, with its negative.", '<span class="btn">Open camera</span>')
            + empt("nocam", "Camera is off", "Latitude can't see through the lens until you allow it.", '<span class="btn sec">Open Settings</span>')
            + empt("recipe", "No recipes", "Save an edit as a recipe to use it on any frame, or paste one a friend shared.", '<span class="btn sec">Paste recipe</span>')
            + f'</div></div><div class="bc"><div class="lab">Badges</div><div class="bdgs">{"".join(badges)}</div>'
            f'<div class="lab" style="margin-top:22px">Glyphs · {d["gw"]} pt stroke, {d["cap"]} caps</div><div class="gls">{glyphs}</div></div>'
            f'<div class="bc"><div class="lab">Recipe notice</div><div class="notice"><div class="nt">Recipe added</div><p class="p">“Golden hour” is in your recipes. It uses Gold 200 at 80% with a warm grade.</p>'
            f'<div class="nb"><span>View</span><span class="acct">OK</span></div></div>'
            f'<div class="notice warn" style="margin-top:14px"><div class="nt">Can\'t use this recipe</div><p class="p">It was made in a newer version of Latitude. Update to use it.</p>'
            f'<div class="nb one"><span class="acct">OK</span></div></div></div></div>')

# ---------- CSS ---------------------------------------------------------------------------------------

BASE = r"""
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--fg);font-family:var(--fb);transition:background .2s}
.page{max-width:1500px;margin:0 auto;padding:40px 36px 80px}
a{color:var(--acct)}
.top{display:flex;gap:16px;align-items:center;justify-content:space-between;flex-wrap:wrap}
.mode{display:flex;border:1px solid var(--line);border-radius:999px;padding:3px;background:var(--surf)}
.mode button{min-width:88px;min-height:44px;border:0;border-radius:999px;background:transparent;color:var(--fg);font:600 15px var(--fb);cursor:pointer}
.mode button[aria-pressed=true]{background:var(--acc);color:var(--onacc);outline:var(--olw) solid var(--fg);outline-offset:calc(var(--olw) * -1)}
.mode button:focus-visible,.back:focus-visible{outline:3px solid var(--acct);outline-offset:2px}
.back{display:inline-flex;align-items:center;min-height:44px;color:var(--mut);text-decoration:none;font-size:15px}
h1.ttl{font-size:64px;margin:14px 0 6px;line-height:1}
.num{font:600 14px var(--fm);color:var(--acct);letter-spacing:.1em}
.lede{font-size:20px;line-height:1.5;max-width:860px;color:var(--fg);margin:10px 0 0}
.tag{font-size:17px;color:var(--mut);margin:0}
section{margin-top:56px}
section>h2{font:600 13px var(--fm);letter-spacing:.14em;text-transform:uppercase;color:var(--mut);border-top:1px solid var(--line);padding-top:16px;margin:0 0 20px}
.row3{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:28px}
.card{background:var(--surf);border:1px solid var(--line);border-radius:calc(var(--r) * .7 + 4px);padding:22px}
.pal{display:grid;grid-template-columns:repeat(auto-fill,minmax(64px,1fr));gap:8px;margin:10px 0 16px}
.pal span{display:flex;flex-direction:column;justify-content:flex-end;height:72px;border-radius:8px;padding:6px;font:500 11px var(--fm);border:1px solid rgba(127,127,127,.25)}
.ct{width:100%;border-collapse:collapse;font-size:13px}
.ct td{padding:5px 4px;border-top:1px solid var(--line)}
.ct td:nth-child(2){font-family:var(--fm);text-align:right}
.ok{color:var(--acct);font-weight:700}
.fl2 li{margin:0 0 10px;line-height:1.5}
.tsamp div{margin:6px 0}
.phones{display:flex;flex-wrap:wrap;gap:28px;align-items:flex-start}
.pf{margin:0;display:flex;flex-direction:column;align-items:center;gap:10px}
.pf figcaption{font:500 13px var(--fb);color:var(--mut);max-width:240px;text-align:center}
.ph{display:inline-block;padding:11px;background:#0B0B0C;border-radius:58px;box-shadow:0 0 0 1px #2A2A2E,0 24px 50px rgba(0,0,0,.3);zoom:var(--z,.56)}
.ph.duo{border-radius:40px}
.scr{position:relative;width:390px;height:844px;overflow:hidden;border-radius:47px;background:var(--bg);color:var(--fg);font-family:var(--fb);font-size:17px;isolation:isolate}
.scr.duos{width:880px;height:600px;border-radius:30px}
.abs{position:absolute}
.sc{display:block;width:100%;height:100%}
.sb{position:absolute;top:0;left:0;right:0;height:50px;display:flex;justify-content:space-between;align-items:center;padding:14px 34px 0 38px;font:600 16px -apple-system,system-ui,sans-serif;z-index:5;text-transform:none}
.bt i{display:inline-block;width:25px;height:12px;border:1.5px solid currentColor;border-radius:4px;position:relative}
.bt i::after{content:"";position:absolute;inset:1.5px 5px 1.5px 1.5px;background:currentColor;border-radius:1.5px}
.island{position:absolute;top:11px;left:50%;width:124px;height:36px;margin-left:-62px;border-radius:20px;background:#000;z-index:6}
.home{position:absolute;bottom:8px;left:50%;width:136px;height:5px;margin-left:-68px;border-radius:3px;background:var(--fg);opacity:.55;z-index:9}
.lab{font:600 11px/1.25 var(--fm);letter-spacing:.08em;text-transform:uppercase;color:var(--mut);font-style:normal}
.ttl{font:700 34px/1.1 var(--fd);color:var(--fg)}
.p{font-size:16px;line-height:1.45;color:var(--mut);margin:0}
.acct{color:var(--acct)}
.gl{fill:none;stroke:currentColor;stroke-width:var(--gw);stroke-linecap:var(--cap);stroke-linejoin:round;flex:none}
.btn{display:flex;gap:8px;align-items:center;justify-content:center;min-height:50px;border-radius:var(--r);background:var(--acc);color:var(--onacc);font-weight:600;font-size:17px;outline:var(--olw) solid var(--fg);outline-offset:calc(var(--olw) * -1)}
.btn.sec{background:var(--surf2);color:var(--fg);outline:0}
.bi{display:inline-flex;align-items:center;justify-content:center;width:44px;height:44px;border-radius:var(--r);color:var(--fg)}
/* camera */
.bd{inset:0;filter:var(--bdf);transform:scale(1.2)}
.under{inset:0;background:var(--bg);overflow:hidden}.under .sb,.under .home{display:none}.scrim{inset:0;background:rgba(0,0,0,.4)}
.frame{left:0;width:390px;overflow:hidden}
.pill{left:50%;transform:translateX(-50%);height:32px;padding:0 14px;display:flex;align-items:center;border-radius:999px;background:var(--surf);color:var(--fg);font:600 12px var(--fm);letter-spacing:.04em;white-space:nowrap;border:var(--bw) solid var(--line)}
.meter{padding:6px;border-radius:8px;background:rgba(0,0,0,.5);display:flex;flex-direction:column;align-items:center;gap:6px}
.meter .mb{fill:rgba(255,255,255,.75)}.meter .mc{fill:var(--clipd)}.meter .ml{stroke:var(--clipd);stroke-width:1.5;stroke-dasharray:3 2}
.mcl{font:700 11px var(--fm);color:var(--clipd)}
.read{height:30px;display:flex;justify-content:space-between;align-items:center;padding:0 10px;border-radius:8px;background:rgba(0,0,0,.55);color:#fff;font:500 13px var(--fm)}
.read em{font-style:normal;font-size:9px;vertical-align:super;color:var(--accd);margin-left:2px}
.dial .band{fill:var(--surf);stroke:var(--line);stroke-width:var(--bw)}
.dial .kn{stroke:var(--mut);stroke-width:1.2;opacity:.6}
.dial .tk,.ruler .tk{stroke:var(--mut);stroke-width:1.2}
.ruler .tm{stroke:var(--fg);stroke-width:1.6}
.tv{font:500 11px var(--fm);fill:var(--mut);text-anchor:middle;dominant-baseline:middle}
.tv.on{fill:var(--acct);font-weight:700;font-size:13px}
.idx{fill:var(--acct)}.idxl{stroke:var(--acct);stroke-width:2.5}
.key{position:absolute;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;width:58px;height:44px;padding:0 4px;background:var(--surf);color:var(--fg);border:var(--bw) solid var(--line);border-radius:var(--r)}
.key i{font:600 10.5px var(--fm);letter-spacing:.05em;text-transform:uppercase;color:var(--mut);font-style:normal}
.key b{font:600 14px var(--fm)}
.key.on{background:var(--acc);color:var(--onacc);outline:var(--olw) solid var(--fg);outline-offset:calc(var(--olw) * -1)}
.key.on i{color:inherit;opacity:.8}
.kv-pill{border-radius:22px}.kv-round{border-radius:22px}
.kv-text{background:transparent!important;border:0;box-shadow:none!important}
.kv-text.on{background:transparent!important;color:var(--acct);outline:0;border-bottom:2px solid var(--acct);border-radius:0}
.kv-text.on i{color:var(--acct)}
.kv-tab{border-radius:2px;background:transparent}
.sw44{color:var(--fg)}
.shut{border-radius:50%;overflow:hidden;display:flex;align-items:center;justify-content:center}
.lz{position:absolute;inset:0;overflow:hidden;border-radius:inherit}
.lz .sc{width:300%;height:300%;margin:-100% 0 0 -100%}
.sh-chrome{background:linear-gradient(180deg,#F4F4F2,#8F8F8B 55%,#E2E2DE);padding:7px;box-shadow:0 2px 8px rgba(0,0,0,.45)}
.sh-chrome .lz{inset:7px;box-shadow:inset 0 3px 8px rgba(0,0,0,.7)}
.sh-lens{background:var(--surf);border:var(--bw) solid var(--line)}
.sh-lens .lz{inset:6px;box-shadow:inset 0 2px 10px rgba(0,0,0,.6)}
.sh-ring{border:3px solid var(--fg)}.sh-ring .lz{inset:5px}
.sh-disc{background:var(--acc);outline:var(--olw) solid var(--fg)}.sh-disc .lz{inset:9px}
.sh-square{border-radius:0;background:var(--acc)}.sh-square .lz{inset:7px;border-radius:0}
.drum{border-radius:var(--r);background:linear-gradient(90deg,var(--bg),var(--surf2) 50%,var(--bg));border:var(--bw) solid var(--line);overflow:hidden}
.drum .dv{position:absolute;top:0;bottom:0;display:flex;align-items:center;font:600 16px var(--fd);color:var(--mut);white-space:nowrap}
.drum .dv.on{color:var(--acct);font-size:20px}
.drum .ix{position:absolute;left:50%;top:0;bottom:0;width:2px;margin-left:-1px;background:var(--acct);opacity:.7}
.segv{display:flex;align-items:baseline;gap:10px}.segv b{font:700 36px/1 var(--fd)}
.seg{display:flex;gap:4px}.seg i{width:24px;height:16px;background:var(--surf2)}.seg i.f{background:var(--acct)}.seg i.cur{outline:2px solid var(--fg);outline-offset:2px}
.fold{left:440px;top:0;bottom:0;width:2px;background:linear-gradient(90deg,rgba(0,0,0,.25),rgba(255,255,255,.12));pointer-events:none}
/* editor */
.tb{left:8px;right:12px;height:44px;display:flex;align-items:center;justify-content:space-between}
.tbm{display:flex;gap:4px}.tbs{font-weight:600;font-size:17px;min-width:44px;min-height:44px;display:flex;align-items:center}
.pic{left:0;width:390px;height:292px;overflow:hidden}
.grp{left:0;right:0;height:44px;display:flex;gap:6px;padding:0 12px;overflow:hidden;white-space:nowrap;align-items:center}
.grp .g{display:inline-flex;align-items:center;min-height:44px;padding:0 12px;font-size:15px;font-weight:600;color:var(--mut);flex:none}
.grp .g.on{color:var(--fg)}
.grp-chips .g{min-height:44px;border-radius:999px;background:var(--surf)}.grp-chips .g.on{background:var(--acc);color:var(--onacc);outline:var(--olw) solid var(--fg)}
.grp-caps .g{text-transform:uppercase;font:600 12px var(--fm);letter-spacing:.1em}.grp-caps .g.on{color:var(--acct);box-shadow:inset 0 -2px 0 var(--acct)}
.grp-tabs{gap:0}.grp-tabs .g{border:var(--bw) solid var(--line);margin-right:-1px}.grp-tabs .g.on{background:var(--acc);color:var(--onacc)}
.grp-text .g.on{color:var(--acct);box-shadow:inset 0 -2px 0 var(--acct)}
.grp-serif .g{font-family:var(--fb);font-weight:400;font-size:17px}.grp-serif .g.on{color:var(--acct);box-shadow:inset 0 -1px 0 var(--acct)}
.pnl{left:16px;right:16px}
.btm{left:8px;right:8px;height:44px;display:flex;justify-content:space-around;align-items:center}
.btm span{min-height:44px;display:flex;align-items:center;padding:0 10px;font-size:15px;font-weight:600;color:var(--fg)}
.sl{height:50px}
.slh{display:flex;justify-content:space-between;align-items:baseline;height:20px}
.sv{font:600 14px var(--fm);color:var(--fg)}
.slt{position:relative;height:28px}
.slt i{position:absolute;display:block}
.tr{left:0;right:0;top:12px;height:var(--trk);margin-top:calc(var(--trk) / -2 + 2px);border-radius:999px;background:var(--surf2)}
.fl{top:12px;height:var(--trk);margin-top:calc(var(--trk) / -2 + 2px);background:var(--acct);border-radius:999px}
.kb{top:2px;width:var(--knob);height:var(--knob);margin-left:calc(var(--knob) / -2);border-radius:50%;background:var(--fg);box-shadow:0 1px 4px rgba(0,0,0,.35)}
.ru{left:0;right:0;top:6px;height:18px;background:repeating-linear-gradient(90deg,var(--mut) 0 1px,transparent 1px 9px) 0 100%/100% 9px no-repeat,repeating-linear-gradient(90deg,var(--fg) 0 1.5px,transparent 1.5px 45px) 0 100%/100% 18px no-repeat}
.nd{top:0;width:3px;height:28px;margin-left:-1.5px;background:var(--acct);border-radius:2px}
.bx{left:0;right:0;top:2px;height:24px;background:var(--surf2);border:var(--bw) solid var(--line)}
.sl-bar .fl{top:2px;height:24px;margin:0;border-radius:0}
.bm{top:-2px;width:4px;height:32px;margin-left:-2px;background:var(--fg)}
.dt{left:0;right:0;top:13px;border-top:2px dotted var(--mut)}
.dm{top:6px;width:16px;height:16px;margin-left:-8px;background:var(--acct);transform:rotate(45deg)}
.swr{display:flex;justify-content:space-between;height:52px;align-items:center}
.sw{width:36px;height:36px;flex:none;position:relative}
.sw::after{content:"";position:absolute;inset:-4px}
.sw-circle{border-radius:50%}.sw-square{border-radius:calc(var(--r) * .3)}
.sw.on{outline:2.5px solid var(--fg);outline-offset:3px}
.swl{display:flex;justify-content:space-between;margin:4px 0 8px}
.note{font-size:14px;margin-top:6px}
.whr{display:flex;justify-content:space-between;margin:6px 0 8px}
.wh{display:flex;flex-direction:column;align-items:center;gap:4px;width:110px}
.wv{font:500 11px var(--fm);color:var(--mut)}
.wd{position:relative;width:104px;height:104px}
.wd-ring{border-radius:50%;background:radial-gradient(circle,var(--surf) 0 55%,transparent 56%),conic-gradient(from 90deg,#E5484D,#F5C542,#4CB15B,#2DB5B0,#3E7BFA,#8E5CF7,#E05BB5,#E5484D)}
.wd-pad{border-radius:calc(var(--r) * .3);background:linear-gradient(0deg,var(--surf2),transparent 60%),linear-gradient(90deg,#E5484D,#F5C542,#4CB15B,#2DB5B0,#3E7BFA,#8E5CF7,#E05BB5);border:var(--bw) solid var(--line)}
.wd-cross{border-radius:50%;border:1px solid var(--mut);background:linear-gradient(var(--line),var(--line)) center/1px 100% no-repeat,linear-gradient(var(--line),var(--line)) center/100% 1px no-repeat}
.pk{position:absolute;width:18px;height:18px;margin:-9px 0 0 -9px;border-radius:50%;border:2.5px solid var(--fg);box-shadow:0 0 0 1.5px var(--bg)}
.wd-pad .pk{border-radius:2px}
.cl{position:absolute;left:50%;top:50%;height:1.5px;background:var(--fg);transform-origin:0 50%;transform:rotate(var(--a))}
/* sheets, picker */
.sheet{left:0;right:0;bottom:0;padding:14px 20px 0;background:var(--surf);border-radius:calc(var(--r) + 10px) calc(var(--r) + 10px) 0 0;border-top:var(--bw) solid var(--line)}
.grab{display:block;width:40px;height:5px;border-radius:3px;background:var(--mut);margin:0 auto 14px;opacity:.6}
.chips{display:flex;gap:8px;margin:16px -20px 14px;padding:0 20px;overflow:hidden;white-space:nowrap}
.chip{display:inline-flex;align-items:center;gap:6px;min-height:44px;padding:0 14px;border-radius:999px;border:var(--bw) solid var(--line);font-size:14px;font-weight:600;flex:none}
.chip em{font:500 12px var(--fm);color:var(--mut);font-style:normal}
.chip.on{background:var(--acc);color:var(--onacc);border-color:var(--acc);outline:var(--olw) solid var(--fg)}.chip.on em{color:inherit}
.stks{display:grid;grid-template-columns:repeat(3,1fr);gap:12px 10px;margin-bottom:12px}
.stk{display:flex;flex-direction:column;align-items:center;gap:3px;padding:6px 4px 8px;border-radius:calc(var(--r) * .6);min-height:44px}
.stk.on{background:var(--surf2);box-shadow:inset 0 0 0 2px var(--acct)}
.stk{position:relative}.ck{display:none}
.stk b{font:600 14px var(--fd);color:var(--fg);white-space:nowrap}
.sp{display:block;position:relative;overflow:hidden;width:100%}
.sp-r{aspect-ratio:4/3;border-radius:calc(var(--r) * .4)}
.sp-c{width:68px;height:68px;border-radius:50%;box-shadow:0 0 0 3px var(--surf2),0 0 0 4px var(--line)}
.sp-s{aspect-ratio:4/3.4;background:#120E0C;padding:9px 0;display:flex;flex-direction:column}
.sp-s .sc{flex:1;height:auto}
.sp-s .hol{display:block;height:9px;margin:-9px 4px 0;background:radial-gradient(circle at 50% 50%,var(--surf) 0 2.2px,transparent 2.6px) 0 50%/10px 9px repeat-x}
.sp-s .hol:last-child{margin:0 4px -9px}
.sp-b{aspect-ratio:4/3.7;border-radius:calc(var(--r) * .4);display:flex;flex-direction:column}
.sp-b .bb{display:block;font:800 12px var(--fd);color:#121212;padding:3px 6px;text-align:right}
.sp-b .sc{flex:1;height:auto}
.sp-q{aspect-ratio:1}
.sp-q em{position:absolute;left:0;right:0;bottom:0;padding:4px 6px;background:rgba(0,0,0,.65);color:#fff;font:700 12px var(--fm);font-style:normal;white-space:nowrap}
/* gallery */
.hd{left:20px;right:12px;display:flex;align-items:center;justify-content:space-between}
.hdb{display:flex}
.gal{left:16px;right:16px;bottom:0;overflow:hidden}
.gal b{font:600 17px var(--fd);display:block;margin-top:8px}
.gal-grid{display:grid;grid-template-columns:1fr 1fr;gap:18px 12px;align-content:start}
.rcp{display:block;aspect-ratio:4/3;overflow:hidden;border-radius:calc(var(--r) * .5)}
.row{background:var(--surf);border-radius:var(--r)}
.rl{display:flex;align-items:center;gap:12px;padding:10px;margin-bottom:10px;min-height:76px}
.rl b{margin:0 0 3px}.rlt{flex:1;min-width:0}
.rts{display:flex;gap:3px}.rt{display:block;width:44px;height:58px;overflow:hidden;border-radius:calc(var(--r) * .2)}
.rs{margin-bottom:16px}.rsh{display:flex;justify-content:space-between;align-items:baseline;margin-bottom:6px}.rsh b{margin:0}
.strip{display:flex;gap:4px;padding:12px 6px;background:#120E0C;border-radius:4px;position:relative}
.strip::before,.strip::after{content:"";position:absolute;left:6px;right:6px;height:6px;background:radial-gradient(circle,var(--surf) 0 1.8px,transparent 2.2px) 0 0/9px 6px repeat-x}
.strip::before{top:3px}.strip::after{bottom:3px}
.sf{position:relative;flex:1;aspect-ratio:4/3;overflow:hidden}
.sf em,.cf em{position:absolute;right:3px;bottom:2px;font:600 9px var(--fm);color:#FFD9A8;font-style:normal;text-shadow:0 0 2px #000}
.gal-spread .sx{display:inline-block;width:calc(50% - 6px);vertical-align:top;margin-bottom:18px}
.gal-spread .sx:nth-child(3){margin-left:12px}
.gal-spread .sx.big{width:100%}.gal-spread .sx.big b{font-size:28px;font-weight:400}
.cs{left:7px;right:7px;bottom:108px;overflow:hidden;align-content:start;display:grid;grid-template-columns:repeat(3,1fr);gap:26px 5px}
.cs.sp{background:#120E0C;padding:14px 6px;border-radius:4px;gap:20px 4px}
.cf{position:relative;aspect-ratio:4/3}
.cf .sc{border-radius:calc(var(--r) * .2)}
.cf em{right:auto;left:0;bottom:-20px;color:var(--mut);text-shadow:none;font-size:13px}
.cs.sp .cf em{color:#E9B98A}
.cd{position:absolute;top:5px;right:5px;width:16px;height:16px;border-radius:50%;background:repeating-linear-gradient(135deg,var(--clip) 0 3px,#fff 3px 5px);box-shadow:0 0 0 1.5px #fff}
.cleg{left:16px;display:flex;align-items:center;gap:8px}.cleg .cd{position:static;flex:none}
.two{left:16px;right:16px;display:grid;grid-template-columns:1fr 1fr;gap:10px}
/* settings, export */
.set{left:16px;right:16px}
.grpbox{background:var(--surf);border-radius:var(--r);border:var(--bw) solid var(--line);margin-bottom:16px;overflow:hidden}
.sr{display:flex;align-items:center;gap:12px;min-height:52px;padding:0 14px;border-top:1px solid var(--line)}
.grpbox .sr:first-child{border-top:0}
.st{flex:1;font-size:17px}.rv{color:var(--mut);font-size:15px}
.sr .gl:last-child{color:var(--mut)}
.tg{width:51px;height:31px;border-radius:999px;background:var(--surf2);position:relative;border:1px solid var(--line)}
.tg::after{content:"";position:absolute;inset:-7px -3px}
.tg i{position:absolute;top:2px;left:2px;width:25px;height:25px;border-radius:50%;background:var(--fg)}
.tg.on{background:var(--acc);outline:var(--olw) solid var(--fg)}.tg.on i{left:22px;background:var(--onacc)}
.segc{display:flex;background:var(--surf2);border-radius:calc(var(--r) * .6 + 2px);padding:3px;gap:3px;border:var(--bw) solid var(--line)}
.segc span{flex:1 1 0;min-width:max-content;padding:0 10px;min-height:44px;display:flex;align-items:center;justify-content:center;font-size:14px;font-weight:600;border-radius:calc(var(--r) * .6);white-space:nowrap}
.segc span.on{background:var(--acc);color:var(--onacc);outline:var(--olw) solid var(--fg)}
.oor{margin-top:14px}.oorb{height:8px;border-radius:4px;background:var(--surf2);margin-top:6px;overflow:hidden}.oorb i{display:block;height:100%;background:var(--clip)}
/* splash, tour */
.spl{inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:16px}
.wm{font-size:42px}
.ib{display:inline-block;border-radius:22.4%;overflow:hidden;flex:none;box-shadow:0 10px 30px rgba(0,0,0,.25)}
.ib svg{display:block;width:100%;height:100%}
.tour{left:28px;right:28px;top:70px;bottom:40px;display:flex;flex-direction:column;gap:14px}
.till{height:300px;display:flex;align-items:center;justify-content:center}
.tvar{stroke:var(--surf2)}.arr{fill:none;stroke:var(--acct);stroke-width:3;stroke-linecap:round}
.tour .tk{stroke:var(--mut);stroke-width:1.5}
.tl{position:relative;width:150px;height:150px}
.tla,.tlb{position:absolute;left:50%;transform:translateX(-50%);white-space:nowrap}.tla{bottom:calc(100% + 8px)}.tlb{top:calc(100% + 8px)}
.tc{width:180px;height:180px;border-radius:50%;display:flex;align-items:center;justify-content:center;background:var(--surf);border:var(--bw) solid var(--line);color:var(--acct)}
.dots{display:flex;gap:8px;justify-content:center;margin-top:auto}
.dots i{width:8px;height:8px;border-radius:50%;background:var(--line)}.dots i.on{background:var(--acct);width:22px;border-radius:4px}
.tph{inset:0}.tsb{color:#fff}
.tgill .tvar{stroke:rgba(255,255,255,.28)}.tgill .arr{stroke:#FFB057}.tgill .idx{fill:#FFB057}.tgill .tk{stroke:#fff}.tgill .lab{color:#fff;text-shadow:0 1px 3px rgba(0,0,0,.6)}
.tgill .tc{background:rgba(255,255,255,.22);border:1px solid rgba(255,255,255,.6);color:#fff;backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px)}
.tcard{left:14px;right:14px;bottom:30px;padding:20px 20px 6px;border-radius:30px;display:flex;flex-direction:column;gap:10px;backdrop-filter:blur(30px) saturate(1.6);-webkit-backdrop-filter:blur(30px) saturate(1.6)}
.tcard .p{margin:0}.tdots{align-self:center;display:flex;gap:7px;padding:8px 12px;border-radius:999px;margin:4px 0}
.tdots i{width:8px;height:8px;border-radius:50%;background:var(--mut)}.tdots i.on{width:22px;border-radius:4px;background:var(--acc);box-shadow:0 0 0 var(--olw) var(--fg)}
.tskip{min-height:44px;display:flex;align-items:center;justify-content:center;font-weight:600;font-size:15px;color:var(--fg)}
.tfoot{min-height:44px;display:flex;align-items:center;justify-content:center}
.scard{left:50%;right:auto;bottom:auto;top:50%;transform:translate(-50%,-50%);align-items:center;gap:14px;padding:28px 30px 24px;white-space:nowrap}
/* board */
.board{display:grid;grid-template-columns:1.2fr 1fr;gap:28px;background:var(--surf);border:1px solid var(--line);border-radius:calc(var(--r) * .7 + 4px);padding:24px;color:var(--fg);font-family:var(--fb)}
.board .bc:first-child{grid-column:1/-1}
.emps{display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin-top:12px}
.emp{display:flex;flex-direction:column;gap:10px;padding:18px;background:var(--bg);border:1px solid var(--line);border-radius:var(--r);color:var(--fg)}.emp>.btn{margin-top:auto}
.emp .gl{color:var(--mut)}.emp .p{font-size:14px}
.bdgs{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}
.bdg{font:700 11px var(--fm);letter-spacing:.06em;text-transform:uppercase;padding:6px 9px;border-radius:calc(var(--r) * .4);background:var(--surf2);color:var(--fg)}
.bdg .gl{width:12px;height:12px;vertical-align:-2px;margin-right:5px}.bdg .cd{position:static;display:inline-block;width:12px;height:12px;vertical-align:-2px;margin-right:6px;box-shadow:none}
.bdg.on{background:var(--acc);color:var(--onacc)}.bdg.out{background:transparent;border:1px solid var(--mut);color:var(--mut)}.bdg.clip{background:transparent;border:1px solid var(--clip);color:var(--fg)}
.gls{display:grid;grid-template-columns:repeat(7,1fr);gap:10px;margin-top:12px}
.gc{display:flex;flex-direction:column;align-items:center;gap:4px;color:var(--fg)}.gc .lab{font-size:9px;text-transform:none;letter-spacing:0}
.notice{background:var(--bg);border:1px solid var(--line);border-radius:calc(var(--r) * .6 + 8px);overflow:hidden;margin-top:12px;text-align:center}
.nt{font:700 17px var(--fd);padding:18px 16px 6px}.notice .p{padding:0 18px 16px;font-size:14px}
.nb{display:grid;grid-template-columns:1fr 1fr;border-top:1px solid var(--line)}.nb.one{grid-template-columns:1fr}
.nb span{min-height:46px;display:flex;align-items:center;justify-content:center;font-weight:600}.nb span+span{border-left:1px solid var(--line)}
.icons{display:flex;gap:28px;align-items:flex-end;flex-wrap:wrap}
.icons figure{margin:0;display:flex;flex-direction:column;align-items:center;gap:8px}
.icons figcaption{font:500 12px var(--fm);color:var(--mut)}
.homegrid{display:grid;grid-template-columns:repeat(4,60px);gap:22px 18px;padding:24px;border-radius:28px;background:linear-gradient(160deg,#5B6C8A,#C99A6A)}
.homegrid .ib{box-shadow:none}.homegrid .ph0{width:60px;height:60px;border-radius:22.4%;background:rgba(255,255,255,.25)}
@media (prefers-reduced-motion:reduce){*{transition:none!important}}
"""

def scoped(css, n):
    """'& x' -> '.dN x'; '.light & x' -> both '.light .dN x' (index rows) and '.dN.light x' (a finalist page's body)."""
    out = []
    for line in css.strip().splitlines():
        sel, _, rest = line.partition("{")
        parts = []
        for p in sel.split(","):
            p = p.strip()
            if p.startswith(".light & "):
                # Glass keeps the viewfinder dark, so its light-mode rules skip camera screens.
                q = p[9:] + (":not(:is(.scr:not(:has(.sheet)),.under):has(.vf) *)" if n == 5 else "")
                parts += [f".light .d{n} " + q, f".d{n}.light " + q]
            else:
                parts.append(p.replace("& ", f".d{n} "))
        out.append(",".join(parts) + "{" + rest)
    return "\n".join(out) + "\n"

def vars_block(d):
    def v(t):
        return (f"--bg:{t['bg']};--surf:{t['surf']};--surf2:{t['surf2']};--fg:{t['fg']};--mut:{t['mut']};--line:{t['line']};--acc:{t['acc']};"
                f"--onacc:{t['onacc']};--acct:{t['acct']};--clip:{t['clip']};--olw:{'2px' if t.get('outline') else '0px'};")
    common = (f"--fd:{d['fd']};--fb:{d['fb']};--fm:{d['fm']};--r:{d['r']}px;--bw:{d['bw']}px;--gw:{d['gw']};--cap:{d['cap']};"
              f"--trk:{2 if d['r'] <= 2 else 8 if d['r'] >= 22 else 4}px;--knob:{28 if d['slug'] == 'pebble' else 22 if d['r'] <= 2 else 24}px;"
              f"--clipd:{d['dark']['clip']};--accd:{d['dark']['acct']};")
    c = f".d{d['n']}"
    return (f"{c}{{{common}{v(d['dark'])}--bdf:blur(26px) brightness(.38);}}\n"
            f".light {c},{c}.light{{{v(d['light'])}--bdf:blur(26px) saturate(.5) brightness(1.5) opacity(.3);}}\n"
            # Glass decision 2026-12-04: the viewfinder (any screen with a .vf scene) stays dark in light mode.
            + (f".light {c} :is(.scr:not(:has(.sheet)),.under):has(.vf),{c}.light :is(.scr:not(:has(.sheet)),.under):has(.vf),.light {c} .scr:has(>.under .vf)>.sb,{c}.light .scr:has(>.under .vf)>.sb{{{v(d['dark'])}color:var(--fg);--bdf:blur(26px) brightness(.38);}}\n" if d["slug"] == "glass" else "")
            + scoped(d["extra"], d["n"]))

TOGGLE_JS = """<script>
const b=document.body,bs=[...document.querySelectorAll('.mode button')];
function set(m){b.classList.toggle('light',m==='light');bs.forEach(x=>x.setAttribute('aria-pressed',x.dataset.m===m))}
bs.forEach(x=>x.addEventListener('click',()=>set(x.dataset.m)));set(b.dataset.start);
</script>"""

def mode_switch():
    return '<div class="mode" role="group" aria-label="Appearance"><button data-m="dark">Dark</button><button data-m="light">Light</button></div>'

def page(d):
    def pal(t):
        return "".join(f'<span style="background:{t[k]};color:{t["fg"] if k not in ("fg","mut","acct","acc","onacc") else t["bg"] if k != "acc" else t["onacc"]}">{k}<br>{t[k]}</span>'
                       for k in ("bg", "surf", "fg", "mut", "acc"))
    def ctable(m):
        return "".join(f'<tr><td>{r[0]}</td><td>{r[3]:.1f}:1</td><td class="ok">{"AAA" if r[3] >= 7 else "AA"}</td></tr>' for r in checks(d[m]))
    sizes = [180, 120, 87, 60, 40, 29]
    hg = "".join(iconbox(d, 60) if i == 5 else '<span class="ph0"></span>' for i in range(8))
    icons = (f'<div class="icons"><figure>{iconbox(d,260)}<figcaption>1024 × 1024 master</figcaption></figure>'
             + "".join(f'<figure>{iconbox(d,s)}<figcaption>{s}</figcaption></figure>' for s in sizes)
             + f'<figure><div class="homegrid">{hg}</div><figcaption>On a home screen</figcaption></figure></div>'
             f'<p class="p" style="margin-top:14px">SVG master: <a href="icons/{d["n"]:02d}-{d["slug"]}.svg">icons/{d["n"]:02d}-{d["slug"]}.svg</a>. iOS 26 dark and tinted variants keep the same shapes on a dark plate.</p>')
    ph = lambda inner, cap: phone(inner, cap)
    return f"""<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Latitude 2 · {d['n']:02d} {d['name']}</title><style>{BASE}{vars_block(d)}</style></head>
<body class="d{d['n']}" data-start="{d['mode']}">{DEFS}<div class="page">
<div class="top"><a class="back" href="index.html">← All ten directions</a>{mode_switch()}</div>
<div class="num">Direction {d['n']:02d} of 10</div><h1 class="ttl">{d['name']}</h1><p class="tag">{d['line']}</p>
<p class="lede">{d['idea']}</p>
<section><h2>Palette, type and touch</h2><div class="row3">
<div class="card"><div class="lab">Dark</div><div class="pal">{pal(d['dark'])}</div><div class="lab">Light</div><div class="pal">{pal(d['light'])}</div>
<div class="lab" style="margin:6px 0 4px">Contrast, current mode</div><table class="ct dark-t">{ctable('dark')}</table><table class="ct light-t">{ctable('light')}</table></div>
<div class="card tsamp"><div class="lab">Type</div><div class="ttl" style="font-size:40px;margin-top:8px">Latitude 2</div>
<div style="font-family:var(--fb);font-size:17px">Develop any frame again, with any film.</div><div style="font:600 15px var(--fm)">1/125 · ƒ1.8 · ISO 400 · 5600 K</div>
<div class="lab">Label · Shutter speed</div><p class="p" style="margin-top:12px">{d['type']}</p></div>
<div class="card"><div class="lab">How it feels to touch</div><ul class="fl2" style="padding-left:18px;margin:12px 0 0">{''.join(f'<li>{f}</li>' for f in d['feel'])}</ul></div>
</div></section>
<section><h2>1 · App icon</h2>{icons}</section>
<section><h2>2 · Launch and first-run tour</h2><div class="phones">{ph(splash(d),'Launch screen')}{ph(tour(d,1),'Tour 1 · turn the ring')}{ph(tour(d,2),'Tour 2 · the lens')}{ph(tour(d,3),'Tour 3 · allow the camera')}</div></section>
<section><h2>3 · Camera</h2><div class="phones">{ph(camera(d),'iPhone · dial, five keys, lens, meter')}{duo_frame(d,'Open Duo · corner dial on the right, side key top right')}</div></section>
<section><h2>4 · Film picker</h2><div class="phones">{ph(picker(d),'Film sheet · family chips, stock swatches, strength')}</div></section>
<section><h2>5 · Editor</h2><div class="phones">{ph(editor(d,'light'),'Light · group row and sliders')}{ph(editor(d,'mixer'),'Mixer · eight swatches, OKLCH')}{ph(editor(d,'grade'),'Grade · three wheels and balance')}</div></section>
<section><h2>6 · Gallery and roll</h2><div class="phones">{ph(gallery(d),'Rolls')}{ph(roll(d),'Roll · contact sheet, striped badge = lost highlights')}</div></section>
<section><h2>7 · Settings and export</h2><div class="phones">{ph(settings(d),'Settings')}{ph(export(d),'Export sheet')}</div></section>
<section><h2>8 · Empty states, badges, glyphs, recipe notice</h2>{assets(d)}</section>
<section><h2>Accessibility</h2><p class="p" style="max-width:900px">Every target in these mockups is at least 44 × 44 pt. Every text pair above meets WCAG AA in both modes (checked by build.py). Reduce Motion removes tilt, flick and springs; Reduce Transparency puts controls on solid plates; Increase Contrast adds hard 1 pt edges. VoiceOver reads each key as name and value, and the dial as an adjustable control.</p></section>
</div>{TOGGLE_JS}<style>.d{d['n']} .light-t{{display:none}}.d{d['n']}.light .light-t{{display:table}}.d{d['n']}.light .dark-t{{display:none}}</style></body></html>"""

def index():
    css = BASE + "".join(vars_block(d) for d in D) + """
.ix{display:grid;gap:22px}
.ir{display:grid;grid-template-columns:300px 1fr;gap:24px;align-items:start;padding:24px;border-radius:22px;background:var(--bg);color:var(--fg);border:1px solid var(--line)}
.ir .phones{gap:14px;flex-wrap:nowrap;overflow-x:auto;padding-bottom:6px;--z:.36}
.ir .pf figcaption{font-size:11px}
.dots2{display:flex;gap:6px;margin:12px 0}.dots2 i{width:22px;height:22px;border-radius:50%;border:1px solid rgba(127,127,127,.4)}
.ir a.open{display:inline-flex;align-items:center;min-height:44px;font-weight:600}
body.ixb{background:#F1F0ED;color:#161616;font-family:-apple-system,system-ui,sans-serif}
body.ixb.light{background:#F1F0ED}
body.ixb:not(.light){background:#0C0C0D;color:#EEE}
.ixh .mode{background:transparent;border-color:#8888}
.ixh .mode button{color:inherit}.ixh .mode button[aria-pressed=true]{background:#888;color:#fff}
"""
    rows = []
    for d in D:
        dots = "".join(f'<i style="background:{d["dark"][k]}"></i>' for k in ("bg", "surf", "fg", "acc")) + "".join(f'<i style="background:{d["light"][k]}"></i>' for k in ("bg", "acct"))
        rows.append(f"""<div class="ir d{d['n']}"><div>{iconbox(d,88)}<div class="num" style="margin-top:14px">{d['n']:02d}</div>
<div class="ttl" style="font-size:34px">{d['name']}</div><p class="tag" style="margin:6px 0 0">{d['line']}</p><div class="dots2">{dots}</div>
<p class="p" style="font-size:14px">{d['type']}</p><a class="open" href="{d['n']:02d}-{d['slug']}.html">Open the full direction →</a></div>
<div class="phones">{phone(splash(d),'Launch')}{phone(camera(d),'Camera')}{phone(picker(d),'Film')}{phone(editor(d,'grade'),'Editor · Grade')}{phone(gallery(d),'Rolls')}{phone(settings(d),'Settings')}</div></div>""")
    return f"""<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Latitude 2 · ten design directions</title><style>{css}</style></head><body class="ixb" data-start="dark">{DEFS}<div class="page">
<div class="top ixh"><div><div class="num" style="color:inherit;opacity:.6">Latitude 2 · design exploration · 4 Dec 2026</div><h1 class="ttl" style="font-family:-apple-system,system-ui;color:inherit">Ten directions</h1>
<p class="tag" style="color:inherit;opacity:.7;max-width:760px">Each row is one complete direction: icon, launch, camera, film picker, editor, gallery and settings, in the same screens so they compare like for like. Switch every mockup between dark and light at the top. Open a row for the tour, the Duo, export, empty states, badges, glyphs and touch notes.</p><p class="tag" style="margin-top:10px"><a href="finalists/index.html" style="color:inherit;font-weight:600;display:inline-flex;min-height:44px;align-items:center">Shortlist: Instrument, Liquid Glass and Pebble, refined →</a></p></div>{mode_switch()}</div>
<div class="ix" style="margin-top:28px">{''.join(rows)}</div></div>{TOGGLE_JS}</body></html>"""

if __name__ == "__main__":
    os.makedirs(os.path.join(OUT, "icons"), exist_ok=True)
    for d in D:
        base = f"{d['n']:02d}-{d['slug']}"
        open(os.path.join(OUT, "icons", base + ".svg"), "w").write(icon(d))
        open(os.path.join(OUT, base + ".html"), "w").write(page(d))
    open(os.path.join(OUT, "index.html"), "w").write(index())
    print("wrote", len(D), "directions, icons and index.html")
