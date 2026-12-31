"""Draws the rakugo theatre, its cast and their speech bubbles. Original pixel art."""
import sys, math
from PIL import Image, ImageDraw, ImageFont

W,H=320,180
FONT="/usr/share/fonts/opentype/noto/NotoSerifCJK-Black.ttc"; SANS="/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
INK=(20,14,38); SKIN=(255,226,200); RED=(214,40,64); DRED=(140,20,56); GOLD=(255,200,72); WHITE=(255,250,240)
bayer=[[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
def grad(p,box,cols,mask=None):
    x0,y0,x1,y1=box
    for y in range(y0,y1):
        f=(y-y0)/max(1,y1-y0)*(len(cols)-1); i=int(f)
        for x in range(x0,x1): p[x,y]=cols[min(i+(f-i>(bayer[y%4][x%4]+.5)/16),len(cols)-1)]
def glyph(im,t,size,x,y,c,font=FONT,th=110):
    m=Image.new("L",im.size); ImageDraw.Draw(m).text((x,y),t,font=ImageFont.truetype(font,size),fill=255,anchor="mm")
    im.paste(c,(0,0),m.point(lambda v:255 if v>th else 0))

def stage():
    im=Image.new("RGB",(W,H)); p=im.load(); d=ImageDraw.Draw(im)
    grad(p,(0,0,W,128),[(60,24,40),(110,48,48),(150,78,56)])
    # gold folding screen with a pine and a red sun
    for i in range(6):
        x=26+i*45; up=4*(i%2); grad(p,(x,44+up,x+45,128),[(255,226,130),(246,196,84),(214,150,58)]); d.rectangle((x,44+up,x+44,127),outline=(120,62,30))
    d.ellipse((208,54,240,86),fill=RED)
    d.line([(150,127),(156,104),(148,88),(160,70),(176,62)],fill=(84,48,36),width=4); d.line([(154,98),(176,90),(190,94)],fill=(84,48,36),width=2)
    for x,y,r in((160,68,13),(180,60,14),(144,86,11),(188,92,11),(170,92,9)):
        d.ellipse((x-r,y-r//2,x+r,y+r//2),fill=(24,74,60)); d.ellipse((x-r+3,y-r//2,x+r-3,y),fill=(52,120,84))
    # floor
    grad(p,(0,128,W,H),[(176,104,62),(140,76,50),(96,48,44)])
    for y in(134,142,152,164): d.line((0,y,W,y),fill=(92,46,42))
    d.rectangle((0,126,W,128),fill=(70,30,34))
    # striped theatre curtain drawn to both sides, and valance
    cs=[(30,26,40),(200,44,52),(38,98,72)]
    for x in range(0,24): 
        for y in range(18,150):
            c=cs[(x//8)%3]; k=lerp(c,INK,.35 if (x+y//14)%8 in(0,1) else 0); p[x,y]=k; p[W-1-x,y]=k
    for x in range(W):
        dip=int(5*abs(math.sin(x/40*math.pi)))
        for y in range(0,17+dip): p[x,y]=lerp(RED,DRED,min(1,max(0,((x%8)-3)/4))) if y<14+dip else GOLD
    for i in range(7):
        x=40+i*40; d.line((x,16,x,22),fill=INK); d.ellipse((x-8,22,x+8,38),fill=(255,214,140)); d.ellipse((x-6,23,x+6,37),fill=(255,240,196)); d.rectangle((x-4,21,x+4,22),fill=INK); d.rectangle((x-4,38,x+4,39),fill=INK); glyph(im,"夢",12,x,29,RED,th=100)
    # name board and paper lamp
    d.rectangle((29,82,49,140),fill=INK); d.rectangle((31,84,47,136),fill=WHITE); d.line((33,140,29,150),fill=INK,width=2); d.line((45,140,49,150),fill=INK,width=2)
    glyph(im,"夢",16,39,97,INK); glyph(im,"亭",16,39,119,INK)
    d.rectangle((286,92,300,132),fill=INK); d.rectangle((288,94,298,126),fill=(255,226,150)); d.rectangle((291,100,295,120),fill=(255,250,220)); d.line((288,110,298,110),fill=(150,90,50)); d.rectangle((284,132,302,134),fill=INK)
    # cushion
    d.polygon([(66,146),(128,146),(136,158),(58,158)],fill=INK); d.polygon([(67,147),(127,147),(134,156),(60,156)],fill=(112,48,140)); d.line((62,154,132,154),fill=(150,84,180)); d.rectangle((95,150,99,152),fill=GOLD)
    # audience
    for i in range(12):
        x=8+i*28; y=170+(i*5)%4; d.ellipse((x-9,y-8,x+9,y+12),fill=INK); d.rectangle((x-15,min(y+8,H-1),x+15,H),fill=INK)
        if i%3==1: d.ellipse((x-4,y-13,x+4,y-5),fill=INK)
        if i%4==2: d.rectangle((x-10,y-2,x+10,y),fill=(120,40,60))
    return im

CW,CH=72,80
def body(d,c,c2,obi):   # kneeling, hands on lap
    d.polygon([(24,42),(48,42),(58,62),(64,76),(8,76),(14,62)],fill=INK); d.polygon([(25,43),(47,43),(56,62),(62,75),(10,75),(16,62)],fill=c)
    d.polygon([(29,42),(36,54),(43,42)],fill=WHITE); d.line((28,42,37,56),fill=c2,width=2); d.line((44,42,35,56),fill=c2,width=2)
    d.rectangle((22,56,50,61),fill=obi); d.line((22,58,50,58),fill=lerp(obi,WHITE,.4))
    d.line((10,72,62,72),fill=c2); d.polygon([(16,50),(25,44),(28,62),(18,68)],fill=c2); d.polygon([(56,50),(47,44),(44,62),(54,68)],fill=c2)
    d.line((25,45,27,61),fill=INK); d.line((47,45,45,61),fill=INK)
def face(d,skin=SKIN,mouth=0,blush=True):
    d.ellipse((22,14,50,44),fill=INK); d.ellipse((23,15,49,43),fill=skin)
    for x in(29,41): d.rectangle((x,28,x+2,31),fill=INK); d.point((x+2,28),fill=WHITE)
    if blush: d.rectangle((25,33,28,34),fill=(250,160,150)); d.rectangle((44,33,47,34),fill=(250,160,150))
    if mouth: d.ellipse((33,35,39,40),fill=DRED); d.line((35,39,37,39),fill=(255,140,140))
    else: d.line((33,36,39,36),fill=DRED); d.point((32,35),fill=DRED); d.point((40,35),fill=DRED)
def fan(d,x,y,m):
    dy=-3 if m else 0
    d.pieslice((x-13,y-13+dy,x+13,y+13+dy),200,340,fill=INK); d.pieslice((x-12,y-12+dy,x+12,y+12+dy),203,337,fill=WHITE)
    d.ellipse((x-3,y-10+dy,x+3,y-4+dy),fill=RED); d.rectangle((x-2,y-2+dy,x+2,y+3+dy),fill=SKIN)
def storyteller(d,m):
    body(d,(44,84,120),(28,54,88),(230,190,90)); face(d,mouth=m); d.pieslice((22,12,50,40),195,345,fill=INK); d.rectangle((23,24,24,29),fill=INK); d.rectangle((48,24,49,29),fill=INK); d.line((28,25,32,25),fill=INK); d.line((40,25,44,25),fill=INK); fan(d,60,54,m)
def samurai(d,m):
    d.line((6,40,30,68),fill=INK,width=4); d.line((6,40,28,66),fill=(120,30,50),width=2); d.rectangle((12,48,16,51),fill=GOLD)
    body(d,(150,40,56),(96,24,48),(40,40,60)); face(d,mouth=m); d.pieslice((22,12,50,42),180,235,fill=INK); d.pieslice((22,12,50,42),305,360,fill=INK); d.arc((24,14,48,40),225,315,fill=(150,170,190),width=4)
    d.rectangle((33,8,39,17),fill=INK); d.ellipse((30,5,42,11),fill=INK); d.rectangle((33,12,39,13),fill=WHITE); d.line((27,24,32,26),fill=INK,width=2); d.line((45,24,40,26),fill=INK,width=2)
    d.line((36,41,36,43),fill=INK)
def ninja(d,m):
    body(d,(52,48,88),(34,30,62),RED); d.ellipse((21,13,51,45),fill=INK); d.ellipse((22,14,50,44),fill=(52,48,88)); d.rectangle((25,26,47,33),fill=SKIN)
    for x in(29,41): d.rectangle((x,28,x+2,31),fill=INK); d.point((x+2,28),fill=WHITE)
    d.rectangle((23,20,49,24),fill=RED); d.rectangle((32,19,40,25),fill=(190,200,214)); d.rectangle((35,21,37,23),fill=INK); d.polygon([(49,21),(60,16+m*3),(61,20+m*3),(50,24)],fill=RED); d.polygon([(49,23),(58,25+m*2),(57,29+m*2),(49,25)],fill=DRED)
    d.line((31,38,41,38+m),fill=(34,30,62)); 
    for a,b in((62,58),(58,54),(66,54),(58,62),(66,62)): d.rectangle((a-1,b-1-m,a+1,b+1-m),fill=(200,210,224))
    d.point((62,58-m),fill=INK)
def tanuki(d,m):
    F=(150,104,70); d.ellipse((50,54,71,76),fill=INK); d.ellipse((51,55,70,75),fill=F); d.arc((51,55,70,75),300,60,fill=(84,54,44),width=4)
    body(d,(60,130,96),(34,90,72),GOLD)
    for x in(22,42): d.ellipse((x,9,x+9,19),fill=INK); d.ellipse((x+1,10,x+8,18),fill=F)
    d.ellipse((20,13,52,45),fill=INK); d.ellipse((21,14,51,44),fill=F); d.ellipse((25,29,47,44),fill=(244,220,180)); d.ellipse((23,24,34,34),fill=(72,46,42)); d.ellipse((38,24,49,34),fill=(72,46,42))
    for x in(28,42): d.rectangle((x,27,x+2,30),fill=WHITE); d.rectangle((x+1,28,x+2,30),fill=INK)
    d.ellipse((33,31,39,35),fill=INK); d.ellipse((33,37,39,42),fill=DRED) if m else d.arc((31,34,41,40),20,160,fill=INK)
    d.polygon([(34,6),(42,3),(44,13),(36,14)],fill=(70,170,90)); d.line((36,13,42,5),fill=(30,100,60))
def fox(d,m):
    F=(250,244,236); d.polygon([(52,72),(66,44+m),(71,52),(66,74)],fill=INK); d.polygon([(54,72),(66,47+m),(69,53),(64,73)],fill=F); d.polygon([(63,52),(66,47+m),(69,53)],fill=RED)
    body(d,(236,230,240),RED,RED)
    d.polygon([(21,24),(24,4),(35,16)],fill=INK); d.polygon([(51,24),(48,4),(37,16)],fill=INK); d.polygon([(23,22),(25,8),(33,17)],fill=F); d.polygon([(49,22),(47,8),(39,17)],fill=F); d.polygon([(25,18),(26,11),(30,16)],fill=RED); d.polygon([(47,18),(46,11),(42,16)],fill=RED)
    d.polygon([(20,24),(28,14),(44,14),(52,24),(44,38),(36,45),(28,38)],fill=INK); d.polygon([(21,24),(29,15),(43,15),(51,24),(43,37),(36,43),(29,37)],fill=F)
    d.line((26,27,32,30),fill=INK,width=2); d.line((46,27,40,30),fill=INK,width=2); d.line((25,25,29,26),fill=RED); d.line((47,25,43,26),fill=RED); d.rectangle((35,17,37,21),fill=RED); d.rectangle((35,37,37,38),fill=INK)
    d.line((27,34,31,35),fill=RED); d.line((45,34,41,35),fill=RED); 
    if m: d.rectangle((34,40,38,42),fill=DRED)
def lady(d,m):
    d.ellipse((17,8,55,44),fill=INK); d.ellipse((26,1,46,17),fill=INK); body(d,(200,84,120),(150,50,96),(60,40,110)); face(d,(255,238,228),m); d.pieslice((22,12,50,40),200,340,fill=INK)
    d.line((18,12,54,8),fill=GOLD); d.rectangle((53,6,56,9),fill=RED)
    for q,r in((0,-3),(3,0),(0,3),(-3,0)): d.rectangle((20+q-1,17+r-1,20+q+1,17+r+1),fill=(255,150,180))
    d.rectangle((19,16,21,18),fill=GOLD); fan(d,60,56,m)
def cast():
    who=[storyteller,samurai,ninja,tanuki,fox,lady]; im=Image.new("RGBA",(CW,CH*len(who)*2))
    for i,w in enumerate(who):
        for m in(0,1):
            c=Image.new("RGBA",(CW,CH)); w(ImageDraw.Draw(c),m); im.paste(c,(0,CH*(i*2+m)))
    return im

BW,BH=170,46
LINES=[("Welcome! Your show","is about to begin!","いらっしゃいませ！"),("We hope you enjoyed","the show!","ありがとうございました！"),("Leaving already?","Please do visit again!","またのお越しを！"),("Welcome! What shall","we watch today?","ようこそ！")]
def txt(im,x,y,t,c=INK):
    d=ImageDraw.Draw(im); d.fontmode="1"; d.text((x,y),t,font=ImageFont.load_default_imagefont(),fill=c+(255,))
def frame(im,w,h,tail):
    d=ImageDraw.Draw(im); d.rectangle((9,0,w-3,h-1),fill=INK+(255,)); d.rectangle((7,2,w-1,h-3),fill=INK+(255,)); d.rectangle((9,2,w-3,h-3),fill=WHITE+(255,))
    if tail: d.polygon([(0,h-12),(9,h-22),(9,h-10)],fill=INK+(255,)); d.polygon([(3,h-13),(10,h-19),(10,h-12)],fill=WHITE+(255,))
STEPS=5
def bubbles():
    im=Image.new("RGBA",(BW,BH*len(LINES)*STEPS))
    for i,(a,b,j) in enumerate(LINES):
        for s in range(STEPS):
            c=Image.new("RGBA",(BW,BH)); frame(c,BW,BH,True); n=round((len(a)+len(b))*(s+1)/STEPS)
            txt(c,15,4,a[:n]); txt(c,15,15,b[:max(0,n-len(a))])
            if s==STEPS-1: glyph(c,j,13,BW//2+4,35,RED+(255,),SANS,120)
            im.paste(c,(0,BH*(i*STEPS+s)))
    return im

# The cheeky cameo: a grand older geisha, fan to her lips. Poses: smile, wink, laugh, laugh, smoke, smoke.
GW,GH=176,104; GW2=220
def okami(im,pose):
    d=ImageDraw.Draw(im); S=(255,240,230); K=(46,34,84); K2=(74,54,120); y=-2 if pose==3 else 0
    d.polygon([(20,62),(68,62),(84,103),(6,103)],fill=INK); d.polygon([(22,63),(66,63),(82,103),(8,103)],fill=K); d.rectangle((22,86,68,103),fill=INK); d.rectangle((23,87,67,103),fill=(190,140,60))
    for x in range(26,66,8): d.rectangle((x,90,x+3,93),fill=RED); d.rectangle((x+4,96,x+7,99),fill=(240,206,120))
    d.rectangle((38,52,50,66),fill=S); d.polygon([(32,62),(40,57),(45,74),(38,82)],fill=WHITE); d.polygon([(56,62),(48,57),(43,74),(50,82)],fill=WHITE); d.line((33,62,45,82),fill=RED,width=2); d.line((55,62,43,82),fill=RED,width=2)
    d.ellipse((10,8+y,78,56+y),fill=INK); d.ellipse((26,0+y,62,24+y),fill=INK); d.line((16,30+y,22,18+y),fill=(150,140,170)); d.line((72,30+y,66,18+y),fill=(150,140,170)); d.line((34,5+y,46,3+y),fill=(150,140,170))
    d.ellipse((27,16+y,61,60+y),fill=S); d.pieslice((26,10+y,62,44+y),205,335,fill=INK)
    d.line((14,16+y,74,10+y),fill=GOLD,width=2); d.ellipse((72,6+y,79,13+y),fill=(70,170,130)); d.rectangle((36,12+y,52,15+y),fill=GOLD)
    for q,r in((0,-4),(4,0),(0,4),(-4,0)): d.ellipse((17+q-2,24+r-2+y,17+q+2,24+r+2+y),fill=(230,70,90))
    d.rectangle((16,23+y,18,25+y),fill=GOLD)
    for x,cl in((33,pose>=2),(49,pose>=1)):
        d.line((x,31+y,x+7,30+y),fill=(120,80,100))
        if cl: d.arc((x,35+y,x+7,41+y),190,350,fill=INK)
        else: d.line((x,36+y,x+7,35+y),fill=INK,width=2); d.rectangle((x+3,37+y,x+5,40+y),fill=INK)
        d.point((x if x<40 else x+7,37+y),fill=RED)
    d.point((30,44+y),fill=(120,80,100)); d.rectangle((29,45+y,33,46+y),fill=(255,180,180)); d.rectangle((55,45+y,59,46+y),fill=(255,180,180))
    # fan over her mouth, and sleeve
    d.polygon([(62,74),(80,80),(78,102),(56,98)],fill=INK); d.polygon([(63,76),(78,81),(76,101),(58,97)],fill=K2); d.rectangle((67,81,69,83),fill=(255,170,196)); d.rectangle((66,90,68,92),fill=(255,170,196))
    fx,fy=52,74; d.pieslice((fx-27,fy-27+y,fx+27,fy+27+y),205,335,fill=INK); d.pieslice((fx-25,fy-25+y,fx+25,fy+25+y),207,333,fill=RED); d.pieslice((fx-14,fy-14+y,fx+14,fy+14+y),207,333,fill=GOLD); d.rectangle((fx-3,fy-5+y,fx+5,fy+4+y),fill=S)
    for a in(225,250,275,300): d.line((fx,fy+y,fx+24*math.cos(math.radians(a)),fy+y+24*math.sin(math.radians(a))),fill=DRED)
HOST=[("Good evening, dear!","Enjoy your show."),("Movie night! Tea and","snacks ready, dear?"),("The end already?","Sweet dreams, dear~")]
def cameo():
    n=6+len(HOST)*2; im=Image.new("RGBA",(GW2,GH*n))
    for k in range(6,n):   # the same hostess greeting everyday shows
        c=Image.new("RGBA",(GW2,GH)); okami(c,0 if k%2==0 else 2); b=Image.new("RGBA",(134,34)); frame(b,134,34,True)
        for i,t in enumerate(HOST[(k-6)//2]): txt(b,13,5+i*12,t)
        c.alpha_composite(b,(84,8)); im.paste(c,(0,GH*k))
    for k in range(6):
        c=Image.new("RGBA",(GW,GH))
        if k<4:
            okami(c,k); b=Image.new("RGBA",(90,40)); frame(b,90,40,True)
            for i,t in enumerate(("My, my...","how naughty!") if k<2 else ("Ohohoho~","")): txt(b,13,6+i*12 if k<2 else 13,t)
            c.alpha_composite(b,(84,8))
        else:
            d=ImageDraw.Draw(c)
            for i in range(9):
                a=i*.7; r=(20,9)[k-4]; R=(16,34)[k-4]; x,y=44+R*math.cos(a),58+R*math.sin(a)*.9
                d.ellipse((x-r,y-r,x+r,y+r),fill=(240,226,240) if i%2 else (206,190,220))
            p=c.load()
            if k==5:
                for y in range(GH):
                    for x in range(GW):
                        if (x+y)%2: p[x,y]=(0,0,0,0)
        im.paste(c,(0,GH*k))
    return im
NW,NH=118,34
NOTES=[("Go team, go!","Ganbare!!"),("Extra! Extra!","Here's the news."),("Yay! Story time!","Sit close, now."),("Turn it up!","La la la~"),("Whatever you do,","don't look back."),("Next episode?","Ikuzo! Let's go!")]
def notes():
    im=Image.new("RGBA",(NW,NH*len(NOTES)))
    for i,(a,b) in enumerate(NOTES): c=Image.new("RGBA",(NW,NH)); frame(c,NW,NH,True); txt(c,13,5,a); txt(c,13,17,b); im.paste(c,(0,NH*i))
    return im
notes().save(sys.argv[1]+"/notes.png",optimize=True)
def curtain():   # one half of the striped theatre curtain
    im=Image.new("RGB",(160,133)); p=im.load(); cs=[(30,26,40),(200,44,52),(38,98,72)]
    for x in range(160):
        c=cs[(x//16)%3]; f=(x%16)/16; k=.0 if .25<f<.6 else .22 if f<.85 else .5
        for y in range(133):
            q=min(.8,k+(.18 if bayer[y%4][x%4]<8 and (x+y//22)%8==0 else 0)+(.35 if y>129 else 0)); p[x,y]=lerp(c,INK,q)
        if .3<f<.4:
            for y in range(0,133): p[x,y]=lerp(c,(255,255,255),.14)
    return im
curtain().quantize(64,dither=Image.Dither.NONE).save(sys.argv[1]+"/curtain.png",optimize=True)
o=sys.argv[1]
s=stage(); s.quantize(128,dither=Image.Dither.NONE).save(o+"/stage.png",optimize=True)
c,b,g=cast(),bubbles(),cameo()
for n,i in(("cast",c),("bubbles",b),("cameo",g)): i.save(f"{o}/{n}.png",optimize=True)
if len(sys.argv)>2:
    a=s.convert("RGBA"); a.alpha_composite(c.crop((0,CH*1,CW,CH*2)),(61,76)); a.alpha_composite(b.crop((0,BH*4,BW,BH*5)),(130,48)); a.resize((1280,720),0).save(sys.argv[2]+"/stage.png")
    x=Image.new("RGB",(CW*6+GW2*2,GH*2),(90,110,130))
    for i in range(6):
        for m in(0,1): q=c.crop((0,CH*(i*2+m),CW,CH*(i*2+m+1))); x.paste(q,(CW*i,m*CH),q)
    for i,k in enumerate((1,6,8,11)): q=g.crop((0,GH*k,GW2,GH*(k+1))); x.paste(q,(CW*6+GW2*(i%2),GH*(i//2)),q)
    x.resize((x.width*2,x.height*2),0).save(sys.argv[2]+"/cast.png")
