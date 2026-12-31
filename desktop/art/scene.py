"""Yume's start and loading screen: an original maiko, painted with smooth curves in a soft anime manner.
usage: python scene.py assets [preview dir]"""
import sys, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
W,H,Z=1600,900,2
SERIF="/usr/share/fonts/opentype/noto/NotoSerifCJK-Black.ttc"
K,OX,OY=.98,20,8        # size and place of the figure, which is designed in a 1000 x 1000 square
def cat(P,closed=True,n=16):
    out=[]; m=len(P)
    for i in range(m if closed else m-1):
        p0,p1,p2,p3=(P[(i-1)%m],P[i],P[(i+1)%m],P[(i+2)%m]) if closed else (P[max(i-1,0)],P[i],P[i+1],P[min(i+2,m-1)])
        for k in range(n):
            t=k/n; out.append(tuple(.5*((2*p1[a])+(-p0[a]+p2[a])*t+(2*p0[a]-5*p1[a]+4*p2[a]-p3[a])*t*t+(-p0[a]+3*p1[a]-3*p2[a]+p3[a])*t**3) for a in(0,1)))
    if not closed: out.append(tuple(P[-1]))
    return out
S=lambda pts:[((x*K+OX)*Z,(y*K+OY)*Z) for x,y in pts]
def mask(pts,smooth=True,blur=0):
    m=Image.new("L",(W*Z,H*Z)); ImageDraw.Draw(m).polygon(S(cat(pts) if smooth else pts),fill=255); return m.filter(ImageFilter.GaussianBlur(blur*Z)) if blur else m
class Art:
    def __init__(s,im): s.im=im
    def put(s,m,c,clip=None,a=1.0):
        if clip is not None: m=ImageChops.multiply(m,clip)
        if a<1: m=m.point(lambda v:int(v*a))
        s.im.paste(c,(0,0,W*Z,H*Z),m)
    def fill(s,pts,c,clip=None,blur=0,a=1.0,smooth=True): m=mask(pts,smooth,blur); s.put(m,c,clip,a); return m
    def grad(s,m,c0,c1,y0,y1,clip=None):
        y=np.clip((np.arange(H*Z)/Z-(y0*K+OY))/((y1-y0)*K),0,1)[:,None,None]; a=(np.array(c0)*(1-y)+np.array(c1)*y).astype(np.uint8); s.im.paste(Image.fromarray(np.repeat(a,W*Z,1)),(0,0),ImageChops.multiply(m,clip) if clip else m)
    def line(s,pts,w,c,clip=None,a0=.15,a1=.15,alpha=1.0,smooth=True):   # brush stroke, thinner at the ends
        m=Image.new("L",(W*Z,H*Z)); d=ImageDraw.Draw(m); q=S(cat(pts,False,24) if smooth else pts); n=len(q)
        for i in range(n-1):
            u=i/max(1,n-2); t=min(1,(u+1e-6)/.3); e=min(1,(1-u+1e-6)/.3); r=w*K*Z/2*min(a0+(1-a0)*t,a1+(1-a1)*e); (x,y),(X,Y)=q[i],q[i+1]; L=max(1,int(math.hypot(X-x,Y-y)/2))
            for k in range(L): a=x+(X-x)*k/L; b=y+(Y-y)*k/L; d.ellipse((a-r,b-r,a+r,b+r),fill=255)
        s.put(m,c,clip,alpha)
    def oval(s,x,y,rx,ry,c,clip=None,blur=0,a=1.0,rot=0):
        P=[(x+rx*math.cos(t)*math.cos(rot)-ry*math.sin(t)*math.sin(rot),y+rx*math.cos(t)*math.sin(rot)+ry*math.sin(t)*math.cos(rot)) for t in np.linspace(0,6.283,40)[:-1]]; s.put(mask(P,False,blur),c,clip,a)

SKIN=(255,232,216); SKSH=(244,196,180); SKSH2=(228,164,152); LINE=(92,46,48); DARK=(44,26,34)
HAIR=(52,36,44); HAIRD=(30,20,30); HAIRL=(112,82,88); HAIRL2=(176,138,136)
RED=(200,44,58); REDD=(150,26,48); REDL=(232,92,92); CREAM=(255,247,234); CRSH=(226,206,204); GOLD=(238,190,96); GOLDD=(190,134,56)

def blossom(p,x,y,r,c,c2,rot=0,line=True,clip=None):
    for k in range(5):
        a=k/5*6.283-1.57+rot; q=[(x+math.cos(a+da)*r*rr,y+math.sin(a+da)*r*rr) for da,rr in((-.10,.12),(-.52,.62),(-.40,.98),(-.12,1.06),(0,.94),(.12,1.06),(.40,.98),(.52,.62),(.10,.12))]
        if line: p.fill([(x+(u-x)*1.05+0,y+(v-y)*1.05) for u,v in q],LINE,clip,a=.75)
        p.fill(q,c,clip); p.fill([(x+(u-x)*.55,y+(v-y)*.55) for u,v in q],c2,clip,blur=r*.10,a=.8)
    for k in range(7): a=k/7*6.283+rot; p.oval(x+math.cos(a)*r*.30,y+math.sin(a)*r*.30,r*.05,r*.05,GOLD,clip)
    p.oval(x,y,r*.13,r*.13,(250,214,120),clip)

FACE=[(352,214),(330,290),(328,345),(320,392),(325,446),(346,496),(384,538),(422,557),(462,549),(522,514),(572,462),(598,396),(606,310),(590,230),(470,170)]
def figure(im,blink):
    p=Art(im)
    # ---- hair behind
    p.fill([(520,80),(560,20),(640,0),(716,30),(744,100),(716,166),(640,190),(560,160)],HAIR); p.fill([(600,30),(660,20),(716,60),(720,120),(680,90)],HAIRL,mask([(520,80),(560,20),(640,0),(716,30),(744,100),(716,166),(640,190),(560,160)]),blur=12,a=.7)
    for q in([(560,130),(600,60),(680,40)],[(590,160),(650,100),(730,90)]): p.line(q,4,HAIRD)
    p.fill([(556,150),(610,176),(676,176),(724,150),(716,172),(660,200),(596,196),(550,172)],RED); p.fill([(556,150),(610,176),(676,176),(724,150),(720,160),(660,186),(596,184),(552,162)],REDL,a=.6)
    BACK=[(330,250),(330,160),(400,90),(500,62),(610,84),(694,150),(730,250),(724,360),(684,446),(624,492),(570,470),(560,300)]
    p.fill(BACK,HAIRD)
    # ---- neck
    NECK=[(470,520),(478,580),(470,622),(430,664),(470,760),(560,760),(650,640),(608,600),(596,540),(594,440),(520,470)]
    p.fill(NECK,LINE); p.fill([(473,520),(481,580),(474,624),(436,664),(472,756),(558,756),(642,640),(604,602),(592,540),(590,440),(520,470)],SKIN); nm=mask(NECK)
    p.fill([(440,540),(478,572),(530,560),(580,510),(610,430),(620,560),(560,596),(500,612),(476,600)],SKSH,nm,blur=3); p.fill([(470,556),(520,540),(576,486),(600,440),(604,500),(560,552),(500,584),(474,580)],SKSH2,nm,blur=4,a=.75); p.line([(520,650),(500,690),(490,720)],3,SKSH2,nm); p.line([(556,640),(590,650),(620,644)],3,SKSH2,nm)
    # ---- kimono
    BODY=[(440,640),(380,668),(290,706),(214,768),(170,860),(140,1010),(900,1010),(868,880),(818,780),(740,706),(660,660),(620,628),(560,760),(490,760)]
    p.fill([(x+(x-520)*.006,y-3) for x,y in BODY],LINE); bm=p.fill(BODY,RED); p.grad(bm,(214,54,66),(168,30,54),640,1000)
    p.fill([(300,712),(330,800),(322,1010),(240,1010),(262,880),(270,780)],REDD,bm,blur=7,a=.65); p.fill([(750,712),(716,830),(730,1010),(820,1010),(796,880),(780,780)],REDD,bm,blur=7,a=.65); p.fill([(250,760),(300,722),(360,694),(330,730),(270,784),(232,850)],REDL,bm,blur=9,a=.55); p.fill([(690,686),(760,730),(810,790),(780,776),(720,730)],REDL,bm,blur=9,a=.5)
    r=random.Random(12)
    for x,y,s in((236,842,44),(300,930,38),(372,770,34),(204,958,34),(770,830,46),(838,930,40),(712,900,34),(684,760,30),(330,850,20),(794,752,22),(270,770,18),(742,976,26),(388,880,24)): blossom(p,x,y,s,(255,214,214),(246,150,164),r.random()*2,False,bm)
    for x,y in((280,820),(260,900),(344,800),(350,900),(730,800),(800,880),(760,900),(690,840),(228,900),(840,860)): p.fill([(x-9,y),(x,y-6),(x+10,y),(x,y+7)],(255,226,220),bm,a=.9)
    for q in([(312,730),(334,820),(322,930),(328,1008)],[(742,728),(714,840),(726,930),(716,1008)]): p.line(q,4.5,(110,18,40),bm)
    # collars: white under-collar, patterned collar, then the kimono edge; her left side lies on top
    p.fill([(452,628),(424,650),(420,690),(452,756),(500,836),(540,800),(492,738),(462,682)],CREAM); p.line([(452,628),(462,682),(492,738),(540,800)],3,LINE); 
    p.fill([(430,646),(398,664),(400,712),(436,786),(488,872),(524,836),(470,756),(436,694)],(250,196,190)); p.line([(430,646),(436,694),(470,756),(524,836)],2.6,LINE); 
    p.fill([(402,662),(368,676),(372,728),(412,812),(474,914),(512,872),(446,780),(408,710)],REDD); p.line([(402,662),(408,710),(446,780),(512,872)],3,LINE); p.line([(368,676),(372,728),(412,812),(474,914)],3.4,(96,14,36))
    p.fill([(612,612),(640,634),(632,690),(580,780),(500,872),(462,836),(530,760),(588,680)],CREAM); p.fill([(630,650),(628,694),(580,776),(502,866),(488,856),(560,770),(612,690)],CRSH,blur=3,a=.8); p.line([(612,612),(588,680),(530,760),(462,836)],3,LINE)
    p.fill([(640,632),(670,650),(660,712),(602,810),(516,916),(480,872),(560,780),(620,694)],(250,196,190)); p.line([(640,632),(620,694),(560,780),(480,872)],2.6,LINE)
    for k in range(9): u=k/8; x=648-140*u+math.sin(u*3)*16; y=668+226*u; p.oval(x,y,6,6,(226,110,120)); p.oval(x,y,2.6,2.6,CREAM)
    p.fill([(668,648),(704,664),(694,730),(634,842),(540,966),(498,914),(588,804),(648,712)],(206,48,62)); p.fill([(700,680),(690,734),(634,838),(542,960),(528,944),(612,830),(672,728)],REDD,blur=4,a=.7); p.line([(668,648),(648,712),(588,804),(498,914)],3,LINE); p.line([(704,664),(694,730),(634,842),(540,966)],3.4,(96,14,36))
    # obi
    OBI=[(262,936),(400,928),(560,932),(780,936),(790,1010),(254,1010)]; om=mask(OBI,False); p.fill([(258,930),(400,922),(560,926),(784,930),(794,1010),(250,1010)],LINE,smooth=False); p.grad(om,(244,204,118),(216,160,76),930,1010)
    for x in range(280,790,64): blossom(p,x,972,24,(222,96,92),(200,56,66),x,False,om)
    # ---- face
    p.fill([(x+(x-460)*.008,y+(y-380)*.008) for x,y in FACE],LINE); fm=p.fill(FACE,SKIN)
    p.fill([(612,250),(600,390),(572,464),(516,520),(462,556),(500,520),(546,460),(566,380),(560,280)],SKSH,fm,blur=7,a=.75)
    p.fill([(330,250),(330,330),(360,322),(400,300),(440,304),(480,330),(530,340),(566,380),(600,420),(612,300),(560,200),(420,180)],SKSH,fm,blur=5,a=.95)
    p.oval(352,446,28,17,(250,150,146),fm,blur=11,a=.75); p.oval(508,450,42,20,(250,150,146),fm,blur=13,a=.75)
    for x in(496,508,520): p.line([(x+4,442),(x-3,454)],2,(236,124,124),fm,alpha=.6,smooth=False)
    # nose, mouth
    p.fill([(380,436),(373,452),(381,461),(391,455)],SKSH,fm,blur=4,a=.7); p.line([(371,449),(370,455),(375,459)],2.6,(206,122,110),a0=.2); p.oval(380,442,2.6,5,(255,250,244),blur=1.5,a=.9)
    p.fill([(380,497),(390,494.5),(398,496.5),(408,494.5),(424,498),(412,506),(398,508),(387,504)],(224,92,94)); p.line([(373,493),(385,498),(399,500),(415,498),(432,491)],2.8,(164,52,62),a0=.1,a1=.1); p.oval(401,504,6,1.6,(255,196,190),blur=1,a=.9); p.line([(391,519),(400,521.5),(409,519)],2,SKSH2,alpha=.8)
    # brows
    p.line([(334,350),(350,339),(374,341)],6.5,(92,62,64),a0=.35); p.line([(448,340),(488,326),(538,342)],7.5,(92,62,64),a0=.5)
    eyes=(dict(o=[(338,404),(342,382),(360,370),(382,376),(392,396),(386,414),(364,421),(346,417)],c=(368,396),r=(19,24),lash=[(337,404),(341,383),(360,368),(383,373),(393,390)],wing=[(340,388),(331,386)],low=[(346,419),(364,424),(384,417)],crease=[(340,369),(360,359),(382,364)]),
          dict(o=[(446,404),(454,381),(484,366),(518,372),(538,396),(524,414),(490,422),(460,417)],c=(494,394),r=(26,27),lash=[(442,408),(453,381),(484,364),(518,368),(542,388)],wing=[(530,376),(553,377)],low=[(464,420),(492,426),(526,415)],crease=[(454,364),(486,350),(522,356)]))
    for e in eyes:
        if blink:
            x0,x1=e["o"][0][0],e["o"][4][0]; m=(x0+x1)/2; p.line([(x0-4,402),(m-6,415),(m+10,415),(x1+8,400)],6.5,DARK,a0=.3,a1=.4); p.line([(m-6,416),(m-9,424)],3,DARK,smooth=False); p.line([(m+12,415),(m+13,423)],3,DARK,smooth=False); p.line([(x0,388),(m,398),(x1,387)],2.4,SKSH2); continue
        em=p.fill(e["o"],(255,253,250)); cx,cy=e["c"]; rx,ry=e["r"]
        p.oval(cx,cy,rx,ry,(58,30,30),em); p.oval(cx,cy+2,rx-2.5,ry-3,(112,62,44),em); p.oval(cx,cy+11,rx*.72,ry*.48,(196,126,80),em,blur=3); p.oval(cx,cy-1,rx*.42,ry*.44,(34,16,22),em); p.fill([(cx-40,cy-40),(cx+44,cy-40),(cx+44,cy-12),(cx,cy-15),(cx-40,cy-10)],(60,34,44),em,blur=4,a=.62)
        p.oval(cx-rx*.36,cy-ry*.38,rx*.30,ry*.25,(255,255,255),em); p.oval(cx+rx*.40,cy+ry*.44,rx*.15,ry*.12,(255,240,226),em,a=.95)
        p.line(e["lash"],7.6,DARK,a0=.3,a1=.55); p.line(e["wing"],4.4,DARK,a0=1,a1=.1,smooth=False); p.line(e["low"],2.6,(150,84,80)); p.line(e["crease"],2.6,(186,116,106))
    p.line([(536,400),(548,394),(557,385)],3.2,(222,84,84),a0=.1,a1=.1,alpha=.7)
    # ---- hair in front: soft side-swept fringe and full sides
    FR=[(438,176),(400,186),(362,222),(338,280),(326,350),(316,330),(306,262),(318,176),(372,106),(458,66),(560,64),(652,104),(712,184),(730,280),(716,380),(676,452),(622,488),(596,470),(604,420),(596,370),(570,318),(540,282),(520,300),(486,262),(462,216)]
    p.fill([(x+(x-520)*.007,y+(y-270)*.007) for x,y in FR],HAIRD); hm=p.fill(FR,HAIR)
    LEFT=[(452,170),(420,210),(398,262),(368,308),(334,338),(340,300),(318,346),(314,270),(340,200),(400,160)]; RIGHT=[(440,168),(470,232),(506,292),(560,326),(590,366),(606,424),(616,360),(600,280),(560,210),(500,164)]
    BANGS=[[(430,170),(396,220),(372,272),(362,322),(384,298),(410,262),(440,220)],[(436,170),(410,236),(396,290),(398,336),(420,300),(438,254),(450,206)],[(442,170),(430,240),(430,292),(444,328),(458,290),(462,240),(458,196)],[(446,168),(462,238),(480,288),(510,322),(508,286),(496,240),(474,196)],[(450,166),(492,236),(524,284),(562,316),(556,280),(530,236),(492,192)]]
    shade=Image.new("L",(W*Z,H*Z))
    for q in BANGS: shade=ImageChops.lighter(shade,mask([(x+7,y+11) for x,y in q],blur=4))
    p.put(shade,SKSH,fm,.9)
    for q in BANGS: p.fill([(x+(x-440)*.012,y+(y-170)*.010) for x,y in q],HAIRD); p.fill(q,HAIR)
    for q in BANGS: p.line([q[0],((q[1][0]+q[5][0])/2,(q[1][1]+q[5][1])/2),((q[2][0]+q[4][0])/2,(q[2][1]+q[4][1])/2)],2.2,HAIRL,alpha=.7)
    for q in(LEFT,RIGHT): p.fill(q,HAIR)
    p.line([(452,172),(420,212),(398,264),(368,310),(334,340)],3.4,HAIRD); p.line([(446,176),(470,234),(506,294),(560,328),(592,368),(606,426)],3.4,HAIRD)
    hm=ImageChops.lighter(hm,ImageChops.lighter(mask(LEFT),mask(RIGHT)))
    p.fill([(330,214),(380,150),(460,114),(560,112),(640,150),(690,220),(672,226),(620,176),(550,146),(462,146),(392,180),(346,232)],HAIRL,hm,blur=10,a=.85); p.fill([(372,176),(440,136),(520,126),(590,140),(520,140),(446,152),(386,188)],HAIRL2,hm,blur=6,a=.75); p.fill([(690,280),(700,360),(664,430),(630,460),(660,390),(676,320)],HAIRL,hm,blur=10,a=.6)
    for q in([(444,170),(400,150),(340,200),(316,280)],[(450,168),(430,120),(470,72)],[(456,168),(500,116),(570,80)],[(462,170),(560,140),(650,150)],[(470,176),(590,190),(690,240)],[(480,190),(600,240),(704,320)],[(520,230),(620,300),(690,400)],[(560,280),(630,360),(660,450)],[(430,186),(388,240),(350,310)],[(470,200),(520,262),(574,300)]): p.line(q,2.6,HAIRD,hm,alpha=.8)
    for q in([(420,160),(360,190),(326,260)],[(520,150),(610,170),(690,260)],[(540,220),(640,300),(690,380)]): p.line(q,2.2,HAIRL2,hm,alpha=.55)
    p.line([(332,330),(326,384),(334,424)],4,HAIR,a1=.05); p.line([(604,420),(600,470),(588,510)],5,HAIR,a1=.05)
    # ---- ornaments: gold comb, hairpin with silver strips, blossoms and hanging petals
    p.fill([(470,60),(520,40),(580,46),(630,76),(626,92),(576,68),(520,62),(476,78)],GOLDD); p.fill([(472,58),(520,38),(580,44),(630,74),(628,84),(578,60),(520,54),(474,70)],GOLD)
    p.line([(352,150),(296,112)],6,GOLDD,a0=1,a1=.6,smooth=False); p.line([(352,148),(296,110)],3,GOLD,a0=1,a1=.6,smooth=False)
    p.fill([(286,116),(300,92),(338,116),(330,138)],GOLD,smooth=False)
    for k in range(7): x=290+k*6.4; y=117+k*3.4; p.fill([(x,y),(x+4.6,y+2),(x+3.6,y+46),(x-1,y+46)],(218,226,238),smooth=False); p.line([(x+4.6,y+3),(x+3.4,y+46)],1.6,(136,146,170),smooth=False)
    for i in range(4):
        for j in range(9):
            x=636+i*20+math.sin(j*.5+i)*2; y=318+j*19+i*7; c=((250,170,184),(255,232,234),(226,84,104))[(i+j)%3]; q=[(x-7,y),(x,y-9),(x+7,y),(x,y+10)]; p.fill([(x+(u-x)*1.22,y+(v-y)*1.2) for u,v in q],LINE,smooth=False,a=.7); p.fill(q,c,smooth=False)
    for x,y,s,c,c2 in((620,236,44,(255,226,226),(246,160,172)),(700,232,40,(240,112,122),(206,54,74)),(664,286,42,(255,240,238),(250,186,192)),(608,300,28,(240,112,122),(206,54,74)),(662,190,34,(246,150,160),(222,80,100)),(722,290,26,(255,226,226),(246,160,172))): blossom(p,x,y,s,c,c2,x*.1)
    return p.im

def backdrop():
    y=np.linspace(0,1,H*Z)[:,None]; a=np.zeros((H*Z,3)); st=[(0,(24,22,62)),(.42,(74,46,110)),(.74,(186,92,122)),(1,(252,176,142))]
    for (p0,c0),(p1,c1) in zip(st,st[1:]): m=(y[:,0]>=p0)&(y[:,0]<=p1); t=((y[:,0]-p0)/(p1-p0))[m][:,None]; a[m]=np.array(c0)*(1-t)+np.array(c1)*t
    im=Image.fromarray(np.repeat(a[:,None,:],W*Z,1).astype(np.uint8)); d=ImageDraw.Draw(im)
    def soft(cx,cy,r,c,b,al):
        m=Image.new("L",(W*Z//4,H*Z//4)); ImageDraw.Draw(m).ellipse([v*Z/4 for v in(cx-r,cy-r,cx+r,cy+r)],fill=int(255*al)); im.paste(c,(0,0,W*Z,H*Z),m.filter(ImageFilter.GaussianBlur(b*Z/4)).resize((W*Z,H*Z),Image.BICUBIC))
    soft(520,330,400,(255,190,170),46,.22); m=Image.new("L",(W*Z,H*Z)); ImageDraw.Draw(m).ellipse([v*Z for v in(520-330,330-330,520+330,330+330)],fill=255); im.paste((255,238,214),(0,0,W*Z,H*Z),m.filter(ImageFilter.GaussianBlur(1.5*Z))); 
    r=random.Random(3)
    for _ in range(90): x,y=r.randrange(W),r.randrange(int(H*.5)); q=r.choice((.8,1,1.6)); d.ellipse([v*Z for v in(x-q,y-q,x+q,y+q)],fill=(230,220,250)) if math.hypot(x-520,y-330)>345 else None
    return im
def lettering(im):
    big=im.resize((W,H),Image.LANCZOS); d=ImageDraw.Draw(big)
    f=ImageFont.truetype(SERIF,178); w=0; sp=14; ws=[d.textlength(c,font=f) for c in "YUME"]; tot=sum(ws)+sp*3; x0=1212-tot/2
    m=Image.new("L",(W,H)); md=ImageDraw.Draw(m); x=x0
    for c,q in zip("YUME",ws): md.text((x,120),c,font=f,fill=255); x+=q+sp
    sh=ImageChops.offset(m,0,7).filter(ImageFilter.GaussianBlur(9)).point(lambda v:int(v*.65)); big.paste((30,14,44),(0,0,W,H),sh)
    y=np.clip((np.arange(H)-165)/150,0,1)[:,None,None]; g=(np.array((255,252,240))*(1-y)+np.array((255,204,150))*y).astype(np.uint8); big.paste(Image.fromarray(np.repeat(g,W,1)),(0,0),m)
    d=ImageDraw.Draw(big); d.line((980,392,1150,392),fill=(255,226,196),width=2); d.line((1274,392,1444,392),fill=(255,226,196),width=2); d.text((1212,388),"夢",font=ImageFont.truetype(SERIF,84),fill=(255,240,222),anchor="mm"); return big
def bursts(out,n=16,R=90):   # small fireworks that open and fade; the player shows them in three places
    sh=Image.new("RGBA",(2*R,2*R*n))
    for f in range(n):
        t=f/n; q=4; m=Image.new("L",(2*R*q,2*R*q)); d=ImageDraw.Draw(m)
        if t<.8:
            u=t/.8; e=1-(1-u)**2.4; fade=1-max(0,u-.45)/.55
            for ring,(k,g) in enumerate(((26,1),(18,.66),(10,.36))):
                for i in range(k):
                    a=i/k*6.283+ring*.2; r=R*.92*e*g; x=R+math.cos(a)*r; y=R+math.sin(a)*r+7*u*u; r0=r*(.45+.4*u); d.line([v*q for v in(R+math.cos(a)*r0,R+math.sin(a)*r0+7*u*u,x,y)],fill=int(110*fade),width=q); z=1.9*(1-.4*u); d.ellipse([v*q for v in(x-z,y-z,x+z,y+z)],fill=int(235*fade))
        m=m.filter(ImageFilter.GaussianBlur(1.6)).resize((2*R,2*R),Image.LANCZOS); c=Image.new("RGBA",(2*R,2*R),(255,214,184,0)); c.putalpha(m); sh.paste(c,(0,2*R*f))
    sh.save(out+"/bursts.png",optimize=True)
def menu(out):
    PW,PH,q=680,350,2; sh=Image.new("RGBA",(PW,PH*13)); fo=ImageFont.truetype("/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc",31*q); small=ImageFont.truetype("/usr/share/fonts/opentype/noto/NotoSerifCJK-Bold.ttc",27*q)
    def petal(d,x,y,r,c): 
        for k in range(5): a=k/5*6.283-1.57; d.ellipse([v for v in(x+math.cos(a)*r*.6-r*.5,y+math.sin(a)*r*.6-r*.5,x+math.cos(a)*r*.6+r*.5,y+math.sin(a)*r*.6+r*.5)],fill=c)
        d.ellipse((x-r*.22,y-r*.22,x+r*.22,y+r*.22),fill=(250,206,110,255))
    for n in range(13):
        im=Image.new("RGBA",(PW*q,PH*q)); d=ImageDraw.Draw(im); top=(205 if n<8 else 4)*q
        d.rounded_rectangle((4*q,top,(PW-4)*q,(PH-4)*q),22*q,fill=(34,18,46,205),outline=(255,222,186,150),width=2*q)
        if n<8:
            d.text((40*q,top+22*q),"Now loading"+"."*(n%4),font=small,fill=(255,244,228,255)); d.rounded_rectangle((40*q,top+84*q,(PW-40)*q,top+92*q),4*q,fill=(255,236,214,60)); e=40+(PW-80)*(n+1)/8; d.rounded_rectangle((40*q,top+84*q,e*q,top+92*q),4*q,fill=(236,92,104,255)); petal(d,e*q,top+88*q,13*q,(255,206,214,255))
        else:
            for i,t in enumerate(("Open video","YouTube, IPTV or web link","Channels","Subtitles")):
                y=25+75*i; on=n-9==i
                if on: d.rounded_rectangle((18*q,(y+4)*q,(PW-18)*q,(y+71)*q),16*q,fill=(206,48,68,235)); petal(d,52*q,(y+37)*q,13*q,(255,220,226,255))
                d.text((86*q,(y+37)*q),t,font=fo,fill=(255,250,242,255) if on else (246,224,214,235),anchor="lm")
        sh.paste(im.resize((PW,PH),Image.LANCZOS),(0,PH*n))
    sh.save(out+"/menu.png",optimize=True)
if __name__=="__main__":
    out=sys.argv[1]; base=backdrop(); a=figure(base.copy(),False); open_=lettering(a); shut=lettering(figure(base.copy(),True)); open_.save(out+"/scene.jpg",quality=94,subsampling=0); lettering(base).save(out+"/plain.jpg",quality=92,subsampling=0)
    box=[int(v) for v in(320*K+OX,350*K+OY,570*K+OX,440*K+OY)]; shut.crop(box).save(out+"/blink.png",optimize=True); print("blink at",box)
    if len(sys.argv)>2: open_.save(sys.argv[2]+"/art.png"); shut.save(sys.argv[2]+"/art2.png")
    bursts(out); menu(out)
