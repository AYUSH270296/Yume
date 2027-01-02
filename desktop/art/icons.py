from scene import *
K=2048                                                # drawn large, then made smaller
yy,xx=np.mgrid[0:K,0:K]/K; A=np.array([34,96,52])*(1-yy[...,None])+np.array([12,46,27])*yy[...,None]; A+=18*np.exp(-(((xx-.3)/.5)**2+((yy-.1)/.35)**2))[...,None]; I=Image.fromarray(A.clip(0,255).astype(np.uint8))
b=im.crop((1100,40,1760,700)).resize((K,K),Image.LANCZOS); yv=np.exp(-(((xx-.5)/.42)**2+((yy-.45)/.40)**2)**1.5)[...,None]*.72; b=Image.fromarray((np.asarray(b,float)*(1-yv)+np.array([242,248,228])*yv).clip(0,255).astype(np.uint8))
l=letter(kana[0],1280,nib=18,flat=.36,seed=3); l=l.crop(l.getbbox()); k=1060/max(l.size); l=l.resize((int(l.width*k),int(l.height*k)),Image.LANCZOS); ink(b,l,((K-l.width)//2-16,(K-l.height)//2-20),INK)
c=Image.new("L",(K,K)); ImageDraw.Draw(c).ellipse((146,146,K-146,K-146),fill=255); c=c.filter(ImageFilter.GaussianBlur(1.2))
rim=Image.new("L",(K,K)); ImageDraw.Draw(rim).ellipse((128,128,K-128,K-128),fill=255); I.paste((8,34,19),(0,0),rim.filter(ImageFilter.GaussianBlur(16)).point(lambda v:int(v*.8))); I.paste(b,(0,0),c)
# a little shade from the edge of the window
e=ImageChops.subtract(c,c.filter(ImageFilter.GaussianBlur(40)).transform((K,K),Image.AFFINE,(1,0,0,0,1,-26))); I.paste((16,40,22),(0,0),ImageChops.multiply(e.filter(ImageFilter.GaussianBlur(14)).point(lambda v:int(v*.75)),c))
def small(s):                                        # at tiny sizes the letter needs all the room
    if s>48: return I.resize((s,s),Image.LANCZOS)
    J=Image.new("RGB",(K,K),(18,66,37)); J.paste(Image.blend(b,Image.new("RGB",(K,K),(240,247,226)),.55),(0,0),c.resize((K,K)) if s>24 else Image.new("L",(K,K),255)); L=l.resize((int(l.width*1.28),int(l.height*1.28)),Image.LANCZOS).filter(ImageFilter.MaxFilter(9 if s>24 else 21)); J.paste(INK,((K-L.width)//2-10,(K-L.height)//2-10),L)
    return J.resize((s,s),Image.LANCZOS)
def cut(i,r=.225):
    s=i.width; m=Image.new("L",(s*4,s*4)); ImageDraw.Draw(m).rounded_rectangle((0,0,s*4-1,s*4-1),int(s*4*r),fill=255); i=i.convert("RGBA"); i.putalpha(m.resize((s,s),Image.LANCZOS)); return i
Y='../../'
I.resize((1024,1024),Image.LANCZOS).save(Y+'ios/Yume/Assets.xcassets/AppIcon.appiconset/icon.png',optimize=True)
ic=[cut(small(s)) for s in(256,128,64,48,40,32,24,20,16)]; ic[0].save(Y+'desktop/packaging/Yume.ico',sizes=[(x.width,)*2 for x in ic],append_images=ic[1:])
mac=Image.new("RGBA",(1024,1024),(0,0,0,0)); z=cut(I.resize((824,824),Image.LANCZOS),.2237); sh=Image.new("RGBA",(1024,1024),(0,0,0,0)); sh.paste((0,0,0,90),(100,112),z.getchannel("A")); mac.alpha_composite(sh.filter(ImageFilter.GaussianBlur(12))); mac.alpha_composite(z,(100,100)); mac.save(Y+'desktop/packaging/Yume.icns',sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
cut(I.resize((256,256),Image.LANCZOS)).save(Y+'desktop/pictures/icon.png',optimize=True); cut(I.resize((512,512),Image.LANCZOS)).save('icon-round.png')
# the side of the installer
s=im.crop((1120,0,1747,1200)).resize((164*3,314*3),Image.LANCZOS); n=hira.resize((int(hira.width*1.0),int(hira.height*1.0)),Image.LANCZOS); v=Image.new("L",s.size); ImageDraw.Draw(v).ellipse((20,-40,470,620),fill=130); s.paste((232,242,220),(0,0),v.filter(ImageFilter.GaussianBlur(60))); ink(s,n,((s.width-n.width)//2,70),INK); seal(s,392,500,54); s.resize((164,314),Image.LANCZOS).save(Y+'desktop/packaging/side.bmp')
o=Image.new("RGB",(1200,420),(226,230,222)); ImageDraw.Draw(o).rectangle((0,300,1200,420),fill=(30,32,36)); o.paste(cut(I.resize((260,260),Image.LANCZOS)),(20,20),cut(I.resize((260,260),Image.LANCZOS))); x=20
for q in ic[1:]: o.paste(q,(x,360-q.height//2),q); x+=q.width+24
o.paste(mac.resize((280,280)),(320,10),mac.resize((280,280))); o.paste(Image.open(Y+'desktop/packaging/side.bmp').convert("RGB"),(660,0)); o.save('sv.jpg',quality=95)
