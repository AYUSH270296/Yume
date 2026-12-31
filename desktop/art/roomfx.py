"""Packs the rendered room for the player's graphics-card program (assets/room.glsl).
usage: python roomfx.py render.png light.png assets"""
import sys
import numpy as np
from PIL import Image
W,H=1920,1080
WIN=(.0310352303523036,.1253959650707619,.1929647696476965,.5596040349292382)
BARS=[(0.08740562248995992,0,0.09061847389558231,1),(0.1427309236947792,0,0.14594377510040168,1),(0,0.4512525658188309,1,0.4569643016510486),(0,0.3413429272646139,1,0.34705466309683175),(0,0.2314332887103971,1,0.23714502454261482)]
room,light,out=sys.argv[1:4]
im=Image.open(room).convert("RGB").resize((W,H),Image.LANCZOS); a=np.asarray(im).astype(float)
yy,xx=np.mgrid[0:H,0:W]; a*=(1-.30*np.clip(((xx/W-.5)/.62)**2+((yy/H-.45)/.75)**2-.25,0,1))[...,None]*.86   # calm evening light
# where snow may fall: the window panes, without frame and bars
g=(xx>=WIN[0]*W+25)&(xx<WIN[2]*W-3)&(yy>=WIN[1]*H+17)&(yy<WIN[3]*H-3)
for x0,y0,x1,y1 in BARS: g&=~((xx>=x0*W-1)&(xx<=x1*W+1)&(yy>=y0*H-1)&(yy<=y1*H+1))
Image.fromarray(a.clip(0,255).astype(np.uint8)).save(out+"/room.jpg",quality=93,subsampling=0)
Image.fromarray((g*255).astype(np.uint8)).resize((960,540),Image.BOX).save(out+"/panes.png",optimize=True)
Image.open(light).convert("RGB").resize((640,360),Image.LANCZOS).save(out+"/glow.jpg",quality=95,subsampling=0)
