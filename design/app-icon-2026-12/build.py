# Writes the Barrel icon into the app: light, dark and tinted, every size, and the launch icon. Run here: python3 build.py
# The barrel is a real solid, ray-marched: steps between the rings, cut grooves, soft shadow, occlusion and studio reflections.
import io, pathlib, re
from PIL import Image, ImageDraw
from playwright.sync_api import sync_playwright
FRAG = r'''#version 300 es
precision highp float; out vec4 o; uniform vec2 res; uniform int mode; uniform float small; uniform vec2 off;
const float PI=3.14159265;
// each ring: bottom, top, radius. 0 black grip, 1 metal scale, 2 black grip, 3 metal foot
float rbox(vec2 p, vec2 b, float r){ vec2 q=abs(p)-b+r; return length(max(q,0.))+min(max(q.x,q.y),0.)-r; }
vec2 mapd(vec3 p){
  float r=length(p.xz), a=atan(p.x,p.z);
  float d=1e9, id=0.;
  float n1=small>.5?22.:40., n2=small>.5?20.:36.;
  float g, top=rbox(vec2(r,p.y-.98),vec2(1.10,.42),.045);
  float s1=2.*PI/n1, a1=mod(a+s1*.5,s1)-s1*.5; float gx=a1*r;
  g=rbox(vec2(gx,p.y-.98),vec2(s1*.27,.33),.03); top=max(top,-max(g,1.10-.075-r));
  d=top; id=0.;
  float mid=rbox(vec2(r,p.y-.10),vec2(1.0,.50),.02);
  if(mid<d){d=mid;id=1.;}
  float low=rbox(vec2(r,p.y+.80),vec2(1.12,.42),.05);
  float s2=2.*PI/n2, a2=mod(a+s2*.5,s2)-s2*.5; gx=a2*r;
  g=rbox(vec2(gx,p.y+.80),vec2(s2*.27,.32),.03); low=max(low,-max(g,1.12-.085-r));
  if(low<d){d=low;id=2.;}
  float foot=rbox(vec2(r,p.y+1.72),vec2(1.02,.52),.02);
  if(foot<d){d=foot;id=3.;}
  // the amber index, a raised bar let into the scale ring
  float ib=max(abs(a*r)-(small>.5?.075:.048), abs(p.y-.10)-.46); ib=max(ib,abs(r-1.0)-.022); ib-=.008;
  if(ib<d){d=ib;id=4.;}
  return vec2(d*.8,id);
}
vec3 nrm(vec3 p){ vec2 e=vec2(.0007,0.); return normalize(vec3(mapd(p+e.xyy).x-mapd(p-e.xyy).x,mapd(p+e.yxy).x-mapd(p-e.yxy).x,mapd(p+e.yyx).x-mapd(p-e.yyx).x)); }
vec3 env(vec3 d){   // a studio: a tall soft box left of the camera, a rim strip right, a pale ceiling, a dark floor
  float az=atan(d.x,d.z), el=d.y;
  float key=smoothstep(.62,.12,abs(az+.60))*smoothstep(-.75,-.2,el);
  float rim=smoothstep(.34,.04,abs(az-1.22))*smoothstep(-.8,-.3,el);
  float ceil_=smoothstep(.25,.95,el);
  return vec3(.035,.037,.042)+vec3(1.,.985,.96)*key*1.5+vec3(.80,.90,1.)*rim*1.1+vec3(.9,.95,1.)*ceil_*.9+vec3(.10)*smoothstep(-.4,.5,el);
}
float shadow(vec3 p, vec3 l){ float t=.02,s=1.; for(int i=0;i<48;i++){ float h=mapd(p+l*t).x; s=min(s,9.*h/t); t+=clamp(h,.012,.1); if(s<.005||t>2.5)break; } return clamp(s,0.,1.); }
float ao(vec3 p, vec3 n){ float o=0.,k=1.; for(int i=1;i<6;i++){ float h=.035*float(i); o+=k*(h-mapd(p+n*h).x/.8); k*=.72; } return clamp(1.-3.2*o,0.,1.); }
float raw=0.;
vec3 shade(vec3 ro, vec3 rd){
  float t=2.; vec2 h; for(int i=0;i<220;i++){ h=mapd(ro+rd*t); if(h.x<.0004)break; t+=h.x; if(t>12.)return vec3(0.); }
  vec3 p=ro+rd*t, n=nrm(p), l=normalize(vec3(-.55,.85,.75)), rf=reflect(rd,n);
  float a=atan(p.x,p.z), sh=shadow(p+n*.004,l), oc=ao(p,n), nl=max(dot(n,l),0.), fr=pow(1.-max(dot(n,-rd),0.),5.);
  vec3 spec=env(rf), c;
  if(h.y==1.||h.y==3.){           // turned metal: reflections drawn out sideways by the lathe marks
    vec3 s=vec3(0.); for(int i=-3;i<4;i++){ s+=env(normalize(rf+vec3(0.,float(i)*.10,0.))); } s/=7.;
    vec3 tint=mode==0?vec3(.93,.935,.94):mode==1?vec3(.23,.235,.25):vec3(.22);
    c=tint*(s*.78+.36*nl*sh+.13)*(.45+.55*sh);
    c*=1.+.010*sin(p.y*420.);
    if(h.y==1.){                  // the engraved scale
      float n=small>.5?20.:36., st=2.*PI/n, k=floor(a/st+.5), da=abs(a-k*st)*length(p.xz);
      float big=mod(abs(k),4.)<.5?1.:0., w=small>.5?.026:.0145+.004*big, top=-.34+(big>.5?.40:.22);
      float aa=.004, m=smoothstep(w+aa,w-aa,da)*smoothstep(-.345,-.335,p.y)*smoothstep(top+aa,top-aa,p.y);
      if(abs(k)<.5)m=0.;
      vec3 ink=mode==0?vec3(.035,.036,.04):vec3(.86);
      c=mix(c,ink*(mode==0?1.:.55+.45*sh),m);
    }
  } else if(h.y==4.){
    raw=1.; return (mode==2?vec3(1.):vec3(1.,.69,.34))*(.80+.24*nl*sh)*mix(.7,1.,oc);   // the app's own amber, kept out of the tone curve
  } else {                        // black anodised, a satin sheen
    vec3 s=vec3(0.); for(int i=-2;i<3;i++) s+=env(normalize(rf+vec3(float(i)*.09,float(i)*.07,0.))); s/=5.;
    float k=mode==0?1.:mode==1?.72:.8;
    c=k*(vec3(.030,.031,.034)*(.6+1.6*nl*sh)+s*(.085+.5*fr));
  }
  c*=mix(.18,1.,oc);
  if(mode!=2&&h.y!=4.){ float g=exp(-pow(abs(a)*5.5,2.))*smoothstep(.95,.2,abs(p.y-.1)); c+=vec3(1.,.42,.095)*g*.05*(h.y==1.?1.6:1.); }
  return c;
}
void main(){
  vec2 uv=((gl_FragCoord.xy+off)/res)*2.-1.;
  float tilt=.33; vec3 at=vec3(0.,.045,0.), f=normalize(vec3(0.,-sin(tilt),-cos(tilt)));
  vec3 ro=at-f*5.2, r=vec3(1.,0.,0.), u=cross(r,f);
  vec3 rd=normalize(f*3.55+uv.x*r*.70+uv.y*u*.70);
  vec3 s0=shade(ro,rd), c=s0*1.12; c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
  o=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.); if(raw>.5)o=vec4(clamp(s0,0.,1.),1.);
}'''
HTML = '''<body style="margin:0;background:#000"><canvas id=c width=1024 height=1024></canvas><script>
const F=%s;const g=c.getContext('webgl2',{preserveDrawingBuffer:true});
const s=(t,x)=>{const h=g.createShader(t);g.shaderSource(h,x);g.compileShader(h);if(!g.getShaderParameter(h,g.COMPILE_STATUS))document.title=g.getShaderInfoLog(h);return h};
const p=g.createProgram();g.attachShader(p,s(g.VERTEX_SHADER,`#version 300 es
void main(){vec2 v=vec2(gl_VertexID%%2*4-1,gl_VertexID/2*4-1);gl_Position=vec4(v,0,1);}`));g.attachShader(p,s(g.FRAGMENT_SHADER,F));g.linkProgram(p);g.useProgram(p);
g.uniform2f(g.getUniformLocation(p,'res'),1024,1024);
window.draw=(m,k)=>{const acc=new Float32Array(1024*1024*4),b=new Uint8Array(acc.length),N=4;g.uniform1i(g.getUniformLocation(p,'mode'),m);g.uniform1f(g.getUniformLocation(p,'small'),k);
for(let i=0;i<N;i++)for(let j=0;j<N;j++){g.uniform2f(g.getUniformLocation(p,'off'),(i+.5)/N-.5,(j+.5)/N-.5);g.drawArrays(g.TRIANGLES,0,3);g.readPixels(0,0,1024,1024,g.RGBA,g.UNSIGNED_BYTE,b);for(let q=0;q<b.length;q++)acc[q]+=b[q];}
const d=document.createElement('canvas');d.width=d.height=1024;const x=d.getContext('2d'),im=x.createImageData(1024,1024);
for(let y=0;y<1024;y++)for(let q=0;q<4096;q++)im.data[y*4096+q]=acc[(1023-y)*4096+q]/(N*N);x.putImageData(im,0,0);return d.toDataURL('image/png')}
</script>'''
def pictures():
    import base64, json
    with sync_playwright() as p:
        g = p.chromium.launch(channel='chrome').new_page(viewport={'width': 1024, 'height': 1024}); out = {}
        g.set_content(HTML % json.dumps(FRAG))
        if g.title(): raise SystemExit(g.title())
        for i, mode in enumerate(('light', 'dark', 'tinted')):
            for small in (False, True):
                u = g.evaluate(f'draw({i},{int(small)})')
                im = Image.open(io.BytesIO(base64.b64decode(u.split(',')[1]))).convert('RGB')
                out[mode, small] = im.convert('L').convert('RGB') if mode == 'tinted' else im
    return out
OUT = pathlib.Path('../../Latitude2/App/Assets.xcassets')
pics = pictures()
for f in (OUT / 'AppIcon.appiconset').glob('*.png'):
    mode = 'dark' if 'Dark' in f.name else 'tinted' if 'Tinted' in f.name else 'light'
    m = re.search(r'(\d+)pt@(\d)x', f.name); px = int(m[1]) * int(m[2]) if m else 1024
    pics[mode, px < 90].resize((px, px), Image.LANCZOS).save(f)     # fewer, wider ribs where pixels are few
pics['light', False].resize((312, 312), Image.LANCZOS).save(OUT / 'LaunchIcon.imageset/LaunchIcon.png')
mask = Image.new('L', (1024, 1024), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), 230, fill=255)
sheet = Image.new('RGB', (1260, 560), '#9aa0a5')
for i, mode in enumerate(('light', 'dark', 'tinted')):
    for px, x, y, small in ((380, 20, 20, False), (120, 20, 420, False), (87, 170, 436, True), (60, 290, 450, True)):
        sheet.paste(pics[mode, small].resize((px, px), Image.LANCZOS), (i * 420 + x, y), mask.resize((px, px), Image.LANCZOS))
sheet.save('final.png')
