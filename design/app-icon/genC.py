# Concept C with the Film-Prograph wordmark: step wedge + meter index + latitude bracket, name underneath.
import sys
def svg(bg0, bg1, steps, accent, ink):
    bars = "".join(f'<rect x="{172+i*98}" y="330" width="90" height="240" rx="10" fill="{c}"/>' for i, c in enumerate(steps))
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{bg0}"/><stop offset="1" stop-color="{bg1}"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#bg)"/>{bars}
<polygon points="512,302 484,254 540,254" fill="{accent}"/>
<path d="M270 612 V632 H754 V612" fill="none" stroke="{accent}" stroke-width="14" stroke-linecap="round" stroke-linejoin="round"/>
<text x="512" y="790" text-anchor="middle" font-family="SF Pro Display, -apple-system, Helvetica Neue, sans-serif" font-weight="600" font-size="74" letter-spacing="8" fill="{ink}">FILM<tspan fill="{accent}">-</tspan>PROGRAPH</text>
</svg>'''
amber = ["#151922","#3A2A1C","#7A4E22","#C47A2E","#FFB057","#FFD29A","#FFF1DC"]
grey  = ["#1A1A1A","#333333","#555555","#7A7A7A","#A8A8A8","#D2D2D2","#FFFFFF"]
open("C-light.svg","w").write(svg("#22304F","#06080D", amber, "#FFB057", "#F3E6D3"))
open("C-dark.svg","w").write(svg("#16181D","#000000", amber, "#FFB057", "#F3E6D3"))
open("C-tinted.svg","w").write(svg("#161616","#000000", grey, "#FFFFFF", "#E6E6E6"))
