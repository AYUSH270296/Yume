"""A broad, slanted brush: thick one way, thin the other, sharp where it leaves the paper."""
import re, numpy as np
from PIL import Image, ImageDraw, ImageFilter
from svgpathtools import parse_path
from scipy.ndimage import gaussian_filter1d, gaussian_filter
def kvg(f): return [re.search(r' d="([^"]+)"',p).group(1) for p in re.findall(r'<path[^>]*>',open(f).read())]
LAT={'Y':["M14,20C26,24,38,34,46,50","M84,8C78,30,62,52,46,64C36,72,24,78,10,80","M47,58C50,70,48,84,38,98"],
 'U':["M20,12C12,38,14,66,32,74C50,80,70,58,80,10","M80,10C76,38,76,66,96,80"],
 'M':["M26,14C26,42,20,68,6,84","M26,16C34,34,42,50,48,64","M78,10C70,30,60,50,48,64","M78,10C76,38,80,66,98,82"],
 'E':["M30,14C50,16,68,13,86,6","M34,16C16,34,10,58,22,74C36,90,68,82,94,66","M24,46C40,47,56,44,72,37"]}
def letter(paths,size,nib=17,ang=-38,flat=.30,seed=1,slant=0,end=.25):
    S=3; N=size*S; pad=int(N*.35); im=np.zeros((N+2*pad,N+2*pad),np.float32); rng=np.random.default_rng(seed); k=N/100; a=np.radians(ang)
    for si,d in enumerate(paths):
        P=parse_path(d); n=420; z=np.array([P.point(P.ilength(u*P.length(),s_tol=1e-3) if 0<u<1 else u) for u in np.linspace(0,1,n)]); t=np.linspace(0,1,n); x,y=z.real,z.imag; x=x-(y-50)*slant
        press=np.interp(t,[0,.06,.25,.6,.88,1],[.55,1.05,1,.94,.74,end])*(1+.05*gaussian_filter1d(rng.standard_normal(n),40)*6)
        L=Image.new("L",(im.shape[1],im.shape[0])); D=ImageDraw.Draw(L); w=nib*k/2; prev=None
        for i in range(n):
            c=(pad+x[i]*k,pad+y[i]*k); u=(np.cos(a)*w*press[i],np.sin(a)*w*press[i]); v=(-np.sin(a)*w*flat*press[i],np.cos(a)*w*flat*press[i])
            q=[(c[0]+su*u[0]+sv*v[0],c[1]+su*u[1]+sv*v[1]) for su,sv in((-1,-.6),(-.86,-1),(.86,-1),(1,-.6),(1,.6),(.86,1),(-.86,1),(-1,.6))]
            if prev:
                for j in range(8): D.polygon([prev[j],prev[(j+1)%8],q[(j+1)%8],q[j]],fill=255)
            D.polygon(q,fill=255); prev=q
        A=np.asarray(L,np.float32)/255
        # towards the end a few hairs part
        M=Image.new("L",L.size); D=ImageDraw.Draw(M)
        for b in range(9):
            o=rng.uniform(-.85,.85); i0=int(n*rng.uniform(.42,.78)); pts=[(pad+x[i]*k+o*np.cos(a)*w*press[i]+rng.normal(0,.25),pad+y[i]*k+o*np.sin(a)*w*press[i]) for i in range(i0,n)]
            for i in range(len(pts)-1): D.line((*pts[i],*pts[i+1]),fill=int(255*min(1,i/50)),width=int(rng.uniform(1.5,4.6)*size/260)+1)
        A=A*(1-np.asarray(M,np.float32)/255*.95); im=1-(1-im)*(1-A)
    r=np.random.default_rng(seed+50).standard_normal(im.shape); r=gaussian_filter(r,2.2*size/260); r/=r.std(); im=np.clip((gaussian_filter(im,1.6*size/260)+r*.05-.5)*5+.5,0,1)
    o=Image.fromarray((im*255).astype(np.uint8)); return o.resize((o.width//S,o.height//S),Image.LANCZOS)
def column(items,size,step,**kw):
    ls=[letter(p,size,seed=i+3,**kw) for i,p in enumerate(items)]; W=max(l.width for l in ls); H=int(step*(len(ls)-1))+ls[0].height; o=Image.new("L",(W,H))
    for i,l in enumerate(ls): t=Image.new("L",(W,H)); t.paste(l,((W-l.width)//2,int(i*step))); o=Image.fromarray(np.maximum(np.asarray(o),np.asarray(t)))
    return o.crop(o.getbbox())
