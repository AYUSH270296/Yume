# the welcome, as the app shows it
import os,sys,math
from izakaya import *
import multiprocessing as mp
A=Image.open('../../desktop/pictures/plaques.webp').convert("RGBA"); cw,ch=A.width//4,A.height//2
OFF=[A.crop((i*cw,0,(i+1)*cw,ch)).resize((118*2,388*2),Image.LANCZOS) for i in range(4)]; ON=[A.crop((i*cw,ch,(i+1)*cw,ch*2)).resize((118*2,388*2),Image.LANCZOS) for i in range(4)]
BUB=Image.open('../../desktop/pictures/bubble.webp').convert("RGBA")
CUT=Image.new("L",(W,H)); ImageDraw.Draw(CUT).rectangle((0,522,W,H),fill=255)
def e_(t): return ease(t)
def man(t): return f"man2/{min(max(round(t*60),27),192):04d}.png"
def put2(c,spr,cx,top,ang,a=1.,clip=True):        # a board hanging from its cord, turned around the beam
    s,co=math.sin(ang),math.cos(ang); L=Image.new("RGBA",(W,H)); x0=cx-59; inv=(2*co,2*s,0,-2*s,2*co,0)
    # picture position = 2*(R^-1 (p - pivot) + pivot - corner)
    px,py=cx,524.; kx=2*(-co*px-s*py+px-x0); ky=2*(s*px-co*py+py-top); L=spr.transform((W,H),Image.AFFINE,(2*co,2*s,kx,-2*s,2*co,ky),Image.BICUBIC)
    m=L.getchannel("A"); m=ImageChops.multiply(m,CUT) if clip else m; m=m.point(lambda v:int(v*a)) if a<1 else m
    sh=ImageChops.offset(m,3,7).filter(ImageFilter.GaussianBlur(7)).point(lambda v:int(v*.42)); c.paste((6,8,4),(0,0),ImageChops.multiply(sh,CUT)); c.paste(L,(0,0),m)
bar2=strip.resize((430,58),Image.LANCZOS)
def frame2(t):
    c=BACK.copy(); s0=t-2.3
    for i in range(4):
        s=s0-i*.085
        if s<=0: continue
        u=1-math.exp(-7.5*s)*(math.cos(6.5*s)+1.1*math.sin(6.5*s)); up=ease((s0-.5)/.3) if i==0 else 0
        dy=-388*1.05*(1-u)+12*up; ang=.050*math.exp(-2.3*s)*math.sin(7.2*s+i*.9); put2(c,OFF[i],712+121*i+59,524+dy,ang)
        if up>0: put2(c,ON[i],712+121*i+59,524+dy,ang,up)
    a=ease((s0-.75)/.5)
    if a>0:
        k=c.copy(); L=Image.new("L",(W,H)); L.paste(bar2,(744,936)); k.paste((172,206,92),(0,0),L.point(lambda v:int(v*.95))); hand(k,(958,977),"Open a video",36,(22,34,14),"ms",w=1.3); c=Image.blend(c,k,a)
    c.paste(FRONT,(0,0),FRONT); r=Image.open(man(t)).convert("RGBA"); c.paste(r,(0,0),ImageChops.multiply(r.getchannel("A"),feather)); steam(c,t)
    s=t-.62; g=ease((t-2.12)/.3); al=ease(s/.14)*(1-g)
    if s>0 and al>0:
        z=(1-math.exp(-9*s)*(math.cos(9*s)+.5*math.sin(9*s)))*(1-.06*g); px,py=568.,749.; x0,y0=px-8*z,py-189*z; q=2/max(z,.02); L=BUB.transform((W,H),Image.AFFINE,(q,0,-x0*q,0,q,-y0*q),Image.BICUBIC); m=L.getchannel("A").point(lambda v:int(v*al)); c.paste((4,10,4),(0,9),m.filter(ImageFilter.GaussianBlur(9)).point(lambda v:int(v*.4))); c.paste(L,(0,0),m)
    return c
def one(i): frame2(i/60).crop((0,30,1920,1110)).save(f'film2/{i:04d}.jpg',quality=94,subsampling=0)
if __name__=='__main__':
    os.makedirs('film2',exist_ok=True); n=int(os.environ.get("N","330"))
    with mp.get_context('fork').Pool(2) as p: list(p.imap_unordered(one,range(0,n),chunksize=5))
    os.system('ffmpeg -y -loglevel error -framerate 60 -i film2/%04d.jpg -c:v libx264 -preset slow -crf 20 -pix_fmt yuv420p -movflags +faststart "out/Yume welcome.mp4"')
