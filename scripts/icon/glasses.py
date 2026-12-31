# art.png (full) + empty.png (same picture, no coffee) -> Resources/Glasses: 41 levels for the panel.
# The coffee is what the full picture multiplies the empty one by. Only that moves: it follows the
# glass walls down, the crema keeps its thickness, the dark part gets shorter.
# Run scripts/icon/build.py first (it cuts the outline), then: /usr/bin/python3 scripts/icon/glasses.py
import os
import numpy as np
from PIL import Image,ImageFilter
os.chdir(os.path.dirname(os.path.abspath(__file__)))
A="../../Resources/AppIcon.icon/Assets/"; OUT=os.environ.get("OUT","../../Resources/Glasses"); os.makedirs(OUT,exist_ok=True)
SCALE=1.10; CENTER=(512,548); w=1024/SCALE; EXT=(CENTER[0]-w/2,CENTER[1]-w/2,CENTER[0]+w/2,CENTER[1]+w/2)   # same as build.py
CROP=(44,180,980,940); SIZE=(276*int(os.environ.get("TIMES",1)),224*int(os.environ.get("TIMES",1))); LAST=40
load=lambda f:np.asarray(Image.open(f).convert("RGB")).astype(float)
full,empty=load("art.png"),load("empty.png"); H,W=full.shape[:2]
R=np.clip(full/np.maximum(empty,1),0,1.25); Y,X=np.mgrid[0:H,0:W].astype(float)
# axis, half width at two heights, bottom of the crema, bottom of the coffee
FRONT=dict(cx=648.,wall=((330,233),(764,168)),crema=522.,end=750.); BACK=dict(cx=361.25,wall=((300,218),(735,154)),crema=478.,end=698.)
half=lambda g,y:np.interp(y,[-1e4,1e4],[g["wall"][0][1]+(v-g["wall"][0][0])*(g["wall"][1][1]-g["wall"][0][1])/(g["wall"][1][0]-g["wall"][0][0]) for v in (-1e4,1e4)])
inside=lambda g,pad=0:np.abs(X-g["cx"])<half(g,Y)+pad
front=inside(FRONT)&(Y>290)
soft=np.asarray(Image.fromarray((front*255).astype("uint8")).filter(ImageFilter.GaussianBlur(.8)))/255.
# behind the front glass the back one's coffee is hidden: its left side, mirrored
step=lambda v,lo,hi:(lambda t:t*t*(3-2*t))(np.clip((v-lo)/(hi-lo),0,1))
near=step(half(FRONT,Y)-np.abs(X-FRONT["cx"]),-85,-12)*(X>BACK["cx"]); mx=np.clip((2*BACK["cx"]-X).round().astype(int),0,W-1)
Rb=R*(1-near[...,None])+R[Y.astype(int),mx]*near[...,None]
def sample(v,x,y):
    x=np.clip(x,0,W-1.001); y=np.clip(y,0,H-1.001); i,j=y.astype(int),x.astype(int); a,b=(y-i)[...,None],(x-j)[...,None]
    return (v[i,j]*(1-b)+v[i,j+1]*b)*(1-a)+(v[i+1,j]*(1-b)+v[i+1,j+1]*b)*a
def coffee(v,g,level):
    d=(1-level)*(g["end"]-g["crema"]); s=g["crema"]+d; room=g["end"]-s
    y=np.where(Y<s,Y-d,np.where(Y<g["end"],g["crema"]+(Y-s)*(g["end"]-g["crema"])/max(room,1e-3),Y))
    x=g["cx"]+(X-g["cx"])*half(g,y)/half(g,Y)
    k=step(y,g["crema"]-160,g["crema"]-105)[...,None]     # the rim's reflection stays up and fades, only the coffee moves
    r=sample(v,x,y)*k+(1+(v-1)*step(level,.7,1))*(1-k)
    t=min(level/.12,1); return 1+(r-1)*t*t*(3-2*t)       # the last drop fades out
mask=np.asarray(Image.open(A+"glasses.png"))[...,3]
def make(n):
    l=n/LAST; f,b=coffee(R,FRONT,l),coffee(Rb,BACK,l); f[~front]=1
    rgb=np.clip(empty*(b*(1-soft[...,None])+coffee(R,FRONT,l)*soft[...,None]),0,255).round().astype("uint8")
    im=np.asarray(Image.fromarray(rgb).transform((1024,1024),Image.EXTENT,EXT,Image.BICUBIC))
    pre=np.dstack([im*(mask[...,None]/255.),mask]).round().astype("uint8")    # shrink premultiplied: no gray fringe
    q=np.asarray(Image.fromarray(pre).crop(CROP).resize(SIZE,Image.LANCZOS)).astype(float); a=q[...,3:]
    Image.fromarray(np.dstack([np.clip(q[...,:3]*255/np.maximum(a,1),0,255)*(a>0),a]).round().astype("uint8")).save(f"{OUT}/Glasses{n:02d}.png",optimize=True)
if __name__=="__main__":
    from multiprocessing import get_context
    with get_context("fork").Pool(4) as p: p.map(make,range(LAST+1))
    Image.open(A+"shadow.png").crop(CROP).resize(SIZE,Image.LANCZOS).save(OUT+"/GlassesShadow.png",optimize=True)
