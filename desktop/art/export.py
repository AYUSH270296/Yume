# Writes the pictures that Yume ships, from the drawn parts.
from scene import *
import struct, io, glob, shutil
OUT='../../desktop/pictures/'; os.makedirs(OUT,exist_ok=True)
SC=1.5                                             # sharper than full HD
def web(i,n,q=92): i.save(OUT+n,quality=q,method=6,exact=False)
def up(i): return i.resize((round(i.width*SC),round(i.height*SC)),Image.LANCZOS)
im.resize((2560,1600),Image.LANCZOS).save(OUT+'garden.jpg',quality=90,optimize=True,progressive=False)
m=Image.new("L",(W,H)); ImageDraw.Draw(m).polygon([(560,852),(600,790),(700,756),(800,738),(950,716),(1110,716),(1260,742),(1440,764),(1700,768),(1850,786),(1790,826),(1700,852),(1500,852),(1300,832),(1110,830),(900,836),(700,848)],fill=255)
yy,xx2=np.mgrid[0:H,0:W]; g_=np.exp(-(((xx2/W-.187)/.055)**2+((yy/H-.415)/.075)**2)); M=np.zeros((H,W,3),np.uint8); M[...,0]=np.asarray(m.filter(ImageFilter.GaussianBlur(7))); M[...,1]=(g_*255).astype(np.uint8); Image.fromarray(M).resize((960,600),Image.LANCZOS).save(OUT+'mask.png',optimize=True)
SB=(24,466,1314,1200); web(up(S0.crop(SB)),'stall.webp'); BB=(int(lx0)-14,int(q0[1])-6,int(lx1)+16,int(ys[3])+50); plain=np.asarray(S1,float); web(up(Image.fromarray((plain*np.pad(np.ones((BB[3]-BB[1],BB[2]-BB[0],1)),((BB[1],H-BB[3]),(BB[0],W-BB[2]),(0,0)))).astype(np.uint8),"RGBA").crop(BB)),'boards.webp')
def white(a,n,s=1): i=Image.new("RGBA",a.size,(255,255,255,0)); i.putalpha(a); web(i,n,95)
big=column(kana,600,492,nib=30,flat=.32); print('big',big.size,'hira',hira.size); white(big,'yume.webp')
white(strip.resize((1200,150),Image.LANCZOS),'stroke.webp')
GG=G.crop(G.getbbox()); print('greeting',G.getbbox()); f2=ImageFont.truetype(BR,208); G3=Image.new("L",(W*2,H)); gx=40
for ch,w_ in zip(GR,ad): ImageDraw.Draw(G3).text((gx+w_,300),ch,font=f2,fill=255,anchor="mm",stroke_width=2); gx+=w_*2
white(G3.crop(G3.getbbox()),'greeting.webp')
paper(1100,1300).save(OUT+'paper.jpg',quality=90)
sl=Image.new("RGBA",(138,138),(0,0,0,0)); d=ImageDraw.Draw(sl); d.rounded_rectangle((0,0,137,137),15,fill=(178,40,34,255)); d.text((69,66),"夢",font=ImageFont.truetype(BR,102),fill=(244,236,220,255),anchor="mm"); web(sl,'seal.webp')
p=night((1920,1200)).filter(ImageFilter.GaussianBlur(2.2)); r=Image.open('rk.png').convert("RGBA").resize((1920,1200),Image.LANCZOS); g9=Image.new("L",(W,H)); ImageDraw.Draw(g9).ellipse((200,150,1720,1150),fill=90); p.paste((120,92,44),(0,0),g9.filter(ImageFilter.GaussianBlur(160))); p.paste(r,(0,0),r); p.save(OUT+'stage.jpg',quality=90)
Image.open('room/r.png').convert("RGB").resize((1920,1080),Image.LANCZOS).save(OUT+'room.jpg',quality=92); shutil.copy('../../desktop/assets/glow.jpg',OUT+'glow.jpg'); shutil.copy(PEN,OUT+'pen.ttf'); Image.open('icon3.png').resize((256,256),Image.LANCZOS).save(OUT+'icon.png')
def pack(files,n,size=None,crop=None,mask=None,q=88):
    bl=[]
    for f in files:
        a=Image.open(f).convert("RGBA"); a=a.crop(crop) if crop else a; a=a.resize(size,Image.LANCZOS) if size else a
        if mask: a.putalpha(ImageChops.multiply(a.getchannel("A"),mask))
        b=io.BytesIO(); a.save(b,"WEBP",quality=q,method=4,alpha_quality=92); bl.append(b.getvalue())
    w,h=a.size; open(OUT+n,'wb').write(b'YUM1'+struct.pack('<III',w,h,len(bl))+b''.join(struct.pack('<I',len(b)) for b in bl)+b''.join(bl)); print(n,w,h,len(bl),sum(map(len,bl))//1024,'KB')
if __name__=='__main__':
    c=(round(.115*1440),round(.425*900),round(.50*1440),round(.86*900)); w,h=c[2]-c[0],c[3]-c[1]; fm=Image.new("L",(w,h)); ImageDraw.Draw(fm).rectangle((4,4,w-5,h-5),fill=255); fm=fm.filter(ImageFilter.GaussianBlur(1.6))
    pack([f'man/{i:04d}.png' for i in range(27,193)],'master.pack',crop=c,mask=fm); print('man box',[v*W/1440 for v in c])
    if os.path.exists('lady/0319.png'): pack([f'lady/{i:04d}.png' for i in range(24,320)],'lady.pack')
    print('SB',SB,'BB',BB,'lx',lx0,lx1,'ys',ys,'q0',q0,'q1',q1,'bowl',bowl,'GX',GX,GY)
