"""Draws the start menu and the loading bar.
usage: python panels.py assets"""
import sys
from PIL import Image, ImageDraw, ImageFont
INK=(20,14,38); RED=(214,40,64); GOLD=(255,200,72)
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
PW,PH=136,70   # start menu and loading bar, drawn on top of the scene at (164,104)
def label(d,x,y,t,c):
    f=ImageFont.load_default_imagefont(); d.fontmode="1"
    d.text((x+1,y+1),t,font=f,fill=INK+(255,)); d.text((x,y),t,font=f,fill=c+(255,))
def panels(out):
    st=Image.new("RGBA",(PW,PH*13))
    for n in range(13):
        im=Image.new("RGBA",(PW,PH)); d=ImageDraw.Draw(im)
        top=30 if n<8 else 0
        d.rectangle((1,top,PW-2,PH-1),fill=(20,12,40,225)); d.rectangle((0,top+1,PW-1,PH-2),fill=(20,12,40,225)); d.rectangle((2,top+2,PW-3,PH-3),outline=GOLD+(255,)); 
        if n<8:
            label(d,10,top+6,"NOW LOADING"+"."*(n%4),(255,240,210)); d.rectangle((10,top+22,PW-11,top+31),outline=(255,240,210,255))
            for k in range(n+1): d.rectangle((12+k*14,top+24,23+k*14,top+29),fill=lerp(GOLD,RED,k/7)+(255,))
        else:
            for i,t in enumerate(("OPEN VIDEO","IPTV / WEB LINK","CHANNELS","SUBTITLES")):
                y=5+i*15; on=n-9==i
                if on: d.rectangle((5,y,PW-6,y+14),fill=RED+(255,)); d.polygon([(9,y+4),(9,y+10),(13,y+7)],fill=GOLD+(255,))
                label(d,20,y+2,t,(255,255,255) if on else (240,214,226))
        st.paste(im,(0,PH*n))
    st.save(out,optimize=True); return st
panels(sys.argv[1]+"/panels.png")
