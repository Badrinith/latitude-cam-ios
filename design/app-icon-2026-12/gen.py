import math
from playwright.sync_api import sync_playwright
from PIL import Image, ImageDraw
A='#FFB057'
def rot(cx,cy,items): return ''.join(items)
def ticks(cx,cy,r0,r1,n,w,col,a0=0,a1=360,op=1):
    s=''
    for i in range(n):
        a=math.radians(a0+(a1-a0)*i/n-90);s+=f'<line x1="{cx+r0*math.cos(a):.1f}" y1="{cy+r0*math.sin(a):.1f}" x2="{cx+r1*math.cos(a):.1f}" y2="{cy+r1*math.sin(a):.1f}" stroke="{col}" stroke-width="{w}" opacity="{op}"/>'
    return s
def disc(r,css,cx=512,cy=512): return f'<div style="position:absolute;left:{cx-r}px;top:{cy-r}px;width:{2*r}px;height:{2*r}px;border-radius:50%;{css}"></div>'
svg=lambda b:f'<svg style="position:absolute;inset:0" width=1024 height=1024 viewBox="0 0 1024 1024">{b}</svg>'
METAL='background:conic-gradient(from 20deg,#f7f7f5,#8d9094 40deg,#e9e9e7 80deg,#6d7074 130deg,#dcdcda 180deg,#85888c 225deg,#fafaf8 270deg,#777a7e 320deg,#f7f7f5)'
BLACK='background:conic-gradient(from 20deg,#4a4c50,#131416 40deg,#3c3e42 85deg,#0c0d0e 135deg,#33353a 185deg,#101113 230deg,#4c4f54 270deg,#141517 325deg,#4a4c50)'
def glass(r,cx=512,cy=512):
    return disc(r,'background:radial-gradient(circle at 50% 50%,#050507 0 24%,#160d08 38%,#4a240c 58%,#a9581c 80%,#2a1408 97%);box-shadow:inset 0 0 0 6px #000,inset 0 18px 50px #000c',cx,cy)+svg(f'<defs><radialGradient id=g1 cx=.5 cy=.5 r=.5><stop offset=0 stop-color="#fff" stop-opacity=.95 /><stop offset=.6 stop-color="#ffd9a8" stop-opacity=.5 /><stop offset=1 stop-color="#ffb057" stop-opacity=0 /></radialGradient></defs><ellipse cx={cx-r*.36} cy={cy-r*.42} rx={r*.3} ry={r*.19} fill="url(#g1)" transform="rotate(-42 {cx-r*.36} {cy-r*.42})"/><circle cx={cx+r*.34} cy={cy+r*.4} r={r*.075} fill="#ffcf94" opacity=.6 />')
# a barrel side view: horizontal ring bands
def band(y,h,kind,n=0,sh=0):
    base={'metal':'linear-gradient(90deg,#3a3c3f 0,#8d9094 14%,#f4f4f2 40%,#fff 50%,#e4e4e2 62%,#85888c 86%,#2c2e30 100%)','black':'linear-gradient(90deg,#050506 0,#1b1c1f 16%,#4a4c51 42%,#5a5d62 50%,#3c3e42 62%,#17181a 86%,#030304 100%)'}[kind]
    s=f'<div style="position:absolute;left:0;top:{y}px;width:1024px;height:{h}px;background:{base};box-shadow:inset 0 5px 0 #ffffff55,inset 0 -8px 12px #0008"></div>'
    if n:
        g=''
        for i in range(-n,n+1):
            t=i/n*math.pi/2;x=512+560*math.sin(t);w=30*math.cos(t)+2
            g+=f'<rect x="{x-w/2:.1f}" y="{y+16}" width="{w:.1f}" height="{h-32}" rx="{min(8,w/3):.1f}" fill="#000" opacity=".62"/><rect x="{x-w/2:.1f}" y="{y+h-20}" width="{w:.1f}" height="4" fill="#fff" opacity=".25"/>'
        s+=svg(g)
    return s
def scale(y,h,n,col,big=5):
    g=''
    for i in range(-n,n+1):
        t=i/n*math.pi/2;x=512+560*math.sin(t);c=math.cos(t);l=h*(1 if i%big==0 else .55)
        g+=f'<rect x="{x-7*c-1:.1f}" y="{y+h-l:.1f}" width="{14*c+2:.1f}" height="{l:.1f}" fill="{col}"/>'
    return svg(g)
ICON={}
ICON['1-barrel']=('Barrel',band(-10,250,'black',11)+band(240,330,'metal')+scale(400,150,12,'#1a1b1d',4)+band(570,300,'black',9)+band(870,170,'metal')+svg(f'<defs><filter id=f><feGaussianBlur stdDeviation=10 /></filter></defs><rect x=489 y=240 width=46 height=330 rx=6 fill="{A}" filter="url(#f)" opacity=.6 /><rect x=492 y=240 width=40 height=330 fill="{A}"/>'))
ICON['2-lens']=('Lens',f'<div style="position:absolute;inset:0;background:linear-gradient(#2a2c30,#060607)"></div>'+disc(440,METAL+';box-shadow:0 40px 70px #000c,inset 0 0 0 4px #fff6')+svg(ticks(512,512,398,440,72,13,'#000',op=.5))+disc(382,BLACK+';box-shadow:inset 0 0 0 3px #fff2,0 0 0 8px #0a0a0b')+svg(ticks(512,512,318,356,48,6,'#d9dadb',op=.8)+f'<path d="M476 122h72l-36 78z" fill="{A}"/>')+disc(286,METAL+';box-shadow:0 0 0 6px #000')+glass(258))
def seg(cx,cy,r0,r1,a0,a1,col):
    p=lambda r,a:(cx+r*math.cos(math.radians(a-90)),cy+r*math.sin(math.radians(a-90)))
    (x0,y0),(x1,y1),(x2,y2),(x3,y3)=p(r1,a0),p(r1,a1),p(r0,a1),p(r0,a0);L=int(a1-a0>180)
    return f'<path d="M{x0:.1f} {y0:.1f}A{r1} {r1} 0 {L} 1 {x1:.1f} {y1:.1f}L{x2:.1f} {y2:.1f}A{r0} {r0} 0 {L} 0 {x3:.1f} {y3:.1f}z" fill="{col}"/>'
W=['#1d140c','#3a2816','#6b431e','#a5662a','#e08f3c','#FFB057','#ffd39b','#fff0da']
ICON['3-latitude']=('Latitude ring','<div style="position:absolute;inset:0;background:radial-gradient(circle at 50% 38%,#26282c,#050506 78%)"></div>'+svg(''.join(seg(512,512,300,430,-140+i*35+1.6,-140+(i+1)*35-1.6,c) for i,c in enumerate(W)))+disc(268,METAL+';box-shadow:0 26px 50px #000b,inset 0 0 0 4px #fff7')+disc(228,'background:#060607;box-shadow:inset 0 6px 16px #000')+glass(214)+svg(f'<path d="M462 930h100l-50-88z" fill="#fff0da"/>'))
can=f'''<div style="position:absolute;inset:0;background:linear-gradient(#ffc27c,#e88a2c)"></div>'''
ICON['4-film-can']=('Loaded',can+'<div style="position:absolute;left:452px;top:112px;width:120px;height:110px;border-radius:14px;background:linear-gradient(90deg,#0c0d0e,#5b5e63 45%,#0a0a0b)"></div>'
 +''.join(f'<div style="position:absolute;left:{x}px;top:{y}px;width:{w}px;height:{h}px;border-radius:{r}px;background:{bg};box-shadow:{sh}"></div>' for x,y,w,h,r,bg,sh in [
 (242,214,540,86,24,'linear-gradient(90deg,#3a3c3f,#a5a8ab 16%,#fff 46%,#d6d6d4 62%,#6b6e72 90%,#2c2e30)','0 40px 60px #6b330066'),
 (262,296,500,486,0,'linear-gradient(90deg,#050506,#212326 18%,#55585d 47%,#33353a 64%,#101113 88%,#030304)','0 40px 70px #6b330088'),
 (242,778,540,96,24,'linear-gradient(90deg,#3a3c3f,#a5a8ab 16%,#fff 46%,#d6d6d4 62%,#6b6e72 90%,#2c2e30)','0 44px 60px #6b330077')])
 +svg(''.join(f'<rect x="{512+238*math.sin(i/9*1.5)-(20*math.cos(i/9*1.5)+2)/2:.1f}" y="620" width="{20*math.cos(i/9*1.5)+2:.1f}" height="130" rx="4" fill="#000" opacity=".7"/>' for i in range(-9,10))+''.join(f'<rect x="{512+250*math.sin(i/6*1.35)-6*math.cos(i/6*1.35):.1f}" y="{470 if i%3 else 420}" width="{12*math.cos(i/6*1.35):.1f}" height="{90 if i%3 else 140}" fill="#f2f2f0"/>' for i in range(-6,7) if i)+f'<rect x="498" y="340" width="28" height="220" fill="{A}"/>'))
ICON['5-one-ring']=('One ring','<div style="position:absolute;inset:0;background:#000"></div>'+disc(404,METAL+';box-shadow:inset 0 0 0 5px #fff8')+svg(ticks(512,512,356,404,60,16,'#000',op=.55))+disc(300,'background:#000;box-shadow:0 0 0 5px #0009')+disc(66,f'background:radial-gradient(circle at 38% 32%,#ffe0b8,{A} 45%,#d97d1f);box-shadow:0 0 90px 10px #ffb05766'))
with sync_playwright() as p:
    b=p.chromium.launch(channel='chrome');g=b.new_page(viewport={'width':1024,'height':1024})
    for k,(n,h) in ICON.items():
        g.set_content(f'<body style="margin:0;background:#000;overflow:hidden">{h}</body>');g.screenshot(path=k+'.png')
m=Image.new('L',(1024,1024),0);ImageDraw.Draw(m).rounded_rectangle((0,0,1023,1023),230,fill=255)
from PIL import ImageFont
F=lambda z:ImageFont.truetype('/System/Library/Fonts/Supplemental/DIN Alternate Bold.ttf',z)
o=Image.new('RGB',(1900,760),'#c4c8cb');d=ImageDraw.Draw(o)
for i,k in enumerate(ICON):
    im=Image.open(k+'.png').convert('RGB');x0=30+i*372
    d.rounded_rectangle((x0-5,560,x0+345,735),28,fill='#101114')
    for s,x,y in((340,0,100),(120,0,470-10),(60,150,490),(40,240,500),(120,20,588),(60,190,618)):
        if s==120 and y<500: continue
        o.paste(im.resize((s,s),Image.LANCZOS),(x0+x,y if y>=500 or s==340 else y),m.resize((s,s),Image.LANCZOS))
    d.text((x0+4,30),f'{i+1}  {ICON[k][0]}',font=F(40),fill='#121315')
o.save('app-icons.png')
