"""The ten design directions for Latitude 2: palette, type, control variants and touch notes.

build.py turns this data into one page per direction, an SVG icon each and index.html.
Every colour pair used for text is checked against WCAG AA by build.py before anything is written.
"""

# Theme keys: bg, surf, surf2, fg, mut, line, acc (fill of the lit control), onacc (text on acc),
# acct (accent used as text or a thin mark on bg/surf), clip (lost highlights).
# outline: the lit fill is too close to bg for 3:1, so lit controls also get a 2 pt outline in --fg.

D = [
 dict(n=1, slug="instrument", name="Instrument",
  line="Machined aluminium, engraved scales, one amber needle.",
  idea="Latitude as a precision instrument. Every surface reads as anodised aluminium or graphite; labels are engraved, not printed; the dial is a knurled ring you can almost feel. Amber is the needle on a gauge: it marks only the value in play. Nothing decorates; the beauty is in the tolerances.",
  mode="dark",
  dark=dict(bg="#121315", surf="#1D1F22", surf2="#2A2D31", fg="#ECEAE4", mut="#A3A29C", line="#3A3D42", acc="#F2A93B", onacc="#1A1205", acct="#F2A93B", clip="#FF5A4E"),
  light=dict(bg="#E7E6E1", surf="#F4F3EF", surf2="#D6D5CF", fg="#17181A", mut="#55565A", line="#B4B3AD", acc="#8A4F00", onacc="#FFFFFF", acct="#8A4F00", clip="#C62A1F"),
  fd='"DIN Alternate","DIN Condensed","Helvetica Neue",sans-serif', fb='-apple-system,"SF Pro Text",system-ui,sans-serif', fm='"SF Mono",ui-monospace,Menlo,monospace',
  type="DIN Alternate for scales and numbers, SF Pro for sentences, SF Mono for live readings. Labels are 11 pt caps with +8% tracking, like engraving.",
  r=14, bw=1, gw=1.6, cap="round", dial="arc", knurl=True, shutter="chrome", keys="pill", slider="ruler", swatch="circle", stock="canister", wheel="ring", gallery="grid", groups="caps",
  feel=["Dial: a knurled ring that spins with inertia; a light tick each third stop, a firm detent at full stops and a hard wall at the end of travel.",
        "Lens: sits in a recessed chrome socket. Resting a finger dims the rim (locked); pressing sinks it 2 pt with a crisp snap.",
        "Keys: engraved pills. A lit key gains an amber needle under its value; the press is a short, dry click.",
        "Sliders: a printed scale moves under a fixed needle, like a vernier. Double-tap snaps back to zero with a single tick.",
        "Grade wheels: the puck moves with friction, slower near the centre so small tints are easy."],
  extra="""
& .scr{background-image:repeating-linear-gradient(90deg,rgba(255,255,255,.018) 0 1px,transparent 1px 3px)}
& .key{box-shadow:inset 0 1px 0 rgba(255,255,255,.08),inset 0 -1px 0 rgba(0,0,0,.4)}
& .key.on{background:var(--surf2);color:var(--fg);box-shadow:inset 0 -3px 0 var(--acct)}
& .key.on b{color:var(--acct)}
& .ttl{font-family:var(--fd);letter-spacing:.02em}
"""),

 dict(n=2, slug="slab", name="Slab",
  line="Raw brutalist type, hard borders, safety yellow.",
  idea="A camera that refuses to be pretty. Thick black rules, square corners, a typewriter face and one safety-yellow fill for whatever is live. Every control is a labelled box with a visible edge, so nothing hides and nothing floats. Shadows are hard offsets, as if the interface were cut from card and stacked.",
  mode="dark",
  dark=dict(bg="#000000", surf="#111111", surf2="#1E1E1E", fg="#FFFFFF", mut="#BDBDBD", line="#FFFFFF", acc="#FFE600", onacc="#000000", acct="#FFE600", clip="#FF4D4D"),
  light=dict(bg="#FFFFFF", surf="#F2F2F2", surf2="#E2E2E2", fg="#000000", mut="#3D3D3D", line="#000000", acc="#FFE600", onacc="#000000", acct="#5C4D00", clip="#C40000", outline=True),
  fd='"Arial Black","Helvetica Neue",sans-serif', fb='"Courier New",Courier,monospace', fm='"Courier New",Courier,monospace',
  type="Arial Black for titles in caps, Courier New Bold for everything else: labels, readings and sentences. No weights in between.",
  r=0, bw=3, gw=3, cap="square", dial="segment", knurl=False, shutter="square", keys="box", slider="bar", swatch="square", stock="square", wheel="pad", gallery="list", groups="tabs",
  feel=["Dial: a row of hard segments under a huge readout. Dragging steps one segment at a time with a heavy thunk; no flick, no glide.",
        "Shutter: a square block with a 6 pt offset shadow. Pressing drops it into its shadow (0 offset) — you see it bottom out.",
        "Keys: boxed labels. The lit key fills yellow and inverts; pressing is instant with a strong haptic.",
        "Sliders: a solid bar fills from the centre. Each 10% is a notch you can feel.",
        "Grade: a square pad, not a wheel. The puck is a square that snaps to an 11×11 grid unless you hold."],
  extra="""
& .scr{text-transform:uppercase;font-weight:700}
& .key,& .btn,& .sw,& .stk,& .row,& .seg i{border:3px solid var(--line)}
& .btn,& .shut{box-shadow:6px 6px 0 var(--line)}
& .ttl{font-family:var(--fd);text-transform:uppercase;letter-spacing:-.02em}
& .p{text-transform:none}
"""),

 dict(n=3, slug="raster", name="Raster",
  line="Swiss grid, Helvetica, one red.",
  idea="International Typographic Style applied to a camera. A strict 8-column grid, flush-left Helvetica, numbers set large, and a single signal red for the value being changed. Controls are text and hairlines; the picture is the only image. It is quiet until you touch it, then the red tells you exactly where you are.",
  mode="light",
  dark=dict(bg="#0E0E0E", surf="#1A1A1A", surf2="#262626", fg="#F5F5F5", mut="#A8A8A8", line="#3A3A3A", acc="#E3170A", onacc="#FFFFFF", acct="#FF4A3D", clip="#FF4A3D"),
  light=dict(bg="#FFFFFF", surf="#F4F4F4", surf2="#E6E6E6", fg="#0A0A0A", mut="#5E5E5E", line="#D0D0D0", acc="#E3170A", onacc="#FFFFFF", acct="#D01406", clip="#D01406"),
  fd='"Helvetica Neue",Helvetica,Arial,sans-serif', fb='"Helvetica Neue",Helvetica,Arial,sans-serif', fm='"Helvetica Neue",Helvetica,Arial,sans-serif',
  type="Helvetica Neue only: Bold 44 pt for titles, Medium 17 for body, tabular figures for readings. Hierarchy comes from size and position, never colour.",
  r=0, bw=1, gw=1.25, cap="butt", dial="ruler", knurl=False, shutter="ring", keys="text", slider="track", swatch="square", stock="card", wheel="cross", gallery="grid", groups="text",
  feel=["Dial: a hairline ruler slides under a fixed red index. Light ticks; the motion is linear and stops dead at the ends.",
        "Shutter: a thin ring with the magnified centre inside. Pressing fills the ring red for one frame.",
        "Keys: plain words. The lit key is red and underlined; there is no box to aim at, but each word sits in a 44 × 64 pt target.",
        "Sliders: 1 pt track, 22 pt knob. The value is printed large at the right and changes in step with ticks.",
        "Grade: a crosshair circle. The puck is the only colour in the panel."],
  extra="""
& .ttl{font-weight:700;letter-spacing:-.03em}
& .lab{text-transform:none;letter-spacing:0;font-weight:500}
"""),

 dict(n=4, slug="safelight", name="Safelight",
  line="Darkroom red that keeps your night vision.",
  idea="The app behaves like a darkroom. In the dark it draws everything in safelight red on black, so your eyes stay adapted at night and the screen never flares in a dim room. In the light it turns into fixer-tray paper: warm white, ink and red. Contact sheets have sprocket holes, frames have numbers, and developing a roll feels like a ritual.",
  mode="dark",
  dark=dict(bg="#0A0505", surf="#170B0B", surf2="#241212", fg="#FF9C8F", mut="#CC7268", line="#3A1A18", acc="#FF3B2F", onacc="#1A0000", acct="#FF5A4D", clip="#FFFFFF"),
  light=dict(bg="#F5EFE8", surf="#FBF7F2", surf2="#E9DFD4", fg="#2A0F0C", mut="#6E4A44", line="#D9C7B8", acc="#B3170C", onacc="#FFFFFF", acct="#A3150B", clip="#B3170C"),
  fd='"Avenir Next Condensed","Avenir Next",sans-serif', fb='"Avenir Next",-apple-system,sans-serif', fm='Menlo,ui-monospace,monospace',
  type="Avenir Next Condensed Demi Bold, wide-tracked caps, for titles; Avenir Next for text; Menlo for frame numbers and readings, as on a film rebate.",
  r=8, bw=1, gw=1.6, cap="round", dial="ruler", knurl=False, shutter="lens", keys="round", slider="notch", swatch="circle", stock="strip", wheel="cross", gallery="sheet", groups="caps",
  feel=["Dial: a ruler printed like a film rebate, with frame-number style marks. Soft ticks, nothing bright moves fast.",
        "Lens: a dim red ring that warms when you rest on it, then a low thud on press. No white flash, ever, in dark mode.",
        "Keys: round tokens. The lit one glows red; others are outlines only.",
        "Sliders: a dotted line with a diamond. Notches every 25% feel like the click-stops on an enlarger timer.",
        "The picture itself is never tinted: only the interface goes red, so the preview still matches the file. Lost highlights show in white, the only non-red mark."],
  extra="""
& .on b,& .acct{text-shadow:0 0 10px rgba(255,59,47,.55)}
& .ttl{font-family:var(--fd);text-transform:uppercase;letter-spacing:.14em;font-weight:600}
.light & .on b,.light & .acct{text-shadow:none}
"""),

 dict(n=5, slug="glass", name="Liquid Glass",
  line="Native iOS 26: lensing glass over the picture.",
  idea="The most Apple-native answer. Every control is a sheet of Liquid Glass that bends the picture behind it, with a bright specular edge and depth that follows tilt. Amber is the system tint for the active control. It feels like a first-party app that happens to be the best camera on the phone, and it inherits every accessibility setting for free.",
  mode="dark",
  dark=dict(bg="#05070A", surf="#1C2430", surf2="#2A3442", fg="#F4F7FB", mut="#AAB4C2", line="#3A4656", acc="#FFB057", onacc="#1C1305", acct="#FFB057", clip="#FF453A"),
  light=dict(bg="#E9EEF4", surf="#FFFFFF", surf2="#D5DDE7", fg="#0B1220", mut="#4D5869", line="#C2CCD8", acc="#FFB057", onacc="#1C1305", acct="#8F5300", clip="#FF3B30", outline=True),
  fd='-apple-system,"SF Pro Display",system-ui,sans-serif', fb='-apple-system,"SF Pro Text",system-ui,sans-serif', fm='ui-monospace,"SF Mono",Menlo,monospace',
  type="SF Pro throughout, at Dynamic Type sizes; SF Mono for readings. Titles use the large-title style; nothing custom to load.",
  r=22, bw=1, gw=1.7, cap="round", dial="arc", knurl=True, shutter="lens", keys="pill", slider="track", swatch="circle", stock="card", wheel="ring", gallery="grid", groups="chips",
  feel=["Dial: a glass ring rising from the bottom edge; it lenses the picture as it turns. Ticks each third stop, firmer at full stops, a wall at the ends.",
        "Lens: a glass bead in a recessed socket showing the magnified centre. Rest to lock (bump), press to shoot (snap), and the glass flexes.",
        "Keys: glass capsules. The lit one tints amber and lifts one layer nearer, so it moves more with tilt.",
        "Sliders: system capsule tracks with a glass knob that grows under the finger.",
        "Reduce Transparency swaps all glass for solid dark plates; Increase Contrast adds hard edges."],
  extra="""
& .glass,& .key,& .sheet,& .bar,& .pill{background:rgba(40,52,68,.5)!important;backdrop-filter:blur(18px) saturate(1.6);-webkit-backdrop-filter:blur(18px) saturate(1.6);box-shadow:inset 0 1px 0 rgba(255,255,255,.28),inset 0 0 0 1px rgba(255,255,255,.1),0 8px 24px rgba(0,0,0,.35)}
.light & .glass,.light & .key,.light & .sheet,.light & .bar,.light & .pill{background:rgba(255,255,255,.62)!important;box-shadow:inset 0 1px 0 #fff,inset 0 0 0 1px rgba(11,18,32,.12),0 8px 24px rgba(11,18,32,.12)}
& .key.on{background:rgba(255,176,87,.92)!important;color:var(--onacc)}
"""),

 dict(n=6, slug="rangefinder", name="Rangefinder",
  line="Leatherette, chrome and a brass dial.",
  idea="A love letter to the mid-century rangefinder without copying any one camera. The body is black leatherette, the controls are chrome top-plate dials with engraved numbers, and brass marks what is set. The shutter speed turns on a drum you see edge-on. It is warm, tactile and slow in the best way.",
  mode="dark",
  dark=dict(bg="#141210", surf="#201D1A", surf2="#2E2A26", fg="#EFE9DF", mut="#ABA294", line="#4A443C", acc="#C9A35B", onacc="#1A1207", acct="#D9B66E", clip="#FF6B5A"),
  light=dict(bg="#DCDAD5", surf="#EEEDE9", surf2="#C9C6BF", fg="#1B1915", mut="#4E4A42", line="#A8A49B", acc="#7A5A1E", onacc="#FFFFFF", acct="#6E5019", clip="#B3261E"),
  fd='"Gill Sans","Gill Sans MT",sans-serif', fb='"Avenir Next",-apple-system,sans-serif', fm='Menlo,ui-monospace,monospace',
  type="Gill Sans caps for engraved dial numbers and titles, Avenir Next for sentences, Menlo for exact readings.",
  r=12, bw=1, gw=1.6, cap="round", dial="drum", knurl=True, shutter="chrome", keys="round", slider="ruler", swatch="circle", stock="box", wheel="ring", gallery="list", groups="caps",
  feel=["Dial: a chrome drum seen edge-on; numbers roll over the top. Each stop is a deep, oily detent, slower than the other directions.",
        "Shutter: a threaded chrome button with the magnified centre in its face. Half-press locks with a soft bump, full press is a cloth-shutter thunk.",
        "Keys: small chrome coins; the set one shows a brass ring.",
        "Sliders: engraved scales under a brass index.",
        "Leatherette texture is drawn only on empty body areas, never under text."],
  extra="""
& .scr{background-image:radial-gradient(rgba(255,255,255,.05) 1px,transparent 1.4px);background-size:5px 5px}
& .key{background:linear-gradient(180deg,#3c3833,#24211d)!important;box-shadow:inset 0 1px 0 rgba(255,255,255,.18)}
.light & .key{background:linear-gradient(180deg,#f6f5f2,#cfccc5)!important}
& .key.on{box-shadow:inset 0 1px 0 rgba(255,255,255,.18),0 0 0 2px var(--acct)}
& .key.on b{color:var(--acct)}
& .ttl{font-family:var(--fd);letter-spacing:.06em;text-transform:uppercase;font-weight:400}
"""),

 dict(n=7, slug="folio", name="Folio",
  line="An editorial magazine for your own photographs.",
  idea="Latitude as a photography quarterly. Didot headlines, serif text, hairline rules and generous margins; every roll is laid out like a spread and every frame has a caption. The camera itself stays calm and typographic, with an oxblood accent like a printed rule. It makes ordinary photos feel published.",
  mode="light",
  dark=dict(bg="#161412", surf="#201D1A", surf2="#2C2824", fg="#F1EADF", mut="#ADA394", line="#3B362F", acc="#C2414E", onacc="#FFFFFF", acct="#E27D86", clip="#FF6B5A"),
  light=dict(bg="#F4EFE6", surf="#FBF8F2", surf2="#E8E0D2", fg="#1C1915", mut="#5F574B", line="#CFC4B2", acc="#7A1E26", onacc="#FFFFFF", acct="#7A1E26", clip="#B3261E"),
  fd='Didot,"Bodoni 72","Bodoni MT",serif', fb='"Iowan Old Style","New York",Georgia,serif', fm='"Iowan Old Style",Georgia,serif',
  type="Didot for display and big readings, Iowan Old Style (New York in the app) for text, small caps for labels. Figures are old-style in text, lining in readings.",
  r=2, bw=1, gw=1.2, cap="round", dial="ruler", knurl=False, shutter="ring", keys="text", slider="track", swatch="square", stock="card", wheel="cross", gallery="spread", groups="serif",
  feel=["Dial: a long ruler with Didot numerals; the set value is printed large above, like a headline. Gentle, paper-soft ticks.",
        "Shutter: a hairline ring around the magnified centre; press fills it oxblood, like ink.",
        "Keys: words in small caps with an oxblood rule under the one in use.",
        "Sliders: hairline tracks; the value is set in Didot at the right.",
        "Page turns, not sheets: screens slide sideways like a magazine, and Reduce Motion makes them cross-fade."],
  extra="""
& .ttl{font-family:var(--fd);font-weight:400;letter-spacing:-.01em}
& .lab{font-variant:small-caps;text-transform:lowercase;letter-spacing:.06em}
& .grp .g{font-style:italic}
"""),

 dict(n=8, slug="carton", name="Carton",
  line="Film-box colour blocks; every family has a colour.",
  idea="Inspired by the bold packaging of film cartons, with no real brand borrowed. Each film family owns a colour: negative yellow, cinema red, slide blue, black-and-white in black and white, instant teal. The UI is graphic and loud, with condensed capitals, so you always know which film you are on at a glance. It is the most playful direction and the easiest to market.",
  mode="dark",
  dark=dict(bg="#101010", surf="#1B1B1B", surf2="#2A2A2A", fg="#FFFFFF", mut="#B5B5B5", line="#383838", acc="#FFC400", onacc="#121212", acct="#FFC400", clip="#FF5A4E"),
  light=dict(bg="#FBF6EC", surf="#FFFFFF", surf2="#EFE6D4", fg="#121212", mut="#575046", line="#E0D6C2", acc="#FFC400", onacc="#121212", acct="#7A5A00", clip="#C62A1F", outline=True),
  fd='Futura,"Futura PT","Trebuchet MS",sans-serif', fb='"Avenir Next",-apple-system,sans-serif', fm='Menlo,ui-monospace,monospace',
  type="Futura Condensed Extra Bold caps for titles and film names, Avenir Next for text, Menlo for readings.",
  r=10, bw=2, gw=2.2, cap="round", dial="drum", knurl=False, shutter="disc", keys="box", slider="bar", swatch="square", stock="box", wheel="pad", gallery="grid", groups="chips",
  feel=["Dial: a drum of colour blocks; each stop is a printed tile that rolls under a yellow index. Chunky ticks.",
        "Shutter: a yellow disc with the magnified centre inset; press squashes it 6% with a spring.",
        "Keys: rounded tiles; the lit one fills with the current family colour.",
        "Sliders: bold bars; the fill is the family colour, the value in condensed caps.",
        "Film change: the whole status strip repaints to the new family colour in 200 ms."],
  extra="""
& .ttl{font-family:var(--fd);font-weight:800;font-stretch:condensed;text-transform:uppercase;letter-spacing:-.01em}
& .band{display:block;height:10px;background:linear-gradient(90deg,#FFC400 0 25%,#E8432D 25% 50%,#2F6BFF 50% 75%,#19B5A5 75%)}
"""),

 dict(n=9, slug="scope", name="Scope",
  line="A test instrument: waveforms, grids, exact numbers.",
  idea="For the photographer who wants data. The camera reads like an oscilloscope: graticule grid, phosphor-green traces, every value exact and monospaced, and the histogram is a live waveform. Dark mode is a scope screen; light mode is engineering paper. It is honest about what the sensor can do, which is the spec's whole point.",
  mode="dark",
  dark=dict(bg="#050807", surf="#0B120F", surf2="#13201B", fg="#CFF5DF", mut="#7FB79A", line="#1E3A2E", acc="#3DFF9A", onacc="#00140A", acct="#3DFF9A", clip="#FF5577"),
  light=dict(bg="#EEF3EE", surf="#FFFFFF", surf2="#DDE7DF", fg="#0B1A12", mut="#3F5A4B", line="#BFD1C4", acc="#0A7A45", onacc="#FFFFFF", acct="#0A6E3E", clip="#C8102E"),
  fd='"SF Mono",ui-monospace,Menlo,monospace', fb='"SF Mono",ui-monospace,Menlo,monospace', fm='"SF Mono",ui-monospace,Menlo,monospace',
  type="SF Mono for everything, in three weights. Labels in brackets, values padded to fixed width so nothing jumps.",
  r=4, bw=1, gw=1.4, cap="square", dial="ruler", knurl=False, shutter="ring", keys="tab", slider="ruler", swatch="square", stock="square", wheel="cross", gallery="list", groups="tabs",
  feel=["Dial: a graticule with fine and major divisions; the trace moves, the index never does. Very light ticks, fast flick allowed.",
        "Shutter: a ring with a crosshair over the magnified centre. Press shows a 1-frame capture marker on the waveform.",
        "Keys: bracketed labels [ISO 200]; the lit one inverts to a green block.",
        "Sliders: rulers with the exact value padded to five characters.",
        "Readouts never animate their digits; they replace instantly so the number is always true."],
  extra="""
& .scr{background-image:linear-gradient(var(--line) 1px,transparent 1px),linear-gradient(90deg,var(--line) 1px,transparent 1px);background-size:39px 39px;background-position:-1px -1px}
& .key b::before{content:"["}
& .key b::after{content:"]"}
& .ttl{font-weight:600;letter-spacing:-.02em}
"""),

 dict(n=10, slug="pebble", name="Pebble",
  line="Soft-touch, rounded and friendly.",
  idea="A camera for people who find pro cameras cold. Warm stone greys, big soft radii, rounded type and one coral accent. Controls look like smooth pebbles you can press; outlines are always present so the softness never costs contrast. It keeps every pro control but asks nothing of you until you want it.",
  mode="light",
  dark=dict(bg="#1E1B19", surf="#2A2623", surf2="#36312D", fg="#F3EDE7", mut="#B3A99F", line="#504840", acc="#FF8A72", onacc="#2B1009", acct="#FF9C87", clip="#FF6B6B"),
  light=dict(bg="#EDE8E3", surf="#F7F4F0", surf2="#E0D9D2", fg="#2B2622", mut="#6B625A", line="#C9BFB4", acc="#E8664F", onacc="#2B1009", acct="#B23E28", clip="#B3261E", outline=True),
  fd='ui-rounded,"SF Pro Rounded",-apple-system,sans-serif', fb='ui-rounded,"SF Pro Rounded",-apple-system,sans-serif', fm='ui-rounded,"SF Pro Rounded",ui-monospace,sans-serif',
  type="SF Pro Rounded everywhere, with tabular figures for readings. Larger default sizes (17/20) and no all-caps.",
  r=24, bw=1, gw=2, cap="round", dial="arc", knurl=False, shutter="disc", keys="round", slider="track", swatch="circle", stock="canister", wheel="ring", gallery="grid", groups="chips",
  feel=["Dial: a soft arc with dots instead of ticks; a gentle bump each third stop and a rubbery end stop.",
        "Shutter: a coral pebble with the magnified centre; it squashes under the finger and springs back.",
        "Keys: round pebbles with a 1 pt outline; the lit one fills coral.",
        "Sliders: thick rounded tracks with a 28 pt knob.",
        "Springs are bouncier than other directions (damping 0.7); Reduce Motion makes every change a plain fade."],
  extra="""
& .key,& .btn,& .sw,& .stk,& .row{box-shadow:0 2px 0 rgba(0,0,0,.06),0 6px 14px rgba(0,0,0,.08);border:1px solid var(--line)}
& .lab{text-transform:none;letter-spacing:0;font-weight:600}
& .ttl{font-weight:700}
"""),
]
