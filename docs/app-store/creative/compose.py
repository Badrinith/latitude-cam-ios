import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
D='/private/tmp/claude-501/s/634330531195/scratchpad/duo/'
R='/Users/badrinathgovindan/latitude-cam-ios/.claude/worktrees/jovial-ritchie-232c2e/docs/app-store/'
OUT='/private/tmp/claude-501/s/634330531195/scratchpad/art/'
AMBER=(255,176,87); WHITE=(245,242,236); GREY=(170,165,158)
def font(size, w='Bold', mono=False):
    f=ImageFont.truetype('/System/Library/Fonts/'+('SFNSMono.ttf' if mono else 'SFNS.ttf'), size)
    try: f.set_variation_by_name(w)
    except Exception: pass
    return f
def device(img, h, radius, bezel):
    s=img.resize((round(img.width*h/img.height), h), Image.LANCZOS)
    W,H=s.width+2*bezel, s.height+2*bezel
    out=Image.new('RGBA',(W,H),(0,0,0,0)); d=ImageDraw.Draw(out)
    d.rounded_rectangle((0,0,W-1,H-1), radius+bezel, fill=(12,12,14,255), outline=(70,70,76,255), width=max(2,bezel//6))
    m=Image.new('L',s.size,0); ImageDraw.Draw(m).rounded_rectangle((0,0,s.width-1,s.height-1), radius, fill=255)
    out.paste(s,(bezel,bezel),m); return out
def shadow(canvas, im, xy, blur):
    sh=Image.new('RGBA',canvas.size,(0,0,0,0))
    a=im.split()[3].point(lambda v: v*0.75)
    sh.paste((0,0,0,255),(xy[0],xy[1]+blur//2),a)
    canvas.alpha_composite(sh.filter(ImageFilter.GaussianBlur(blur))); canvas.alpha_composite(im,xy)
def centered(d, y, text, f, fill, W, track=0):
    if track:
        widths=[d.textlength(c,font=f) for c in text]; tw=sum(widths)+track*(len(text)-1); x=(W-tw)/2
        for c,w in zip(text,widths): d.text((x,y),c,font=f,fill=fill); x+=w+track
    else:
        tw=d.textlength(text,font=f); d.text(((W-tw)/2,y),text,font=f,fill=fill)
def make(W,H,name,top_frac,dev_frac):
    bg=Image.open(D+'open-harbour.png').convert('RGB')
    scale=max(W/bg.width,H/bg.height); bg=bg.resize((round(bg.width*scale)+2,round(bg.height*scale)+2))
    bg=bg.crop((0,0,W,H)).filter(ImageFilter.GaussianBlur(W//60))
    c=Image.blend(bg, Image.new('RGB',(W,H),(14,12,11)), 0.78).convert('RGBA')
    d=ImageDraw.Draw(c); u=H/1646
    eyebrow=font(round(54*u),'Semibold',mono=True); title=font(round(150*u),'Bold'); sub=font(round(58*u),'Regular')
    y=round(H*top_frac)
    centered(d,y,'MADE FOR IPHONE DUO',eyebrow,AMBER,W,track=round(10*u))
    t='Film-Prograph'; tw=d.textlength(t,font=title); x=(W-tw)/2; ty=y+round(90*u)
    for part,col in (('Film',WHITE),('-',AMBER),('Prograph',WHITE)):
        d.text((x,ty),part,font=title,fill=col); x+=d.textlength(part,font=title)
    centered(d,ty+round(190*u),'Open it wide: 21 film looks, live in the viewfinder.',sub,GREY,W)
    dh=round(H*dev_frac); duo=device(Image.open(D+'open-harbour.png').convert('RGB'), dh, round(dh*0.035), round(dh*0.02))
    ph=round(dh*1.02); phone=device(Image.open(R+'screenshots/03-viewfinder-lake-glacier100.png').convert('RGB'), ph, round(ph*0.085), round(ph*0.015))
    dx=(W-duo.width)//2 - round(phone.width*0.25); dy=H-duo.height-round(H*0.06)
    shadow(c,duo,(dx,dy),round(40*u))
    shadow(c,phone,(dx+duo.width-round(phone.width*0.45), H-phone.height-round(H*0.04)),round(40*u))
    c.convert('RGB').save(OUT+name); print(name, c.size)
make(3840,1646,'header-3840x1646.png',0.06,0.52)
make(3840,2560,'search-3840x2560.png',0.07,0.60)
