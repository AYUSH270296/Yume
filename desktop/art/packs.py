# Joins the drawn movements into the .pack files that Yume plays.
import struct, io, os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops
OUT='../../desktop/pictures/'
def feather(w,h): m=Image.new("L",(w,h)); ImageDraw.Draw(m).rectangle((5,5,w-6,h-6),fill=255); return m.filter(ImageFilter.GaussianBlur(2))
def pack(files,out,crop=None,size=None,soft=False,q=90):
    bl=[]
    for f in files:
        a=Image.open(f).convert("RGBA"); a=a.crop(crop) if crop else a; a=a.resize(size,Image.LANCZOS) if size else a
        if soft: a.putalpha(ImageChops.multiply(a.getchannel("A"),feather(*a.size)))
        b=io.BytesIO(); a.save(b,"WEBP",quality=q,method=4,alpha_quality=92); bl.append(b.getvalue())
    w,h=a.size; open(out,'wb').write(b'YUM1'+struct.pack('<III',w,h,len(bl))+b''.join(struct.pack('<I',len(b)) for b in bl)+b''.join(bl)); print(os.path.basename(out),w,h,len(bl),sum(map(len,bl))//1024,'KB')
if __name__=='__main__':
    if 'master' in sys.argv: pack([f'man2/{i:04d}.png' for i in range(27,193)],OUT+'master.pack',crop=(221,509,960,1032),soft=True)
    if 'lady' in sys.argv: pack([f'lady2/{i:04d}.png' for i in range(24,320)],OUT+'lady.pack')
    if 'phone' in sys.argv: pack([f'man3/{i:04d}.png' for i in range(27,193)],'../../ios/Yume/master-phone.pack',crop=(216,667,1005,1404),soft=True)
