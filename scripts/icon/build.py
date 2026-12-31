# The approved picture (art.png) -> layered AppIcon.icon: ground, soft shadow, the two glasses.
# On the light ground the layers add up to the same picture; dark, clear and tinted come free.
import json,os,shutil,subprocess
import numpy as np
from PIL import Image,ImageDraw,ImageFilter
IT="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
os.chdir(os.path.dirname(os.path.abspath(__file__)))   # run: /usr/bin/python3 scripts/icon/build.py
OUT='../../design/icon-v2/chosen'; os.makedirs(OUT,exist_ok=True)
BG=242; SCALE=1.10; CENTER=(512,548)
im=Image.open("art.png").convert("RGB"); a=np.asarray(im).astype(float); H,W=a.shape[:2]
off=np.abs(a-241).max(2)>7; lum=a.mean(2)
def edge(y,left): i=np.where(off[y])[0]; return i[0] if left else i[-1]+1
def bottom(x): c=lum[720:850,x]; return 720+int((c[4:]-c[:-4]).argmin())+2.5
def top(x,y0=250): return y0+int(np.where(off[y0:700,x])[0][0])
def hull(p):
    p=sorted(set((float(x),float(y)) for x,y in p)); cr=lambda o,a,b:(a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0])
    def half(q):
        h=[]
        for t in q:
            while len(h)>1 and cr(h[-2],h[-1],t)<=0: h.pop()
            h.append(t)
        return h[:-1]
    return half(p)+half(p[::-1])
def side(y0,left,end):                                    # straight glass wall: fit it, then run it down past the shadow
    ys=np.arange(360,690,3); xs=np.array([edge(y,left) for y in ys]); f=np.polyfit(ys,xs,1); r=np.abs(xs-np.polyval(f,ys))<2; f=np.polyfit(ys[r],xs[r],1)
    return [(edge(y,left),y) for y in range(y0,360,4)]+[(np.polyval(f,y),y) for y in (360,end)]
# rounded bottom corners, measured where the shadow starts
BL=[(207.5,735),(210,743),(213.5,750),(220.5,757),(234,764)]; FR=[(816,764),(814,776),(811.5,784),(809,790),(806,796),(800.5,804),(789.5,812)]
FL=[(476.5,764),(478.5,780),(480,788),(483,796),(489,804),(499,812),(519,820)]
back=side(268,True,720)+BL+[(x,top(x)) for x in range(170,361,6)]+[(x,bottom(x)) for x in range(222,362,6)]
back+=[(722.5-x,y) for x,y in back]                       # its right side is hidden: mirror it
right=side(306,False,750)+FR+[(x,top(x)) for x in range(648,866,6)]+[(x,bottom(x)) for x in range(648,806,6)]
front=right+[(1296-x,y) for x,y in right if y<700]+FL+[(x,bottom(x)) for x in range(520,648,6)]
K=4; m=Image.new("L",(W*K,H*K)); d=ImageDraw.Draw(m)
for g in (back,front): d.polygon([(x*K,y*K) for x,y in hull(g)],fill=255)
m=m.resize((W,H),Image.LANCZOS).filter(ImageFilter.GaussianBlur(.6)); M=np.asarray(m)/255.
M=np.clip((M-.35)/.65,0,1)                                # pull in half a pixel, so no pale fringe on dark
glasses=np.dstack([a,M*255])
sh=np.clip(1-lum/BG,0,1); sh[sh<.012]=0
out=(np.asarray(m)<2).astype(float); k=np.exp(-np.arange(-12,13)**2/8.); k/=k.sum()
B=lambda v:np.apply_along_axis(np.convolve,0,np.apply_along_axis(np.convolve,1,v,k,"same"),k,"same")
fill=B(sh*out)/np.maximum(B(out),1e-3); sh=np.where(out>0,sh,fill)
shadow=np.dstack([np.zeros((H,W,3)),sh*255])
P="../../Resources/AppIcon.icon"; os.makedirs(P+"/Assets",exist_ok=True); w=1024/SCALE
for n,v in (("shadow",shadow),("glasses",glasses)):
    Image.fromarray(np.clip(v,0,255).round().astype("uint8"),"RGBA").transform((1024,1024),Image.EXTENT,(CENTER[0]-w/2,CENTER[1]-w/2,CENTER[0]+w/2,CENTER[1]+w/2),Image.BICUBIC).save(f"{P}/Assets/{n}.png")
rgb=lambda h:"srgb:"+",".join(f"{int(h[i:i+2],16)/255:.5f}" for i in (1,3,5))+",1.00000"
O={"start":{"x":.5,"y":0},"stop":{"x":.5,"y":1}}
g=lambda n:{"layers":[{"image-name":n+".png","name":n,"glass":False}],"shadow":{"kind":"neutral","opacity":0},"specular":False,"translucency":{"enabled":False,"value":.5}}
json.dump({"fill-specializations":[{"value":{"solid":rgb("#F2F2F2")}},{"appearance":"dark","value":{"linear-gradient":[rgb("#343437"),rgb("#1B1B1D")],"orientation":O}}],
 "groups":[g("glasses"),g("shadow")],"supported-platforms":{"squares":["macOS"]}},open(P+"/icon.json","w"),indent=1)
for r in ("Default","Dark","ClearLight","TintedDark"):
    q=subprocess.run([IT,P,"--export-image","--output-file",f"{OUT}/{r}.png","--platform","macOS","--rendition",r,"--width","1024","--height","1024","--scale","1"],capture_output=True,text=True); print(r,q.returncode,q.stderr[-200:])
s=Image.new("RGB",(1760,1320),"#8E98A5")
for i,r in enumerate(("Default","Dark","ClearLight","TintedDark")):
    p=Image.open(f"{OUT}/{r}.png").convert("RGBA"); x=(i%2)*880; y=(i//2)*660
    q=p.resize((600,600),Image.LANCZOS); s.paste(q,(x+20,y+30),q); yy=y+30
    for z in (128,64,32,16): q=p.resize((z,z),Image.LANCZOS); s.paste(q,(x+660,yy),q); yy+=z+30
s.save(OUT+"/sheet.png")
shutil.copy(OUT+"/Default.png","../../Resources/AppIcon.png")
