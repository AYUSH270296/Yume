# the boards and the bubble, sharp enough for large screens
import os
from izakaya import *
S=2.5
P4=Image.open('pq4.png').convert("RGBA"); q=P4.width/1920
def words2(c,i,sel,S):
    cw=c.width; n=len(JP[i]); s=74 if n==2 else 54; st=80 if n==2 else 56; y=(652 if n==2 else 640)-524
    for k,ch in enumerate(JP[i]): L=Image.new("L",c.size); ImageDraw.Draw(L).text((59*S,(y+k*st)*S),ch,font=ImageFont.truetype(BR,round(s*S)),fill=255,anchor="mm",stroke_width=2); c.paste((30,16,8),(0,0),L)
    for k,t in enumerate(EN[i]): hand(c,(59*S,(312+k*30)*S),t,round(25*S),(120,30,20) if sel else (58,36,20),"ms",w=1.25,seed=k+i*3)
A=Image.new("RGBA",(round(118*S)*4,round(388*S)*2),(0,0,0,0))
for i in range(4):
    for sel in(0,1):
        cr=P4.crop(tuple(round(v*q) for v in (712+i*121,524,712+i*121+118,912))).resize((round(118*S),round(388*S)),Image.LANCZOS); al=cr.getchannel("A"); rgb=np.asarray(cr.convert("RGB"),float)
        if sel: rgb=(rgb*np.array([1.13,1.10,1.0])+np.array([10,10,4])).clip(0,255)
        c=Image.fromarray(rgb.astype(np.uint8)); words2(c,i,sel,S); c=c.convert("RGBA"); c.putalpha(al); A.paste(c,(round(118*S)*i,round(388*S)*sel))
OUT='../../desktop/pictures/'; A.save(OUT+'plaques.webp',quality=92,method=6)
def bubble2(Z=2,w=520,h=210,S=3):                      # a bubble drawn with one brush line, its tail pointing to him
    M=Image.new("L",((w+120)*S,(h+60)*S)); d=ImageDraw.Draw(M); x0,y0=100*S,14*S; r=(h*.47)*S
    d.rounded_rectangle((x0,y0,x0+w*S,y0+h*S),int(r),fill=255); d.polygon([(x0+34*S,y0+h*S*.56),(6*S,y0+h*S*.90),(x0+78*S,y0+h*S*.86)],fill=255)
    M=M.filter(ImageFilter.GaussianBlur(3*S)).point(lambda v:255 if v>127 else 0); big=M.resize(((w+120)*Z,(h+60)*Z),Image.LANCZOS)
    wob=gaussian_filter(np.random.default_rng(3).standard_normal((M.height,M.width)),26*S); wob/=wob.std(); dist=distance_transform_edt(np.asarray(M)>0)/S; line=np.clip((3.4+1.2*wob-dist)*1.4,0,1)*(np.asarray(M)>0); line=Image.fromarray((line*255).astype(np.uint8)).resize(big.size,Image.LANCZOS)
    o=Image.new("RGBA",big.size,(0,0,0,0)); o.paste(paper(*big.size,4),(0,0)); o.putalpha(big); o.paste((30,36,28),(0,0),line); o.putalpha(big)
    q=Image.new("RGB",big.size,(0,0,0)); f=ImageFont.truetype(BR,76*Z); ad2=[62,60,46,46,46,62,62,66,40]; ad2=[v*Z for v in ad2]; gx=(100+w/2)*Z-sum(ad2)/2
    L=Image.new("L",big.size); 
    for ch,a in zip("いらっしゃいませ！",ad2): b=f.getbbox(ch); ImageDraw.Draw(L).text((gx+a/2-(b[0]+b[2])/2,92*Z),ch,font=f,fill=255,anchor="lm",stroke_width=1); gx+=a
    o.paste(INK,(0,0),L); T=Image.new("RGB",big.size); hand(T,((100+w/2)*Z,176*Z),"Welcome, come on in!",36*Z,(255,255,255),"ms",w=1.1); o.paste((70,96,52),(0,0),T.convert("L")); return o
bubble2().save(OUT+'bubble.webp',quality=94,method=6); print(bubble2().size)
