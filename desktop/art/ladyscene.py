from stills import *
from people_ease import ease
SW,SH=1600,900
FILM=night((1920,1200)).crop((60,80,1860,1092)).resize((SW,SH),Image.LANCZOS); FILM=ImageEnhance.Brightness(FILM).enhance(1.25); sub_(FILM,"Don't tell anyone we were here.",(SW//2+190,SH-64),40)
def slipimg(lines,size,rot):
    c=Image.new("RGB",(SW,SH)); a=Image.new("L",(SW,SH)); f=penfont(size); pad=30; w=int(max(f.getlength(t) for t in lines))+pad*2; h=int(len(lines)*size*1.35)+pad; x,y=565,330; P=Image.new("RGB",(w,h)); P.paste(paper(w,h,5)); yy=pad*.5+size
    for i,t in enumerate(lines): hand(P,(w/2,yy),t,size,INK,"ms",w=1.4,seed=i+2); yy+=size*1.35
    c=Image.new("RGB",(SW,SH),(246,247,236)); c.paste(P,(x,y)); ImageDraw.Draw(a).rectangle((x,y,x+w,y+h),fill=255); return c.rotate(rot,center=(x,y+h),resample=Image.BICUBIC,fillcolor=(246,247,236)),a.rotate(rot,center=(x,y+h),resample=Image.BICUBIC)
SL=[(2.25,3.95,slipimg(["Ohohoho~"],64,3)),(4.20,5.05,slipimg(["Enjoy!"],72,-2.5))]
def frame(t,f):
    c=FILM.copy(); a=ease((t-.10)/.75)*(1-ease((t-5.05)/.5)); r=Image.open(f).convert("RGBA")
    if r.size!=(800,600): r=r.resize((800,600),Image.LANCZOS)
    b=np.asarray(r,float).copy(); b[...,:3]=(b[...,:3]*np.array([1.07,1.0,.95])).clip(0,255); r=Image.fromarray(b.astype(np.uint8),"RGBA")
    if a>0:
        dx=-20-620*(1-a); L=Image.new("RGBA",(SW,SH)); L.paste(r,(0,SH-600)); L=L.transform((SW,SH),Image.AFFINE,(1,0,-dx,0,1,0),Image.BICUBIC); shd=L.getchannel("A").filter(ImageFilter.GaussianBlur(26)).point(lambda v:int(v*.5)); c.paste((2,10,8),(0,0),shd); c.paste(L,(0,0),L)
    for s,e,(pi,pa) in SL:
        k=ease((t-s)/.28)*(1-ease((t-e)/.28))
        if k>0: d=(1-k)*26; q=pa.transform(pa.size,Image.AFFINE,(1,0,0,0,1,-d),Image.BICUBIC).point(lambda v:int(v*k)); c.paste(pi.transform(pi.size,Image.AFFINE,(1,0,0,0,1,-d),Image.BICUBIC),(0,0),q)
    return c
