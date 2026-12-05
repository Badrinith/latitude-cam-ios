"""Finalist pages for the three shortlisted directions: Instrument, Liquid Glass and Pebble.

    python3 design/directions/refine.py

Reuses build.py's components and adds what a build needs: every camera state, the remaining editor groups,
recipes, the negative, the frame viewer, Duo two-pane settings, sideways and small phones, accessibility
modes, and handoff tables (tokens, type, motion, haptics). Writes finalists/*.html.
"""
import math, os
import build as B
from build import scene, gl, polar, slider, stock, FILM, statusbar, phone, iconbox, btn_icon, toggle

FIN = [d for d in B.D if d["slug"] in ("instrument", "glass", "pebble")]
OUT = os.path.join(B.OUT, "finalists")

# ---------- refined look per finalist ------------------------------------------------------------------

REFINE = {
 "instrument": """
& .scr{background:linear-gradient(180deg,#17181B,#0F1012)}
.light & .scr{background:linear-gradient(180deg,#ECEBE7,#DCDBD6)}
& .dial .band{fill:url(#gMetalD);stroke:#4A4E55}
.light & .dial .band{fill:url(#gMetalL);stroke:#A9A8A2}
& .key{background:linear-gradient(180deg,#2E3136,#1C1E21)!important;border-color:#43474D}
.light & .key{background:linear-gradient(180deg,#FBFAF7,#DAD9D3)!important;border-color:#AFAEA8}
& .key.on{background:linear-gradient(180deg,#34373D,#23262A)!important;box-shadow:inset 0 -3px 0 var(--acct),0 0 0 1px var(--acct)}
.light & .key.on{background:linear-gradient(180deg,#FFFFFF,#E4E3DD)!important}
& .lab,& .key i{text-shadow:0 1px 0 rgba(255,255,255,.05),0 -1px 0 rgba(0,0,0,.55)}
.light & .lab,.light & .key i{text-shadow:0 1px 0 rgba(255,255,255,.9)}
& .read{background:#0A0B0C;box-shadow:inset 0 2px 6px #000,0 0 0 1px #3A3D42;color:#F4E7CF}
& .pill{background:linear-gradient(180deg,#2A2D31,#1B1D20);color:#ECEAE4;border-color:#43474D}
.light & .pill{background:linear-gradient(180deg,#FBFAF7,#DAD9D3);color:#17181A;border-color:#AFAEA8}
& .sh-chrome{background:repeating-conic-gradient(#E6E6E3 0 3deg,#8A8A86 3deg 6deg);padding:6px}
& .sh-chrome .lz{inset:6px;box-shadow:inset 0 0 0 3px #CFCFCB,inset 0 4px 10px rgba(0,0,0,.75)}
& .grpbox,& .sheet{background:linear-gradient(180deg,var(--surf),var(--bg))}
& .ruler-ix,& .needle{background:var(--acct)}
""",
 "glass": """
& .sheet{border-radius:22px 22px 0 0}
& .notice{position:relative;background:linear-gradient(rgba(36,46,60,.55),rgba(36,46,60,.55)) padding-box,linear-gradient(160deg,rgba(255,255,255,.5),rgba(255,255,255,.08) 45%,rgba(255,255,255,.22)) border-box;border:1px solid transparent;backdrop-filter:blur(24px) saturate(1.6);-webkit-backdrop-filter:blur(24px) saturate(1.6);box-shadow:0 10px 30px rgba(0,0,0,.25)}
.light & .notice{background:linear-gradient(rgba(255,255,255,.72),rgba(255,255,255,.72)) padding-box,linear-gradient(160deg,#fff,rgba(255,255,255,.2) 45%,rgba(11,18,32,.18)) border-box;box-shadow:0 10px 30px rgba(11,18,32,.14)}
& .notice::before{content:"";position:absolute;left:0;top:0;bottom:0;width:4px;background:var(--acc)}
& .notice.warn::before{background:var(--clip)}
& .tcard{background:rgba(22,28,38,.84)!important}
.light & .tcard{background:rgba(255,255,255,.84)!important}
& .tg i{background:#fff;box-shadow:0 1px 3px rgba(0,0,0,.35),0 0 0 .5px rgba(0,0,0,.08)}
& .tg.on i{background:#fff}
.light & .tr{background:var(--line)}
& .stk.on{box-shadow:inset 0 0 0 2px var(--acc)}
& .ms.on .msp{outline-color:var(--acc)}
& .ck{display:grid;place-items:center;position:absolute;top:2px;right:2px;width:20px;height:20px;border-radius:50%;background:var(--acc);color:var(--onacc);z-index:2;box-shadow:0 0 0 var(--olw) var(--fg)}
& .ms .ck{top:-6px;right:-6px;width:18px;height:18px}
& .ck .gl{stroke:currentColor;stroke-width:3;fill:none}
& .glass,& .key,& .sheet,& .pill,& .grpbox,& .chip,& .read,& .toast{background:linear-gradient(rgba(36,46,60,.48),rgba(36,46,60,.48)) padding-box,linear-gradient(160deg,rgba(255,255,255,.62),rgba(255,255,255,.06) 42%,rgba(255,255,255,.28)) border-box!important;border:1px solid transparent!important;backdrop-filter:blur(20px) saturate(1.7);-webkit-backdrop-filter:blur(20px) saturate(1.7);box-shadow:0 10px 30px rgba(0,0,0,.35)}
.light & .glass,.light & .key,.light & .sheet,.light & .pill,.light & .grpbox,.light & .chip,.light & .read,.light & .toast{background:linear-gradient(rgba(255,255,255,.6),rgba(255,255,255,.6)) padding-box,linear-gradient(160deg,#fff,rgba(255,255,255,.2) 45%,rgba(11,18,32,.18)) border-box!important;box-shadow:0 10px 30px rgba(11,18,32,.14)}
.light & .read{color:var(--fg)}
& .key.on,& .chip.on{background:linear-gradient(rgba(255,176,87,.9),rgba(255,176,87,.9)) padding-box,linear-gradient(160deg,#FFE3B0,rgba(255,176,87,.4) 50%,#FFD08A) border-box!important;color:var(--onacc)}
& .dial .band{fill:rgba(255,255,255,.07);stroke:rgba(255,255,255,.45)}
.light & .dial .band{fill:rgba(255,255,255,.35);stroke:rgba(255,255,255,.95)}
& .ringbd{backdrop-filter:blur(16px) saturate(1.8) brightness(1.1);-webkit-backdrop-filter:blur(16px) saturate(1.8)}
& .shut.sh-lens{background:radial-gradient(circle at 35% 25%,rgba(255,255,255,.5),rgba(255,255,255,.08) 45%,rgba(255,255,255,.18));border:1px solid rgba(255,255,255,.55)}
& .shut.sh-lens::after{content:"";position:absolute;left:18%;top:8%;width:46%;height:22%;border-radius:50%;background:rgba(255,255,255,.35);filter:blur(2px);transform:rotate(-20deg)}
& .shut.sh-lens.locked::before{content:"";position:absolute;z-index:1;left:4%;right:4%;top:46%;height:30%;border-radius:50%;border-bottom:5px solid #FFB057;filter:drop-shadow(0 0 4px rgba(255,176,87,1))}
& .shut.sh-lens.locked{box-shadow:0 0 0 1px rgba(255,255,255,.55),0 0 16px rgba(255,176,87,.35)}
& .fl{background:var(--acc)}
& .kb{background:linear-gradient(rgba(255,255,255,.95),rgba(255,255,255,.72));border:1px solid rgba(255,255,255,.9);box-shadow:0 2px 8px rgba(0,0,0,.35),inset 0 -2px 3px rgba(0,0,0,.12)}
.light & .kb{border-color:#fff;box-shadow:0 0 0 1px rgba(11,18,32,.4),0 2px 8px rgba(11,18,32,.2),inset 0 -2px 3px rgba(11,18,32,.08)}
""",
 "pebble": """
& .key,& .grpbox,& .pill,& .chip,& .stk,& .bi,& .tg{box-shadow:inset 0 1px 0 rgba(255,255,255,.7),0 1px 2px rgba(80,50,30,.16),0 6px 14px rgba(80,50,30,.10)}
& .key{background:linear-gradient(180deg,#36312D,#2A2623)!important;border:1px solid var(--line)}
.light & .key{background:linear-gradient(180deg,#FBF9F6,#EFEAE4)!important}
& .key.on{background:linear-gradient(180deg,#FF9C87,#E8664F)!important;color:var(--onacc);box-shadow:inset 0 2px 4px rgba(120,40,20,.25),0 1px 0 rgba(255,255,255,.6)}
& .dial{filter:drop-shadow(0 -6px 14px rgba(80,50,30,.14))}
& .dial .band{fill:var(--surf);stroke:var(--line)}
& .shut.sh-disc{background:radial-gradient(circle at 35% 30%,#FFB3A3,#E8664F 60%,#C9503B);box-shadow:0 6px 16px rgba(120,40,20,.3),inset 0 2px 0 rgba(255,255,255,.4)}
& .read{border-radius:14px}
""",
}

DEFS2 = """<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>
<linearGradient id="gMetalD" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3A3E44"/><stop offset=".45" stop-color="#1E2023"/><stop offset="1" stop-color="#2C2F34"/></linearGradient>
<linearGradient id="gMetalL" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FAFAF8"/><stop offset=".5" stop-color="#CBCAC4"/><stop offset="1" stop-color="#E8E7E2"/></linearGradient>
</defs></svg>"""

# ---------- motion, haptics, notes ---------------------------------------------------------------------

SPEC = {
 "instrument": dict(
   motion=[("Key press", "spring(response: 0.16, dampingFraction: 0.95)", "No overshoot: metal does not bounce"),
           ("Dial flick", "decelerationRate 0.992, snaps to nearest third stop", "Heavy, long coast"),
           ("Sheet", "spring(response: 0.32, dampingFraction: 0.92)", "Slides like a drawer"),
           ("Needle", "linear 120 ms between values", "Moves like a gauge, never springs")],
   haptics=[("Third stop", ".selection"), ("Full stop", ".impact(.rigid, intensity: 0.7)"), ("End of travel", ".impact(.heavy)"),
            ("Key lights", ".impact(.rigid, intensity: 0.5)"), ("Lens rest · lock", ".impact(.soft, intensity: 0.6)"), ("Shot", ".impact(.rigid, intensity: 1.0)"), ("Refused", ".notification(.warning)")],
   notes=["Metal gradients are two-stop and vertical only, so they survive Increase Contrast as flat plates.",
          "The readings window stays dark in light mode: it is a display, not a surface.",
          "Engraving is a 1 pt highlight below the text in light mode and a 1 pt shadow above it in dark mode."]),
 "glass": dict(
   motion=[("Key press", "spring(response: 0.28, dampingFraction: 0.72)", "Glass flexes and settles"),
           ("Dial flick", "decelerationRate 0.985, snaps to nearest third stop", "Light, quick coast"),
           ("Sheet", ".smooth(duration: 0.35) with glass morph from the key", "Glass grows out of what you touched"),
           ("Tilt depth", "layers move 2 / 4 / 6 / 9 pt for readings / status / dial / lens", "Always on, no setting. Reduce Motion turns it off"),
           ("Reduce Motion", ".opacity, .easeOut(duration: 0.15); no glass morph, no tilt", "Sheets fade in; nothing moves")],
   haptics=[("Third stop", ".selection"), ("Full stop", ".impact(.light)"), ("End of travel", ".impact(.medium)"),
            ("Key lights", ".impact(.light, intensity: 0.6)"), ("Lens rest · lock", ".impact(.soft)"), ("Shot", ".impact(.rigid)"), ("Refused", ".notification(.warning)")],
   notes=["Use the system .glassEffect() for every control surface; the mockup imitates it with blur and a gradient edge.",
          "Amber tints the glass of the control in use; nothing else is tinted.",
          "Reduce Transparency: glass becomes solid ControlStyle.plate. Increase Contrast: a 2 pt .primary edge on every control.",
          "Light mode: a lit key also gets a 1.5 pt .primary edge, because amber glass on the light background is only 1.55:1.",
          "Every key gets .contentShape(Circle()), so taps on the corner dial go to the key under the finger.",
          "Sliders: a hairline track, an amber fill from the zero point and a glass thumb.",
          "Dynamic Type: at AX3 the readout wraps to two rows; above AX3 the dial shows only the lit key. List values move under their label.",
          "VoiceOver: each key reads name, value and mark, e.g. \u201cSpeed, 1/125, held.\u201d The full strings are in section 9.",
          "App icon: icons/05-glass.svg; the four variants and small sizes come from latitude_icon() in build.py."]),
 "pebble": dict(
   motion=[("Key press", "spring(response: 0.34, dampingFraction: 0.68)", "Squash 6%, bounce back"),
           ("Dial flick", "decelerationRate 0.99, rubber-band at the ends", "Soft end stops"),
           ("Sheet", "spring(response: 0.4, dampingFraction: 0.8)", "Floats up"),
           ("Lens press", "scale 0.94 then spring back", "Feels like a pebble giving way")],
   haptics=[("Third stop", ".impact(.soft, intensity: 0.4)"), ("Full stop", ".impact(.soft, intensity: 0.8)"), ("End of travel", ".impact(.soft, intensity: 1.0) + rubber band"),
            ("Key lights", ".impact(.soft, intensity: 0.6)"), ("Lens rest · lock", ".impact(.soft, intensity: 0.5)"), ("Shot", ".impact(.medium)"), ("Refused", ".notification(.warning)")],
   notes=["Soft shadows are decoration only; every control also has a 1 pt --line outline, so shape never depends on shadow.",
          "Words are sentence case everywhere; no all-caps labels.",
          "Reduce Motion: no squash, no bounce, plain 150 ms fades."]),
}

DIALS = {0: ["1/15", "1/30", "1/60", "1/125", "1/250", "1/500", "1/1000"], 1: ["100", "200", "400", "800", "1600", "3200", "6400"],
         2: ["", "", "", "ƒ1.8", "", "", ""], 3: ["0.3 m", "0.5 m", "1 m", "2 m", "5 m", "∞", "AF"], 4: ["4000", "4500", "5000", "5600", "6000", "6500", "7000"]}

def key2(d, lab, val, on=False, auto=False, style=""):
    a = '<em class="am">AUTO</em>' if auto else ""
    return f'<div class="key kv-{d["keys"]}{" on" if on else ""}" style="{style}" role="button" aria-label="{lab} {val}{" automatic" if auto else ""}"><i>{lab}</i><b>{val}</b>{a}</div>'

def arc(d, W=390, base=845, lit=0, vals=None, auto=(), lens_state="", walls=False):
    """The spec's glass dial: band from base-205, five keys at r 138, lens at base-68."""
    vals = vals or [v for _, v in B.KEYS]
    cx, cy, R1, R2 = W / 2, 215, 176, 205
    p = lambda r, a: "%.1f %.1f" % polar(cx, cy, r, a)
    s = [f'<path d="M{p(R2,-74)}A{R2} {R2} 0 0 1 {p(R2,74)}L{p(R1,74)}A{R1} {R1} 0 0 0 {p(R1,-74)}Z" class="band"/>']
    if d["knurl"]:
        for k in range(-72, 73, 3):
            x1, y1 = polar(cx, cy, R2 - 7, k); x2, y2 = polar(cx, cy, R2, k)
            s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="kn"/>')
    for j, v in enumerate(DIALS[lit]):
        a = (j - 3) * 17; x, y = polar(cx, cy, 186, a)
        if v:
            s.append(f'<text x="{x:.1f}" y="{y:.1f}" transform="rotate({a} {x:.1f} {y:.1f})" class="{"tv on" if j == 3 else "tv"}">{v}</text>')
        for m in (1, 2):
            if j < 6 and not walls:
                b = a + m * 17 / 3
                if d["slug"] == "pebble":
                    x1, y1 = polar(cx, cy, R1 + 4, b); s.append(f'<circle cx="{x1:.1f}" cy="{y1:.1f}" r="1.6" class="tk"/>')
                else:
                    x1, y1 = polar(cx, cy, R1, b); x2, y2 = polar(cx, cy, R1 + 6, b)
                    s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="tk"/>')
    if walls:
        for a in (-9, 9):
            x1, y1 = polar(cx, cy, R1, a); x2, y2 = polar(cx, cy, R2, a)
            s.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="wall"/>')
    s.append(f'<path d="M{cx} 9l-7-9h14z" class="idx"/>')
    keys = ""
    for i, ((l, _), v, a) in enumerate(zip(B.KEYS, vals, (-62, -31, 0, 31, 62))):
        x, y = polar(cx, base, 132, a)  # 132 keeps a clear gap below the ring's numbers
        keys += key2(d, l, v, i == lit, i in auto, f"left:{x-29:.0f}px;top:{y-22:.0f}px")
    top = base - 215
    return (f'<div class="abs ringbd" style="left:{cx-205}px;top:{base-205}px"></div>'
            f'<svg class="abs dial" style="left:0;top:{top}px" width="{W}" height="230" viewBox="0 0 {W} 230">{"".join(s)}</svg>{keys}'
            + B.lens(d, cx, base - 68, 33).replace('class="abs shut', f'class="abs shut {lens_state}'))

def cam(d, lit=0, vals=None, auto=(), lens_state="", toast="", walls=False, extra="", cls=""):
    return (f'<div class="abs bd">{scene()}</div>{statusbar()}<div class="abs pill" style="top:54px">Gold 200 · Frame 12 · RAW + HEIF</div>'
            f'<div class="abs frame" style="top:100px;height:520px">{scene(cls="vf")}{B.meter(d)}{B.readings(482).replace("ISO 400", "ISO " + (vals or ["","400"])[1])}</div>'
            + (f'<div class="abs toast" style="top:{toast[1]}px">{toast[0]}</div>' if toast else "")
            + extra + arc(d, lit=lit, vals=vals, auto=auto, lens_state=lens_state, walls=walls))

def small_phone(d):
    # iPhone SE size: the dial's rim covers the bottom of the frame (spec 12.3).
    return (f'<div class="abs bd">{scene()}</div><div class="sb se-sb"><span>9:41</span><span class="bt"><i></i></span></div>'
            f'<div class="abs frame" style="top:20px;width:375px;height:500px">{scene(cls="vf")}{B.meter(d, 260)}</div>'
            f'<div class="abs pill" style="top:28px">Gold 200 · 12</div>' + arc(d, W=375, base=692))

def corner(d, W, H, side="right", Rk=188, Rb=(236, 272), lr=42, dk=48, duo=True):
    cx, cy = (W, H) if side == "right" else (0, H)
    sg = -1 if side == "right" else 1
    pw = H * 4 / 3
    px = 0 if side == "right" else W - pw
    pt = lambda r, a: (cx + sg * r * math.cos(math.radians(a)), cy - r * math.sin(math.radians(a)))
    (x1, y1), (x2, y2), (x3, y3), (x4, y4) = pt(Rb[1], 0), pt(Rb[1], 90), pt(Rb[0], 90), pt(Rb[0], 0)
    sw = 0 if side == "right" else 1
    s = [f'<path d="M{x1:.1f} {y1:.1f}A{Rb[1]} {Rb[1]} 0 0 {1-sw} {x2:.1f} {y2:.1f}L{x3:.1f} {y3:.1f}A{Rb[0]} {Rb[0]} 0 0 {sw} {x4:.1f} {y4:.1f}Z" class="band"/>']
    for j, v in enumerate(["1/30", "1/60", "1/125", "1/250", "1/500"]):
        a = 14 + j * 15.5; x, y = pt((Rb[0] + Rb[1]) / 2, a)
        s.append(f'<text x="{x:.1f}" y="{y:.1f}" transform="rotate({sg*(90-a):.1f} {x:.1f} {y:.1f})" class="{"tv on" if j == 2 else "tv"}">{v}</text>')
    if d["knurl"]:
        for k in range(2, 89, 3):
            (a1, b1), (a2, b2) = pt(Rb[1] - 7, k), pt(Rb[1], k)
            s.append(f'<line x1="{a1:.1f}" y1="{b1:.1f}" x2="{a2:.1f}" y2="{b2:.1f}" class="kn"/>')
    keys = ""
    for i, ((l, v), a) in enumerate(zip(B.KEYS, (10, 28, 46, 64, 82))):
        x, y = pt(Rk, a)
        keys += key2(d, l, v, i == 0, False, f"left:{x-dk/2:.0f}px;top:{y-dk/2:.0f}px;width:{dk}px;height:{dk}px;border-radius:50%;padding:0")
    lx, ly = pt(lr * 1.95, 45)
    swx = W - 54 if side == "right" else 10
    return (f'<div class="abs bd">{scene()}</div><div class="abs frame" style="left:{px:.0f}px;top:0;width:{pw:.0f}px;height:{H}px">{scene(cls="vf")}'
            + (B.meter(d) if side == "right" else B.meter(d).replace("left:10px", f"left:{pw-42:.0f}px"))
            + (B.readings(52, 56, 12) if not duo else B.readings(H - 44, 12, 300) if side == "right" else B.readings(H - 44, 300, 12)) + '</div>'
            f'<div class="abs pill" style="top:14px;left:{px + pw/2:.0f}px">Gold 200 · Frame 12 · RAW + HEIF</div>'
            f'<svg class="abs dial" style="left:0;top:0" width="{W}" height="{H}" viewBox="0 0 {W} {H}">{"".join(s)}</svg>{keys}'
            f'<div class="abs key kv-{d["keys"]}" style="left:{swx}px;top:12px;width:44px;height:44px;padding:0" role="button" aria-label="Move dial to the {"left" if side == "right" else "right"}">{gl("swap",22)}</div>'
            + B.lens(d, lx, ly, lr) + ('<i class="abs fold"></i>' if duo else ""))

def ed_shell(d, act, body, pic=None, picextra=""):
    grp = "".join(f'<span class="g{" on" if g == act else ""}"{f" style=margin-left:-{(B.GROUPS.index(act)-2)*62}px" if i == 0 and B.GROUPS.index(act) > 2 else ""}>{g}</span>' for i, g in enumerate(B.GROUPS))
    pic = pic or scene(240, style="filter:" + FILM["Gold 200"])
    return (f'{statusbar()}<div class="abs tb" style="top:52px">{btn_icon("close","Close")}<span class="tbm">{btn_icon("undo","Undo")}{btn_icon("redo","Redo")}'
            f'{btn_icon("compare","Hold to compare")}</span><span class="tbs acct">Save</span></div>'
            f'<div class="abs pic" style="top:104px">{pic}{picextra}</div>'
            f'<div class="abs grp grp-{d["groups"]}" style="top:404px">{grp}</div><div class="abs pnl" style="top:458px">{body}</div>'
            f'<div class="abs btm" style="top:768px"><span>Recipes</span><span>Copy</span><span>Paste</span><span>Reset</span></div>')

def ed_film(d):
    strip = "".join(f'<span class="ms{" on" if n == "Gold 200" else ""}">{B.gl("check", 12).join(('<i class="ck">', '</i>')) if n == "Gold 200" else ""}<span class="msp">{scene(220, style="filter:" + FILM[n])}</span><i>{n}</i></span>'
                    for n in ["Gold 200", "Portrait 400", "Ultra 400", "Hamp 400", "Velvet 50"])
    return ed_shell(d, "Film", f'<div class="mss">{strip}</div>' + slider(d, "Strength", "80%", .6) + slider(d, "Grain", "30", .3)
                    + slider(d, "Halation", "20", .2) + slider(d, "Push / pull", "+1", .33))

def ed_curve(d):
    pts = [(0, 200), (80, 168), (179, 96), (270, 38), (358, 0)]
    path = "M" + " ".join(f"{x} {y}" for x, y in pts)
    curve = f'M0 200 C40 188 60 176 80 168 S150 112 179 96 S240 52 270 38 S330 6 358 0'
    hist = "".join(f'<rect x="{i*12}" y="{200-h}" width="11" height="{h}" class="hb"/>' for i, h in enumerate([10, 22, 40, 64, 80, 92, 84, 70, 60, 58, 66, 80, 94, 88, 70, 52, 40, 30, 22, 16, 12, 10, 8, 6, 6, 4, 3, 3, 2, 2]))
    handles = "".join(f'<circle cx="{x}" cy="{y}" r="7" class="ch{" on" if i == 2 else ""}"/>' for i, (x, y) in enumerate(pts))
    chips = "".join(f'<span class="chip{" on" if c == "All" else ""}">{c}</span>' for c in ("All", "Red", "Green", "Blue"))
    return ed_shell(d, "Curve", f'<div class="chips" style="margin:0 0 8px;padding:0">{chips}</div><svg class="crv" width="358" height="200" viewBox="0 0 358 200">'
                    f'{hist}<path d="M0 200L358 0" class="cdiag"/><path d="M119 0V200M239 0V200M0 67H358M0 133H358" class="cgrid"/><path d="{curve}" class="cline"/>{handles}</svg>'
                    '<div class="lab" style="margin-top:8px">Midtone point · in 128 · out 152</div>')

def ed_crop(d):
    over = ('<div class="abs crop" style="left:58px;top:18px;width:274px;height:256px"><i class="c1"></i><i class="c2"></i><i class="c3"></i><i class="c4"></i>'
            '<span class="third"></span></div>')
    chips = "".join(f'<span class="chip{" on" if c == "4:5" else ""}">{c}</span>' for c in ("Original", "Square", "2:3", "4:5", "9:16"))
    acts = "".join(f'<span class="bi lbl">{gl(g,22)}<i class="lab">{t}</i></span>' for g, t in (("swap", "Flip"), ("undo", "Rotate"), ("layers", "Perspective")))
    return ed_shell(d, "Crop", f'<div class="chips" style="margin:0 -16px 10px;padding:0 16px">{chips}</div>' + slider(d, "Straighten", "−2.5°", -.17, kind="ruler")
                    + f'<div class="acts">{acts}</div><p class="p note">The picture keeps its 4:3 shape. Crop is applied when you export.</p>', picextra=over)

def ed_masks(d):
    rows = [("Sky", "By colour · blue", True, ""), ("Subject", "On-device recognition", False, "Apple"), ("Brush 1", "12 strokes", False, "")]
    r = "".join(f'<div class="sr mk{" on" if on else ""}"><span class="mkt">{t}</span><span class="st"><b>{n}</b><i class="lab">{s}</i></span>'
                f'{"<span class=bdg>" + b + "</span>" if b else ""}{toggle(True)}</div>' for n, s, on, b in rows
                for t in [f'<span class="mksw" style="background:{"#5B8BD6" if n == "Sky" else "#D6A05A" if n == "Subject" else "#8E8E8E"}"></span>'])
    add = "".join(f'<span class="chip">{c}</span>' for c in ("Brightness", "Colour", "Depth", "Subject", "Brush"))
    return ed_shell(d, "Masks", f'<div class="grpbox">{r}</div><div class="lab" style="margin:10px 0 0">Add a mask</div><div class="chips" style="margin:6px -16px 0;padding:0 16px">{add}</div>'
                    '<p class="p note">Any tool applies inside the selected mask. Nothing generative is used.</p>',
                    picextra='<div class="abs mskov"></div>')

def ed_compare(d):
    return ed_shell(d, "Light", "".join(slider(d, *a) for a in [("Exposure", "+0.30", .15), ("Contrast", "+12", .12), ("Highlights", "−40", -.4),
                    ("Shadows", "+25", .25), ("Whites", "0", 0), ("Blacks", "−8", -.08)]),
                    pic=scene(240), picextra='<span class="abs bdg orig">Original · release to return</span>')

def recipes(d):
    rs = [("Golden hour", "Gold 200 · 80% · warm grade", "Gold 200"), ("Blue hour", "Tungsten 500 · −0.3 EV", "Tungsten 500"),
          ("Contact", "Hamp 400 · push +1", "Hamp 400"), ("Slide day", "Velvet 50 · Mixer: sky −10", "Velvet 50")]
    rows = "".join(f'<div class="sr"><span class="rth">{scene(250, style="filter:" + FILM[f])}</span><span class="st"><b>{n}</b><i class="lab">{s}</i></span>{gl("chev",16)}</div>' for n, s, f in rs)
    return (f'{B.under(B.editor(d, "light"))}{statusbar()}<div class="abs sheet" style="top:200px"><i class="grab"></i>'
            f'<div class="ttl" style="font-size:28px">Recipes</div><div class="lab" style="margin-top:4px">Every edit and the film, as one value</div>'
            f'<div class="two2"><span class="btn sec">Copy this edit</span><span class="btn sec">Paste</span></div><div class="grpbox">{rows}</div>'
            f'<div class="btn">Save this edit as a recipe</div></div>')

def negative(d):
    L = [("Sensor RAW", "Bayer DNG · 12 MP · 24 MB", True, ""), ("ProRAW 48 MP", "Linear DNG · merged by Apple · 68 MB", True, ""),
         ("Depth", "This lens records no depth", None, ""), ("HDR gain map", "ISO 21496-1 · written at develop", True, ""), ("Recipe", "Version 3 · 41 settings", True, "")]
    rows = "".join(f'<div class="sr{" dim" if on is None else ""}"><span class="lyr" style="--k:{i}"></span><span class="st"><b>{n}</b><i class="lab">{s}</i></span>'
                   f'{toggle(bool(on)) if on is not None else "<span class=lab>Not recorded</span>"}</div>' for i, (n, s, on, _) in enumerate(L))
    return (f'{statusbar()}<div class="abs hd" style="top:52px">{btn_icon("back","Frame")}<div style="flex:1;margin-left:6px"><div class="ttl" style="font-size:28px">The negative</div>'
            f'<div class="lab">Frame 12 · Roll 04 · 96 MB</div></div></div><div class="abs set" style="top:132px"><div class="grpbox negl">{rows}</div>'
            f'<div class="lab" style="margin:4px 6px 8px">Develop from</div><div class="segc"><span class="on">Sensor RAW</span><span>ProRAW 48 MP</span></div>'
            f'<p class="p" style="margin:10px 6px 14px;font-size:14px">The negative is never changed. Developing again makes a new photo with any film.</p>'
            f'<div class="grpbox"><div class="sr"><span class="st">In Photos</span><span class="rv">Yes · 3 Dec 18:42</span></div></div>'
            f'<div class="btn">Develop again</div></div>')

def viewer(d):
    return (f'{statusbar()}<div class="abs hd" style="top:52px">{btn_icon("back","Roll")}<span class="lab" style="flex:1;text-align:center">12 of 24</span>{btn_icon("info","Details")}</div>'
            f'<div class="abs pic" style="top:230px">{scene(200, style="filter:" + FILM["Gold 200"])}</div>'
            f'<div class="abs vmeta" style="top:540px"><span class="bdg on">Gold 200 · 80%</span><span class="lab">1/125 · ƒ1.8 · ISO 400 · 5600 K</span><span class="lab">3 Dec 2026 · 18:42</span></div>'
            f'<div class="abs vbar" style="top:720px"><span class="bi lbl">{gl("share",24)}<i class="lab">Share</i></span><span class="bi lbl">{gl("develop",24)}<i class="lab">Negative</i></span>'
            f'<span class="btn" style="flex:1;margin:0 8px">Edit</span><span class="bi lbl">{gl("close",24)}<i class="lab">Delete</i></span></div>')

def duo_settings(d):
    cats = [("aperture", "Controls"), ("layers", "Saved layers"), ("film", "Film and develop"), ("display", "Display and HDR"),
            ("haptic", "Haptics and sound"), ("storage", "Storage"), ("info", "About")]
    left = "".join(f'<div class="sr{" sel" if i == 0 else ""}">{gl(g,22)}<span class="st">{t}</span>{gl("chev",16)}</div>' for i, (g, t) in enumerate(cats))
    right = (f'<div class="ttl" style="font-size:28px;margin-bottom:16px">Controls</div><div class="lab" style="margin:0 6px 8px">Dial side</div>'
             f'<div class="segc"><span>Left</span><span class="on">Right</span></div><div class="grpbox" style="margin-top:16px">'
             f'<div class="sr"><span class="st">Flick keeps turning</span>{toggle(True)}</div><div class="sr"><span class="st">Camera Control turns the dial</span>{toggle(True)}</div>'
             f'<div class="sr"><span class="st">Show the meter</span>{toggle(True)}</div></div>' + slider(d, "Haptic strength", "Medium", 0, start=0))
    return (f'<div class="abs" style="left:24px;top:24px;width:392px"><div class="ttl" style="margin-bottom:14px">Settings</div><div class="grpbox">{left}</div></div>'
            f'<div class="abs" style="left:464px;top:24px;width:392px">{right}</div><i class="abs fold"></i>')

def ax_settings(d):
    return B.settings(d)

def frame_of(inner, cap, cls="", kind=""):
    if kind == "duo":
        return f'<figure class="pf"><div class="ph duo"><div class="scr duos {cls}">{inner}</div></div><figcaption>{cap}</figcaption></figure>'
    if kind == "land":
        return f'<figure class="pf"><div class="ph duo"><div class="scr land {cls}">{inner}<i class="home"></i></div></div><figcaption>{cap}</figcaption></figure>'
    if kind == "se":
        return f'<figure class="pf"><div class="ph se"><div class="scr se {cls}">{inner}</div><i class="hbtn"></i></div><figcaption>{cap}</figcaption></figure>'
    return phone(inner, cap, cls)

def icon_variants(d):
    if d["slug"] == "glass":  # real variants, not filters: the amber line stays bright in dark mode
        vs = [iconbox(d, 200, v, "iv-wall" if v == "clear" else "") for v in ("default", "dark", "tinted", "clear")]
    else:
        svg = B.icon(d)
        vs = [iconbox(d, 200)] + [f'<span class="ib iv-{c}" style="width:200px;height:200px">{svg}</span>' for c in ("dark", "tint", "clear")]
    caps = ("Default", "Dark", "Tinted", "Clear")
    return (f'<div class="icons">' + "".join(f'<figure>{v}<figcaption>{c}</figcaption></figure>' for v, c in zip(vs, caps)) + '</div>'
            '<div class="icons" style="margin-top:28px">' + "".join(f'<figure>{iconbox(d,s)}<figcaption>{s}</figcaption></figure>' for s in (120, 60, 40, 29)) + '</div>')

CSS2 = r"""
.am{display:block;font:700 7.5px/1 var(--fm);letter-spacing:.08em;color:var(--mut);font-style:normal;margin-top:1px}.key.on .am{color:var(--onacc)}.key:has(.am){gap:0}.key:has(.am) b{line-height:1.1}
.toast{left:50%;transform:translateX(-50%);max-width:340px;padding:10px 14px;border-radius:14px;background:var(--surf);color:var(--fg);font-size:14px;font-weight:600;text-align:center;border:var(--bw) solid var(--line);white-space:nowrap}
.toast.bad{color:var(--fg);box-shadow:0 0 0 2px var(--clip)}
.ringbd{width:410px;height:410px;border-radius:50%;-webkit-mask:radial-gradient(circle,transparent 0 175px,#000 176px 205px,transparent 206px);mask:radial-gradient(circle,transparent 0 175px,#000 176px 205px,transparent 206px);pointer-events:none}
.dial .wall{stroke:var(--fg);stroke-width:4;stroke-linecap:round}
.shut.locked{box-shadow:0 0 0 3px var(--acct),0 0 18px rgba(242,169,59,.35)}
.shut.refuse{box-shadow:0 0 0 3px var(--clip),0 0 18px rgba(255,90,78,.45)}
.shut.refuse .lz{filter:saturate(.3) brightness(.7)}
.lockchip{left:50%;transform:translateX(-50%);padding:4px 10px;border-radius:999px;background:var(--acc);color:var(--onacc);font:700 11px var(--fm);letter-spacing:.06em;outline:var(--olw) solid var(--fg)}
.bubble{left:50%;transform:translateX(-50%);padding:6px 16px;border-radius:999px;background:var(--surf);border:var(--bw) solid var(--line);font:700 26px var(--fm);color:var(--acct)}
.scr.se{width:375px;height:667px;border-radius:0}
.ph.se{padding:70px 12px 80px;border-radius:52px;position:relative}
.hbtn{position:absolute;bottom:14px;left:50%;width:54px;height:54px;margin-left:-27px;border-radius:50%;border:2px solid #333}
.se-sb{height:20px;padding:2px 10px 0;font-size:12px}
.scr.land{width:844px;height:390px}
.mss{display:flex;gap:10px;margin-bottom:10px}
.ms{position:relative;display:flex;flex-direction:column;gap:4px;width:64px;align-items:center}
.msp{display:block;width:64px;height:48px;overflow:hidden;border-radius:calc(var(--r) * .35)}
.ms i{font:600 10.5px var(--fm);color:var(--mut);font-style:normal;white-space:nowrap}
.ms.on .msp{outline:2.5px solid var(--acct);outline-offset:2px}.ms.on i{color:var(--fg)}
.crv{display:block;background:var(--surf);border-radius:calc(var(--r) * .5);border:1px solid var(--line)}
.hb{fill:var(--mut);opacity:.18}.cdiag{stroke:var(--mut);stroke-dasharray:3 4;fill:none}.cgrid{stroke:var(--line);fill:none}
.cline{stroke:var(--fg);stroke-width:2.5;fill:none}.ch{fill:var(--bg);stroke:var(--fg);stroke-width:2}.ch.on{fill:var(--acct);stroke:var(--acct)}
.crop{box-shadow:0 0 0 400px rgba(0,0,0,.55);border:1.5px solid #fff}
.crop i{position:absolute;width:20px;height:20px;border:4px solid #fff}
.crop .c1{left:-4px;top:-4px;border-width:4px 0 0 4px}.crop .c2{right:-4px;top:-4px;border-width:4px 4px 0 0}.crop .c3{left:-4px;bottom:-4px;border-width:0 0 4px 4px}.crop .c4{right:-4px;bottom:-4px;border-width:0 4px 4px 0}
.third{position:absolute;inset:0;background:linear-gradient(90deg,transparent 33%,rgba(255,255,255,.4) 33% calc(33% + 1px),transparent 0 66%,rgba(255,255,255,.4) 66% calc(66% + 1px),transparent 0),linear-gradient(transparent 33%,rgba(255,255,255,.4) 33% calc(33% + 1px),transparent 0 66%,rgba(255,255,255,.4) 66% calc(66% + 1px),transparent 0)}
.acts{display:flex;justify-content:space-around;margin:8px 0}
.bi.lbl{flex-direction:column;width:auto;min-width:64px;height:58px;gap:3px}.bi.lbl .lab{text-transform:none;letter-spacing:0;font-size:11px}
.mk .st b,.neg b,.sr .st b{display:block;font-weight:600;font-size:16px}.sr .st .lab{text-transform:none;letter-spacing:0;font-size:12px}
.mksw{display:block;width:28px;height:28px;border-radius:8px}.mk.on{background:var(--surf2)}
.mk{min-height:58px}.mkt{display:flex}
.mskov{inset:0;background:linear-gradient(180deg,rgba(91,139,214,.45),rgba(91,139,214,.3) 45%,transparent 58%);mix-blend-mode:normal}
.orig{left:12px;top:12px;background:rgba(0,0,0,.65);color:#fff}
.two2{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin:16px 0 14px}
.rth{display:block;width:56px;height:42px;overflow:hidden;border-radius:calc(var(--r) * .3);flex:none}
.sheet .grpbox .sr{min-height:62px}
.sheet .btn{margin-top:4px}
.lyr{width:30px;height:30px;position:relative;flex:none}
.lyr::before,.lyr::after{content:"";position:absolute;left:3px;right:3px;height:14px;border-radius:4px;border:1.5px solid var(--fg);background:var(--surf2)}
.lyr::before{top:4px;opacity:.55}.lyr::after{top:12px}
.sr.dim{opacity:1}.sr.dim .st b,.sr.dim .lyr{opacity:.5}
.negl .sr{min-height:60px;padding:9px 14px;gap:14px}.negl .st{min-width:0;line-height:1.25}.negl .st .lab{display:block;margin-top:3px;line-height:1.35}.negl .tg,.negl .sr>.lab{flex:none}
.negl .sr.dim .st b{opacity:1;color:var(--mut)}
.vmeta{left:20px;right:20px;display:flex;flex-direction:column;gap:8px;align-items:flex-start}
.vbar{left:12px;right:12px;display:flex;align-items:center}
.sr.sel{background:var(--surf2);box-shadow:inset 3px 0 0 var(--acct)}
.duos .grpbox{margin-bottom:14px}
.iv-dark svg{filter:brightness(.55) contrast(1.15)}.iv-dark{background:#000}
.iv-tint{background:#1A1A1A}.iv-tint svg{filter:grayscale(1) sepia(1) hue-rotate(-12deg) saturate(2.2) brightness(.9);mix-blend-mode:screen}
.iv-clear,.iv-wall{background:linear-gradient(160deg,#5B6C8A,#C99A6A)}.iv-clear svg{filter:grayscale(1) contrast(1.2);opacity:.55;mix-blend-mode:luminosity}
.a11y-rt .key,.a11y-rt .pill,.a11y-rt .sheet,.a11y-rt .read,.a11y-rt .grpbox,.a11y-rt .chip,.a11y-rt .toast{backdrop-filter:none!important;-webkit-backdrop-filter:none!important;background:var(--surf)!important;border:1px solid var(--line)!important}
.a11y-rt .key.on{background:var(--acc)!important}.a11y-rt .read{color:var(--fg)!important}.a11y-rt .ringbd{display:none}.a11y-rt .dial .band{fill:var(--surf)!important}.a11y-rt .bd{filter:brightness(.15)!important}
.a11y-ic .key,.a11y-ic .pill,.a11y-ic .read,.a11y-ic .btn,.a11y-ic .shut{outline:2px solid var(--fg)!important;outline-offset:0}.a11y-ic .dial .band{stroke:var(--fg)!important;stroke-width:2.5}.a11y-ic .lab,.a11y-ic .key i{color:var(--fg)}.a11y-ic .key.on i{color:var(--onacc)}
.ax .st{font-size:34px;line-height:1.15;flex:1 1 60%}.ax .sr{flex-wrap:wrap;min-height:64px;padding:12px 16px;row-gap:2px}.ax .rv{font-size:28px;order:3;flex-basis:100%;padding-left:34px;color:var(--mut)}.ax .sr>svg:last-child{order:2}.ax .ttl{font-size:44px}
.ax3 .frame .read{top:auto!important;bottom:10px;height:auto;flex-wrap:wrap;justify-content:center;gap:4px 16px;padding:8px 10px;font-size:22px}
.ax5 .key{display:none}.ax5 .tv:not(.on){display:none}.ax5 .tv.on{font-size:20px}
.axkey{left:50%;transform:translateX(-50%);display:flex;flex-direction:column;align-items:center;padding:8px 22px;border-radius:999px;background:var(--acc);color:var(--onacc);outline:var(--olw) solid var(--fg)}.axkey i{font:700 15px var(--fm);letter-spacing:.06em;text-transform:uppercase;font-style:normal}.axkey b{font:700 34px var(--fm)}
.a11y-rm .sheet{opacity:.82}.rmnote{left:50%;top:120px;transform:translateX(-50%);padding:6px 12px;border-radius:999px;background:rgba(0,0,0,.7);color:#fff;font:600 12px var(--fm);white-space:nowrap}
.vofocus{border-radius:14px;box-shadow:0 0 0 3px #000,0 0 0 6px #fff,0 0 0 8px #000;z-index:5}
.vocap{left:60px;right:16px;padding:12px 14px;border-radius:12px;background:rgba(0,0,0,.82);color:#fff;font:500 15px/1.35 var(--fd);z-index:5}
.tilt .read{translate:calc(var(--tx,0) * 2px) calc(var(--ty,0) * 2px)}
.tilt .pill{translate:calc(var(--tx,0) * 4px) calc(var(--ty,0) * 4px)}
.tilt .key,.tilt .dial,.tilt .ringbd,.tilt .toast{translate:calc(var(--tx,0) * 6px) calc(var(--ty,0) * 6px)}
.tilt .shut{translate:calc(var(--tx,0) * 9px) calc(var(--ty,0) * 9px)}
.tilt *{transition:translate .12s linear}
@media (prefers-reduced-motion:reduce){.tilt *{translate:none!important}}
.ho{width:100%;border-collapse:collapse;font-size:14px}
.ho th{text-align:left;font:600 11px var(--fm);letter-spacing:.08em;text-transform:uppercase;color:var(--mut);padding:8px 6px;border-bottom:1px solid var(--line)}
.ho td{padding:8px 6px;border-bottom:1px solid var(--line);vertical-align:top}
.ho code,.code{font:500 12.5px var(--fm)}
.sq{display:inline-block;width:16px;height:16px;border-radius:4px;vertical-align:middle;margin-right:6px;border:1px solid rgba(127,127,127,.4)}
pre.code{background:var(--surf);border:1px solid var(--line);border-radius:12px;padding:16px;overflow:auto;line-height:1.5;color:var(--fg)}
.cmp{display:grid;grid-template-columns:repeat(3,1fr);gap:20px}
"""

TILT_JS = """<script>
document.querySelectorAll('.tilt').forEach(s=>{s.addEventListener('pointermove',e=>{const r=s.getBoundingClientRect();s.style.setProperty('--tx',((e.clientX-r.left)/r.width-.5)*2);s.style.setProperty('--ty',((e.clientY-r.top)/r.height-.5)*2)});s.addEventListener('pointerleave',()=>{s.style.setProperty('--tx',0);s.style.setProperty('--ty',0)})});
</script>"""

def css_for(ds):
    return B.BASE + CSS2 + "".join(B.vars_block(d) + B.scoped(REFINE[d["slug"]], d["n"]) for d in ds)

def handoff(d):
    names = {"bg": "background", "surf": "surface", "surf2": "raised", "fg": "label", "mut": "secondaryLabel", "line": "separator",
             "acc": "litFill", "onacc": "onLit", "acct": "accent", "clip": "clip"}
    use = {"bg": "Screen", "surf": "Plates, sheets, keys", "surf2": "Pressed, selected rows", "fg": "Text, glyphs", "mut": "Labels, secondary text",
           "line": "Hairlines, outlines", "acc": "Lit key, main action", "onacc": "Text on lit fill", "acct": "Accent text and marks", "clip": "Clip, refusal, red lens"}
    if d["slug"] == "glass":
        # Map onto the names the app already has (liquid-glass-spec.md); clip is the system red, not a token.
        ex = {"bg": ("GalleryStyle.background", "make light/dark"), "surf": ("ControlStyle.plate", "make light/dark"),
              "surf2": ("ControlStyle.plateRaised", "new"), "fg": (".primary", "system"), "mut": ("GalleryStyle.labelColour", "make light/dark"),
              "line": ("ControlStyle.hairline", "new"), "acc": ("Color.amber", "keep"), "onacc": ("SettingsStyle.onAmber", "keep"),
              "acct": ("Color.amberText", "new"), "clip": ("Color.red", "system")}
        hx = lambda k, m: "system" if k == "clip" else d[m][k]
        rows = "".join(f'<tr><td><code>{ex[k][0]}</code><br><span class="lab">{ex[k][1]}</span></td><td><span class="sq" style="background:{d["dark"][k]}"></span><code>{hx(k, "dark")}</code></td>'
                       f'<td><span class="sq" style="background:{d["light"][k]}"></span><code>{hx(k, "light")}</code></td><td>{use[k]}</td></tr>' for k in names)
        c = lambda k: f'Color(light: 0x{d["light"][k][1:]}, dark: 0x{d["dark"][k][1:]})'
        swift = ("// Keep as they are\nColor.amber              // 0xFFB057\nColor.amberDeep          // 0xFF8F2B, gradient end\nSettingsStyle.onAmber    // 0x1C1305\n\n"
                 f"// Make these light/dark pairs\nGalleryStyle.background  = {c('bg')}\nControlStyle.plate       = {c('surf')}\nGalleryStyle.labelColour = {c('mut')}\n\n"
                 f"// New\nControlStyle.plateRaised = {c('surf2')}\nControlStyle.hairline    = {c('line')}\nColor.amberText          = {c('acct')}\n\n"
                 "// System: text is .primary; clip, refusal and the red lens are .red")
    else:
      rows = "".join(f'<tr><td><code>Color.lat.{names[k]}</code></td><td><span class="sq" style="background:{d["dark"][k]}"></span><code>{d["dark"][k]}</code></td>'
                     f'<td><span class="sq" style="background:{d["light"][k]}"></span><code>{d["light"][k]}</code></td><td>{use[k]}</td></tr>' for k in names)
      swift = "extension Color {\n  enum lat {\n" + "".join(
          f'    static let {names[k]} = Color(light: 0x{d["light"][k][1:]}, dark: 0x{d["dark"][k][1:]})\n' for k in names) + "  }\n}"
    fd = d["fd"].split(",")[0].strip('"'); fb = d["fb"].split(",")[0].strip('"'); fm = d["fm"].split(",")[0].strip('"')
    sys = {"-apple-system": "SF Pro", "ui-rounded": "SF Pro Rounded", "ui-monospace": "SF Mono"}
    fd, fb, fm = (sys.get(x, x) for x in (fd, fb, fm))
    caps = d["slug"] != "pebble"
    type_rows = [("Large title", fd, "34", "Bold", "−0.4"), ("Title", fd, "28", "Bold", "−0.3"), ("Body", fb, "17", "Regular", "0"),
                 ("Readout", fm, "13–14", "Medium", "0 · tabular"), ("Key value", fm, "14", "Semibold", "0 · tabular"),
                 ("Label", fm, "11", "Semibold", "+8% · caps" if caps else "0 · sentence case"), ("Dial numbers", fm, "11 / 13 lit", "Medium / Bold", "0")]
    sp = SPEC[d["slug"]]
    return (f'<div class="row3"><div class="card" style="grid-column:1/-1"><div class="lab">Colour tokens · both modes pass WCAG AA (see top)</div>'
            f'<table class="ho"><tr><th>Token</th><th>Dark</th><th>Light</th><th>Use</th></tr>{rows}</table>'
            f'<pre class="code">{swift}</pre></div>'
            f'<div class="card" style="grid-column:1/-1"><div class="lab">Type scale · Dynamic Type relative</div><table class="ho"><tr><th>Role</th><th>Face</th><th>pt</th><th>Weight</th><th>Tracking</th></tr>'
            + "".join(f'<tr><td>{a}</td><td>{b}</td><td>{c}</td><td>{e}</td><td>{f}</td></tr>' for a, b, c, e, f in type_rows) + '</table>'
            f'<div class="lab" style="margin-top:16px">Shape</div><table class="ho"><tr><td>Corner radius</td><td>'
            + (f'<code>{d["r"]} pt</code> plates and sheets · keys are circles or capsules' if d["slug"] == "glass" else f'<code>{d["r"]} pt</code> controls · <code>{d["r"]+10} pt</code> sheets')
            + '</td></tr>'
            f'<tr><td>Hairline</td><td><code>{d["bw"]} pt</code></td></tr><tr><td>Glyph stroke</td><td><code>{d["gw"]} pt, {d["cap"]} caps</code></td></tr>'
            f'<tr><td>Spacing</td><td><code>4 · 8 · 12 · 16 · 24 · 32</code></td></tr><tr><td>Minimum target</td><td><code>44 × 44 pt</code></td></tr></table></div>'
            f'<div class="card" style="grid-column:1/-1"><div class="lab">Motion</div><table class="ho"><tr><th>Where</th><th>SwiftUI</th><th>Feel</th></tr>'
            + "".join(f'<tr><td>{a}</td><td><code>{b}</code></td><td>{c}</td></tr>' for a, b, c in sp["motion"]) + '</table></div>'
            f'<div class="card" style="grid-column:1/-1"><div class="lab">Haptics · from MechanismHaptics events</div><table class="ho"><tr><th>Event</th><th>Feedback</th></tr>'
            + "".join(f'<tr><td>{a}</td><td><code>{b}</code></td></tr>' for a, b in sp["haptics"]) + '</table>'
            f'<div class="lab" style="margin-top:16px">Build notes</div><ul class="fl2" style="padding-left:18px;margin:10px 0 0">' + "".join(f"<li>{n}</li>" for n in sp["notes"]) + '</ul></div></div>')

def fpage(d):
    ph = lambda inner, cap, cls="": phone(inner, cap, cls)
    keyvals = lambda **kw: [kw.get(k, v) for k, v in zip(("s", "i", "a", "f", "w"), [v for _, v in B.KEYS])]
    cams = [
        ph(cam(d), "Ready · speed lit · tilt the mouse over it", "tilt"),
        ph(cam(d, lit=1, vals=keyvals(i="800"), extra='<div class="abs bubble" style="top:540px">ISO 800</div>'), "Turning · ISO lit, value rides above the dial"),
        ph(cam(d, lit=2, vals=keyvals(a="1.8"), auto=(2,), walls=True, toast=("This lens's aperture is fixed at ƒ1.8", 540)), "Refused · fixed aperture, walls on the ring"),
        ph(cam(d, lens_state="locked", extra='<div class="abs lockchip" style="top:544px">AE · AF LOCK</div>'), "Lens rested · exposure and focus locked"),
        ph(cam(d, lens_state="refuse", toast=("Storage full · free 400 MB to shoot", 540)), "Lens refuses · red, and says why"),
        ph(cam(d, auto=(1,), vals=keyvals(i="640")), "ISO on automatic · AUTO mark"),
    ]
    sizes = [frame_of(small_phone(d), "Small phone · rim covers the frame's edge", kind="se"),
             frame_of(corner(d, 844, 390, Rk=162, Rb=(206, 236), lr=34, dk=46, duo=False), "iPhone sideways · corner dial", kind="land"),
             frame_of(corner(d, 880, 600), "Open Duo · dial right", kind="duo"),
             frame_of(corner(d, 880, 600, side="left"), "Open Duo · dial left", kind="duo")]
    vo = ('<div class="abs vofocus" style="left:44px;top:756px;width:68px;height:54px"></div>'
          '<div class="abs vocap" style="top:150px">Speed, 1/125. Selected. Adjustable. Swipe up or down to change it.</div>')
    a11y = [ph(cam(d), "Reduce Transparency · solid plates", "a11y-rt"), ph(cam(d), "Increase Contrast · hard edges", "a11y-ic"),
            ph(cam(d), "Text at AX3 · readings at full size, in two rows", "ax3"),
            ph(cam(d, extra='<div class="abs axkey" style="top:676px"><i>Speed</i><b>1/125</b></div>'), "Text above AX3 · the dial shows only the lit key", "ax3 ax5"),
            ph(B.settings(d), "Text at AX3 · values move under the label", "ax"),
            ph(B.picker(d) + '<div class="abs rmnote">Fades in · 150 ms · no glass morph</div>', "Reduce Motion · sheets fade, tilt is off", "a11y-rm"),
            ph(cam(d, extra=vo), "VoiceOver · the Speed key in focus, caption shows the spoken text", "a11y-vo")]
    vo_rows = [("Speed key", "Speed, 1/125. Selected. Adjustable."), ("ISO key on automatic", "ISO, 640, automatic. Adjustable."),
               ("A held key", "Speed, 1/125, held."), ("Aperture on a fixed lens", "Aperture, ƒ1.8, fixed."),
               ("Dial", "Shutter speed, 1/125. Adjustable. Swipe up or down to change it."),
               ("Lens", "Release. Rest to lock exposure and focus, press to take the picture."),
               ("Lens when locked", "Release. Exposure and focus locked."), ("Lost-highlights badge", "Frame 4. Lost highlights.")]
    a11y_note = ('<div class="card" style="margin-top:28px"><div class="lab">VoiceOver strings · name, value, mark</div><table class="ho">'
                 '<tr><th>Element</th><th>Spoken</th></tr>' + "".join(f'<tr><td>{a}</td><td>{b}</td></tr>' for a, b in vo_rows) + '</table></div>')
    return f"""<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Latitude 2 · finalist · {d['name']}</title><style>{css_for([d])}</style></head>
<body class="d{d['n']}" data-start="{d['mode']}">{B.DEFS}{DEFS2}<div class="page">
<div class="top"><a class="back" href="index.html">← The three finalists</a>{B.mode_switch()}</div>
<div class="num">Finalist · direction {d['n']:02d}</div><h1 class="ttl">{d['name']}</h1><p class="tag">{d['line']}</p><p class="lede">{d['idea']}</p>
<section><h2>Palette, type and touch</h2><div class="row3"><div class="card"><div class="lab">Dark</div><div class="pal">{''.join(f'<span style="background:{d["dark"][k]};color:{d["dark"]["bg"] if k in ("fg","mut","acc") else d["dark"]["fg"]}">{k}<br>{d["dark"][k]}</span>' for k in ("bg","surf","fg","mut","acc"))}</div>
<div class="lab">Light</div><div class="pal">{''.join(f'<span style="background:{d["light"][k]};color:{d["light"]["bg"] if k in ("fg","mut") else d["light"]["onacc"] if k == "acc" else d["light"]["fg"]}">{k}<br>{d["light"][k]}</span>' for k in ("bg","surf","fg","mut","acc"))}</div>
<table class="ct">{''.join(f'<tr><td>{r[0]} · dark / light</td><td>{r[3]:.1f} / {s[3]:.1f}</td><td class="ok">AA</td></tr>' for r, s in zip(B.checks(d['dark']), B.checks(d['light'])))}</table></div>
<div class="card tsamp"><div class="lab">Type</div><div class="ttl" style="font-size:40px;margin-top:8px">Latitude 2</div><div style="font-size:17px">Develop any frame again, with any film.</div>
<div style="font:600 15px var(--fm)">1/125 · ƒ1.8 · ISO 400 · 5600 K</div><p class="p" style="margin-top:12px">{d['type']}</p></div>
<div class="card"><div class="lab">How it feels to touch</div><ul class="fl2" style="padding-left:18px;margin:12px 0 0">{''.join(f'<li>{f}</li>' for f in d['feel'])}</ul></div></div></section>
<section><h2>1 · App icon · iOS 26 variants</h2>{icon_variants(d)}</section>
<section><h2>2 · Launch and tour</h2><div class="phones">{ph(B.splash(d),'Launch')}{ph(B.tour(d,1),'Tour 1')}{ph(B.tour(d,2),'Tour 2')}{ph(B.tour(d,3),'Tour 3')}</div></section>
<section><h2>3 · Camera states</h2><div class="phones">{''.join(cams)}</div></section>
<section><h2>4 · Every screen size</h2><div class="phones">{''.join(sizes)}</div></section>
<section><h2>5 · Film</h2><div class="phones">{ph(B.picker(d),'Film sheet')}{ph(ed_film(d),'Editor · Film group')}</div></section>
<section><h2>6 · Editor</h2><div class="phones">{ph(B.editor(d,'light'),'Light')}{ph(ed_compare(d),'Hold to compare')}{ph(ed_curve(d),'Curve')}{ph(B.editor(d,'mixer'),'Mixer')}{ph(B.editor(d,'grade'),'Grade')}{ph(ed_crop(d),'Crop')}{ph(ed_masks(d),'Masks')}{ph(recipes(d),'Recipes')}</div></section>
<section><h2>7 · Library</h2><div class="phones">{ph(B.gallery(d),'Rolls')}{ph(B.roll(d),'Roll')}{ph(viewer(d),'Frame')}{ph(negative(d),'The negative')}{ph(B.export(d),'Export')}</div></section>
<section><h2>8 · Settings</h2><div class="phones">{ph(B.settings(d),'iPhone')}{frame_of(duo_settings(d),'Open Duo · categories left of the fold', kind='duo')}</div></section>
<section><h2>9 · Accessibility modes</h2><div class="phones">{''.join(a11y)}</div>{a11y_note if d["slug"] == "glass" else ""}</section>
<section><h2>10 · Empty states, badges, glyphs, recipe notice</h2>{B.assets(d)}</section>
<section><h2>11 · Handoff</h2>{handoff(d)}</section>
</div>{B.TOGGLE_JS}{TILT_JS}</body></html>"""

def findex():
    rows = []
    for d in FIN:
        rows.append(f"""<div class="ir d{d['n']}"><div>{iconbox(d,88)}<div class="num" style="margin-top:14px">Direction {d['n']:02d}</div>
<div class="ttl" style="font-size:34px">{d['name']}</div><p class="tag" style="margin:6px 0 0">{d['line']}</p>
<p class="p" style="font-size:14px;margin-top:10px">{SPEC[d['slug']]['notes'][0]}</p><a class="open" href="{d['n']:02d}-{d['slug']}.html">Open the finalist →</a></div>
<div class="phones">{phone(cam(d),'Camera')}{phone(cam(d, lit=2, vals=['1/125','400','1.8','AF','5600'], auto=(2,), walls=True, toast=("This lens's aperture is fixed at ƒ1.8", 540)),'Refused')}{phone(ed_film(d),'Film group')}{phone(ed_curve(d),'Curve')}{phone(negative(d),'The negative')}{phone(B.gallery(d),'Rolls')}</div></div>""")
    css = css_for(FIN) + """
.ix{display:grid;gap:22px}
.ir{display:grid;grid-template-columns:280px 1fr;gap:24px;align-items:start;padding:24px;border-radius:22px;background:var(--bg);color:var(--fg);border:1px solid var(--line)}
.ir .phones{gap:14px;flex-wrap:nowrap;overflow-x:auto;padding-bottom:6px;--z:.36}
.ir .pf figcaption{font-size:11px}.ir a.open{display:inline-flex;align-items:center;min-height:44px;font-weight:600}
body.ixb{color:#161616;font-family:-apple-system,system-ui,sans-serif;background:#F1F0ED}body.ixb:not(.light){background:#0C0C0D;color:#EEE}
.ixh .mode{background:transparent;border-color:#8888}.ixh .mode button{color:inherit}.ixh .mode button[aria-pressed=true]{background:#888;color:#fff}
"""
    return f"""<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Latitude 2 · three finalists</title><style>{css}</style></head><body class="ixb" data-start="dark">{B.DEFS}{DEFS2}<div class="page">
<div class="top ixh"><div><a class="back" href="../index.html" style="color:inherit;opacity:.7">← All ten directions</a>
<h1 class="ttl" style="font-family:-apple-system,system-ui;color:inherit">Three finalists</h1>
<p class="tag" style="color:inherit;opacity:.7;max-width:760px">Instrument, Liquid Glass and Pebble, refined. Each page now covers every camera state, every screen size, all of the editor's key groups, the negative, recipes, Duo settings, accessibility modes and a handoff table of tokens, type, motion and haptics.</p></div>{B.mode_switch()}</div>
<div class="ix" style="margin-top:28px">{''.join(rows)}</div></div>{B.TOGGLE_JS}</body></html>"""

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for d in FIN:
        open(os.path.join(OUT, f"{d['n']:02d}-{d['slug']}.html"), "w").write(fpage(d))
    open(os.path.join(OUT, "index.html"), "w").write(findex())
    print("wrote", len(FIN), "finalists and finalists/index.html")
