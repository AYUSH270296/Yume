import re, numpy as np, sys
from PIL import Image, ImageDraw, ImageFilter
from svgpathtools import parse_path
from scipy.ndimage import gaussian_filter, gaussian_filter1d
def strokes(): return [(re.search(r'kvg:type="([^"]*)"',p).group(1) if 'kvg:type' in p else "", re.search(r' d="([^"]+)"',p).group(1)) for p in re.findall(r'<path[^>]*>',open('yume.svg').read())]
def paint(size=1000,width=.088,seed=5,only=None,paths=None):
    S=2; N=size*S; img=Image.new("L",(int(N*1.5),int(N*1.5))); ox=oy=N*.25; k=N/109; rng=np.random.default_rng(seed); out=np.zeros((img.height,img.width),np.float32)
    for si,(typ,d) in enumerate(paths or strokes()):
        if only is not None and si not in only: continue
        P=parse_path(d); L=P.length(); n=max(40,int(L*k/3)); t=np.linspace(0,1,n); z=np.array([P.point(P.ilength(u*L,s_tol=1e-3) if 0<u<1 else u) for u in t]); x,y=z.real,z.imag
        # a hand is never straight: push on a little past the end, sway, and lean
        sway=gaussian_filter1d(rng.standard_normal(n),n*.16,mode="nearest"); sway*=.55/max(1e-6,np.abs(sway).max()); dx,dy=np.gradient(x),np.gradient(y); q=np.hypot(dx,dy)+1e-9; nx,ny=-dy/q,dx/q; x=x+nx*sway; y=y+ny*sway; x=x+(y-54)*-.05
        last=typ[:1] if typ else ""
        # pressure along the stroke: press in, travel, then stop, hook or sweep away
        press=np.interp(t,[0,.05,.16,.5,.84,.95,1],[.62,1.08,.92,.70,.86,1.06,.72])
        if last in "㇒㇓": press=np.interp(t,[0,.05,.18,.55,.85,1],[.66,1.12,1.0,.80,.42,.05])
        elif last in "㇏": press=np.interp(t,[0,.3,.78,.9,1],[.25,.6,1.25,.9,.05])
        elif last in "㇆㇕㇇": press=np.interp(t,[0,.06,.35,.55,.64,.8,1],[.7,1.0,.68,.85,1.15,.85,.28])
        elif last in "㇔": press=np.interp(t,[0,.5,.8,1],[.25,.95,1.15,.5])
        w=width*109*press*(1+.10*rng.standard_normal())*np.interp(L,[8,20,60],[.78,.94,1.06])*(1+.05*gaussian_filter1d(rng.standard_normal(n),n*.05,mode="nearest")*4)
        speed=np.interp(t,[0,.12,.5,.88,1],[.25,.7,1,.8,.45]); B=150; off=np.linspace(-.5,.5,B)+rng.normal(0,.0035,B); wet=rng.normal(1.0,.13,B)+.16*gaussian_filter1d(rng.standard_normal(B),6)*3-.55*np.abs(off*2)**5; dist=np.cumsum(np.r_[0,np.hypot(np.diff(x),np.diff(y))]); dry=.0125*rng.uniform(.75,1.35)*(1+.5*(si%4==3))
        layer=Image.new("L",img.size); D=ImageDraw.Draw(layer); dx,dy=np.gradient(gaussian_filter1d(x,3)),np.gradient(gaussian_filter1d(y,3)); q=np.hypot(dx,dy)+1e-9; nx,ny=-dy/q,dx/q; nx,ny=gaussian_filter1d(nx,n*.02+1),gaussian_filter1d(ny,n*.02+1)
        r0=w[0]*.5; 
        for b in range(B):
            s0=int(max(0,(1-np.sqrt(max(0,1-(off[b]*2)**2)))*n*.035+rng.integers(0,3))); s1=n-int((1-np.sqrt(max(0,1-(off[b]*2)**2)))*n*.03+rng.integers(0,max(2,int(n*.02))))
            X=ox+(x+nx*off[b]*w)*k; Y=oy+(y+ny*off[b]*w)*k; grain=gaussian_filter1d(rng.standard_normal(n),5)*2.2; paper=gaussian_filter1d(rng.standard_normal(n),1.3)*.8
            inkl=wet[b]-dist*dry*speed*.95+.20*grain*speed+.10*paper*speed; v=np.clip((inkl-.18)*3.4,0,1); lw=max(2,int(round(w.mean()*k/B*2.1)))
            for i in range(s0,max(s0+1,s1-1)):
                if v[i]>.04: D.line((X[i],Y[i],X[i+1],Y[i+1]),fill=int(255*v[i]),width=max(2,int(round(w[i]*k/B*2.2))))
        a=np.asarray(layer,np.float32)/255; out=1-(1-out)*(1-a*.97)
    for _ in range(16 if not paths else 0):
        ys,xs=np.nonzero(out>.8); j=rng.integers(len(ys)); g=rng.uniform(0,6.28); r=N*rng.uniform(.03,.10); cy,cx=int(ys[j]+np.sin(g)*r),int(xs[j]+np.cos(g)*r); rr=N*rng.uniform(.0012,.0045); R=int(rr*2)+2
        if R<cy<out.shape[0]-R and R<cx<out.shape[1]-R: yy,xx=np.mgrid[-R:R,-R:R]; out[cy-R:cy+R,cx-R:cx+R]=np.maximum(out[cy-R:cy+R,cx-R:cx+R],np.clip(1.3-np.hypot(yy,xx*rng.uniform(.75,1.25))/rr,0,1))
    out=gaussian_filter(out,.9); im=Image.fromarray((np.clip(out,0,1)*255).astype(np.uint8)); im=im.resize((im.width//S,im.height//S),Image.LANCZOS); return im.crop(im.getbbox())
if __name__=="__main__":
    W=Image.new("RGB",(1500,800),(214,232,196))
    for i,(w,s) in enumerate(((.088,5),(.105,9))): m=paint(620,w,s); W.paste((17,24,18),(40+i*740,40),m)
    W.save("brush.png")
