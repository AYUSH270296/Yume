from stills import *
import os, subprocess
from people_ease import ease
# still parts of the stall, at full size
def lay(f): return Image.open(f).convert("RGBA").resize((W,H),Image.LANCZOS)
S0,S1=lay('stall0.png'),lay('stall1.png')
K=W/1440; BOX=(int(.115*W)+6,int((1-.575)*H)+6,int(.50*W)-6,int((1-.14)*H)-6)
feather=Image.new("L",(W,H)); ImageDraw.Draw(feather).rectangle(BOX,fill=255); feather=feather.filter(ImageFilter.GaussianBlur(2.5))
def px(x,z,y=.158): d=3.45+y; s=W*50/36/d; return .5*W+(x-.45)*s-.185*W*1, .5*H-(z-1.5)*s
bx0,bz0=px(.58,1.625); bx1,bz1=px(1.235,1.00); BR_=(int(bx0),int(bz0),int(bx1),int(bz1))         # where the boards hang
# the boards alone: what the second picture has and the first has not
a1=np.asarray(S1,float); m=np.zeros((H,W)); m[int(px(0,1.598,.12)[1]):BR_[3],BR_[0]:BR_[2]]=1; B=a1.copy(); B[...,3]*=m; BOARD=Image.fromarray(B.astype(np.uint8),"RGBA")      # the opening is empty in the first picture
TXT=["Open a video","Live TV and channels","YouTube or web link","Subtitles and settings"]; ys=[px(0,1.425-i*.118)[1] for i in range(4)]; lx0=px(.60,0)[0]; lx1=px(1.215,0)[0]
BT=Image.new("RGB",(W,H)); bm=np.asarray(BOARD); base=Image.fromarray(bm[...,:3].copy())
strip=paint(900,.085,12,paths=[("㇐","M4,50c30,-2,70,2,101,-1")]); L=Image.new("L",(W,H)); L.paste(strip.resize((int(lx1-lx0)-24,62),Image.LANCZOS),(int(lx0)+12,int(ys[0])-31)); base.paste((172,206,92),(0,0),L.point(lambda v:int(v*.92)))
for i,t in enumerate(TXT): hand(base,(lx0+40,ys[i]+13),t,39,(38,22,10),seed=i,w=1.5)
BOARD=Image.merge("RGBA",(*base.split(),BOARD.getchannel("A")))
# the garden behind, with shade under the roof
p=im.copy(); veil=Image.new("L",(W,H)); ImageDraw.Draw(veil).ellipse((1300,-90,1960,640),fill=130); p.paste((226,238,214),(0,0),veil.filter(ImageFilter.GaussianBlur(120)))
q0,q1=px(-.11,1.61,.2),px(1.29,.95,.2); sh=Image.new("L",(W,H)); ImageDraw.Draw(sh).rectangle((q0[0],q0[1],q1[0],q1[1]+40),fill=255); dark=ImageEnhance.Brightness(p.filter(ImageFilter.GaussianBlur(5))).enhance(.42); p.paste(dark,(0,0),sh.filter(ImageFilter.GaussianBlur(1)))
g=Image.new("L",(W,H)); ImageDraw.Draw(g).ellipse((q0[0]-60,q0[1]+40,q0[0]+560,q1[1]),fill=70); g=ImageChops.multiply(g.filter(ImageFilter.GaussianBlur(70)),sh); p.paste((240,190,110),(0,0),g)
gs=Image.new("L",(W,H)); ImageDraw.Draw(gs).ellipse((-40,1060,1330,1290),fill=150); p.paste((8,22,8),(0,0),gs.filter(ImageFilter.GaussianBlur(40)))
ink(p,hira,(1590-hira.width//2,52),INK); seal(p,1750,486); BACK=p
FRONT=S0
# the greeting, one brush letter after another
GX,GY=int((q0[0]+q1[0])/2+190),int(ys[1]+10); GR="いらっしゃいませ！"; f=ImageFont.truetype(BR,104); G=Image.new("L",(W,H)); ad=[74,80,62,62,62,62,82,88,60]; gw=sum(ad); gx=GX-gw/2
for ch,w_ in zip(GR,ad): ImageDraw.Draw(G).text((gx+w_/2,GY),ch,font=f,fill=255,anchor="mm",stroke_width=1); gx+=w_
GE=Image.new("L",(W,H)); T=Image.new("RGB",(W,H)); hand(T,(GX,GY+96),"Welcome, come on in!",42,(255,255,255),"ms",w=1.2); GE=T.convert("L")
xx=np.arange(W)[None,:].repeat(H,0)
def shift(img,dy): return img.transform(img.size,Image.AFFINE,(1,0,0,0,1,-dy),Image.BICUBIC)
def clip01(v): return max(0.,min(1.,v))
bowl=px(.485,1.055,.09)
rs=np.random.default_rng(8); PUFF=[(rs.uniform(-34,34),rs.uniform(0,1),rs.uniform(-20,20),rs.uniform(14,26)) for _ in range(9)]
def steam(c,t):
    L=Image.new("L",(260,300)); d=ImageDraw.Draw(L)
    for x,ph,dr,r in PUFF: u=(t/3.0+ph)%1; X=130+x*.6+dr*u+10*math.sin(u*5+ph*6); Y=285-230*u; R=r*(.5+1.1*u); q=Image.new("L",L.size); ImageDraw.Draw(q).ellipse((X-R,Y-R*1.5,X+R,Y+R*1.5),fill=int(62*math.sin(math.pi*u)**1.2)); L=ImageChops.add(L,q.filter(ImageFilter.GaussianBlur(13)))
    c.paste((250,250,240),(int(bowl[0])-130,int(bowl[1])-285),L)
import math
def frame(t,man):
    c=BACK.copy()
    g1=clip01((t-.75)/.95); g0=1-ease((t-2.15)/.45)
    if g1>0 and g0>0:
        x0=GX-gw/2-40; edge=x0+(gw+120)*g1; M=np.clip((edge-xx)/46.,0,1)*g0; c.paste((250,248,232),(0,0),Image.fromarray((np.asarray(G)*M).astype(np.uint8))); e=ease((t-1.35)/.5)*g0
        if e>0: c.paste((214,232,178),(0,0),GE.point(lambda v:int(v*e)))
    b=t-2.35
    if b>0:                                              # the boards roll down like a blind and settle softly
        h=BR_[3]-BR_[1]+10; u=1-math.exp(-5.2*b)*(math.cos(5.0*b)+1.04*math.sin(5.0*b)); s=min(1,b/.12); dy=-h*(1-u); s_=BOARD if abs(dy)<.02 else shift(BOARD,dy)
        cut=Image.new("L",(W,H)); ImageDraw.Draw(cut).rectangle((0,int(q0[1])-4,W,H),fill=255); c.paste(s_,(0,0),ImageChops.multiply(s_.getchannel("A"),cut))
    c.paste(FRONT,(0,0),FRONT)
    if man:
        r=lay(man); A=ImageChops.multiply(r.getchannel("A"),feather); c.paste(r,(0,0),A)
    steam(c,t); return c
def manfile(t):
    f=round(t*60)
    if f<27: f=27
    if f>192: k=((f-193)+45)%180; f=200+(k if k<=90 else 180-k)
    return f"man/{f:04d}.png"
if __name__=="__main__" and len(sys.argv)>0:
    import multiprocessing as mp
    A=os.environ.get("AT")
    if A:
        for t in map(float,A.split(",")): frame(t,manfile(t)).save(f"s{t:.2f}.jpg",quality=92)
