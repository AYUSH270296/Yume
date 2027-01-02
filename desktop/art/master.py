import sys; from people import *
OUT,SPP,RW,A,B=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),int(sys.argv[5]); STEP=int(sys.argv[6]) if len(sys.argv)>6 else 1; WHAT=sys.argv[7] if len(sys.argv)>7 else "man"; BOARDS=WHAT=="boards"
if WHAT!="phone": exec(open('stall.py').read())
else:                                       # only a plain counter and the bowl
    box(-1.4,1.8,-.02,.24,.915,.965,WOOD,.008); box(-1.4,1.8,.03,.06,-.3,.915,WOOD,0); _s=open('stall.py').read(); lx,ly,lz=-9,.12,1.4
    exec(_s[_s.index('bx,by,bz='):_s.index('\n',_s.index('bx,by,bz='))].split(';')[0].replace('.485','.395')+'\n'+_s[_s.index('_n=set'):].replace('bx,by,bz=.485,.085,.965','bx,by,bz=.395,.085,.965'))
MX,MY=.20,.42; hip=empty((MX,MY,.86)); chest=empty((0,0,.05),hip); neck=empty((0,-.012,.372),chest); H=empty((0,-.010,.135),neck)
ball((0,0,.16),(.186,.135,.225),CLOTH,parent=chest,bumpy=.03); ball((0,.005,.280),(.172,.105,.095),CLOTH,parent=chest,bumpy=.03,seed=3)
# crossed collar: one side runs under the other
rod([(.072,-.020,.378),(.064,-.085,.325),(.034,-.124,.255),(.004,-.137,.205)],[.014,.017,.017,.014],TRIM,chest,8)
rod([(-.072,-.020,.378),(-.064,-.087,.325),(-.034,-.130,.255),(.010,-.147,.185),(.050,-.140,.088)],[.014,.018,.018,.018,.016],TRIM,chest,8)
rod([(.184*math.cos(a),.134*math.sin(a)-.006,.088+.004*math.sin(3*a)) for a in [math.tau*k/60 for k in range(61)]],.0135,WHITE,chest); ball((0,-.010,.000),(.186,.140,.098),WHITE,parent=chest,bumpy=.015)
# head
rod([(0,0,-.05),(0,0,.05)],.050,SKIN,neck)
ball((0,0,0),(.108,.112,.122),SKIN,parent=H); ball((0,-.022,-.052),(.090,.086,.070),SKIN,parent=H)
for s in(-1,1):
    ball((s*.108,.010,-.010),(.017,.026,.036),SKIN,rot=(0,0,s*.35),parent=H,sub=4); ball((s*.056,-.086,-.030),(.028,.018,.022),BLUSH,parent=H,sub=4)
    ball((s*.092,.030,-.002),(.028,.060,.052),HAIR,parent=H,bumpy=.10,seed=s+5)
    # smiling eyes, bushy brows, laughter lines
    rod([(s*(.046+.026*math.cos(a)),-.101+.010*abs(math.cos(a)),.006+.014*math.sin(a)) for a in [math.pi*k/12 for k in range(13)]],[.0014+.0026*math.sin(math.pi*k/12) for k in range(13)],DARK,H)
    for k in range(7): u=k/6; ball((s*(.022+.056*u),-.106+.022*u*u,.039+.012*math.sin(u*2.6)-.012*u),(.014,.009,.0095-.003*u),HAIR,rot=(0,s*(.25-.7*u),0),parent=H,sub=4,bumpy=.12,seed=k)
    for k in range(3): rod([(s*(.078+.003*k),-.083,.010-.009*k),(s*(.090+.002*k),-.071,.014-.014*k),(s*(.098),-.056,.017-.019*k)],[.0007,.0011,.0005],CREASE,H)
    rod([(s*.026,-.113,-.026),(s*.046,-.103,-.046),(s*.053,-.092,-.070)],[.0008,.0013,.0006],CREASE,H)
    for k in range(6): u=k/5; ball((s*(.008+.050*u),-.119+.022*u,-.050-.012*math.sin(math.pi*min(1,u*1.25))+.016*u**3),(.0145-.003*u,.011,.0115-.0055*u),HAIR,rot=(0,s*(.35-.9*u),0),parent=H,sub=4,bumpy=.12,seed=k+9)
ball((0,-.120,-.022),(.0215,.021,.0185),SKIN,parent=H,sub=4); rod([(0,-.108,.018),(0,-.118,-.014)],[.009,.013],SKIN,H)
rod([(.030*math.cos(a),-.104-.004*math.sin(-a),-.070+.019*math.sin(a)) for a in [math.pi+math.pi*k/10 for k in range(11)]],[.0008+.0034*math.sin(math.pi*k/10) for k in range(11)],CREASE,H)
for k in range(5): ball(((k-2)*.0085,-.094,-.118-.006*(2-abs(k-2))),(.0095,.010,.021),HAIR,parent=H,sub=4,bumpy=.14,seed=k+20)
# the twisted headband, with its knot on the forehead
for ph in(0,math.pi): rod([((.0965+.008*math.cos(i*.9+ph))*math.cos(i/120*math.tau),(.1010+.008*math.cos(i*.9+ph))*math.sin(i/120*math.tau),.076+.008*math.sin(i*.9+ph)+.010*math.sin(i/120*math.tau)) for i in range(121)],.0115,WHITE,H)
KX,KY=.046,-.100
ball((KX,KY,.073),(.016,.013,.016),WHITE,parent=H,sub=4)
for s,a in((-1,.9),(1,.5)): rod([(KX,KY-.004,.075),(KX+s*.022,KY-.010,.075+.024*a),(KX+s*.040,KY-.004,.075+.034*a)],[.008,.013,.005],WHITE,H)

def hand(p,d,s,open_):
    ball(tuple(p+d*.022),(.033,.024,.036),SKIN,parent=chest,sub=4); side=d.cross(Vector((0,0,1))).normalized()
    for k in range(4): b=p+d*.045+side*(.022-.0145*k)*s; e=b+d*(.042-.004*abs(k-1.3))+Vector((0,-.004,-.020+.016*open_)); rod([tuple(b),tuple(b.lerp(e,.6)+Vector((0,0,.004))),tuple(e)],[.0102,.0100,.0080],SKIN,chest,4)
    b=p+d*.016+side*.028*s; rod([tuple(b),tuple(b+d*.026+side*.014*s)],[.0110,.0085],SKIN,chest)
STAND=[((-.222,-.020,.130),(-.100,-.170,.020)),((.222,-.020,.130),(.100,-.170,.020))]; BOWED=[((-.215,-.045,.115),(-.095,-.180,-.020)),((.215,-.045,.115),(.095,-.180,-.020))]; SHOW=((.262,-.075,.165),(.345,-.185,.262))
KEEP=len(DYN)
def pose(t,nod=0):
    bow=ease((t-.45)/.80)*(1-ease((t-1.62)/.95)); late=ease((t-.51)/.82)*(1-ease((t-1.70)/1.0)); g=ease((t-2.15)/.80); br=BR
    hip.location=(MX,MY+.055*bow,.86-.012*bow); chest.rotation_euler=(math.radians(2+37*bow+.35*br),0,math.radians(-3*g)); chest.scale=(1,1+.006*br,1+.004*br); neck.rotation_euler=(math.radians(-3+17*late-.5*br),math.radians(3.5*g),math.radians(11*g))
    if nod: chest.rotation_euler.x+=math.radians(5*nod); neck.rotation_euler.x+=math.radians(17*nod)
    clear(KEEP)
    for i,s in((0,-1),(1,1)):
        el,ha=lerp(STAND[i][0],BOWED[i][0],bow),lerp(STAND[i][1],BOWED[i][1],bow)
        if i: el=el.lerp(Vector(SHOW[0]),g); ha=ha.lerp(Vector(SHOW[1]),g)+Vector((0,-.05*math.sin(math.pi*g),0))
        sh=Vector((s*.140,.004,.275)); mid=el.lerp(ha,.42); sleeve(sh,el,mid,CLOTH,chest); d=(ha-mid).normalized(); rod([tuple(mid-d*.02),tuple(ha+d*.012)],[.031,.026],SKIN,chest); hand(ha,d,-s,g if i else 0)
c=bpy.data.cameras.new("c"); c.lens=50; c.sensor_width=36; CX=.45; c.shift_x=.185; o=bpy.data.objects.new("c",c); o.location=(CX,-3.45,1.5); o.rotation_euler=(math.pi/2,0,0); sc.collection.objects.link(o); sc.camera=o
area((-2.2,-2.0,3.0),(.4,.3,1.2),1.2,70,(1,.94,.80)); area((2.4,-2.2,1.6),(.5,.3,1.2),2.0,24,(.80,1,.78)); area((.4,2.2,2.6),(.4,.3,1.3),1.6,60,(.92,1,.80)); area((lx-.05,-.5,1.38),(.1,.4,1.2),.3,2.2,(1,.35,.15))
setup(SPP,RW,RW*10//16)
if WHAT=="phone":
    r=sc.render; r.resolution_x,r.resolution_y=RW,round(RW*1864/860); c.sensor_fit="HORIZONTAL"; c.lens=128; c.shift_x=0; o.location=(.20,-3.45,1.06); c.shift_y=.02; r.use_border=SPP<30; r.use_crop_to_border=False; r.border_min_x,r.border_max_x,r.border_min_y,r.border_max_y=.20,.93,.40,.715   # PHONEBOX
if WHAT=="phone" and SPP>=30: [setattr(o,"hide_render",True) for o in DYN if o.parent is chest or o.parent is H or o.parent is neck]; shoot(OUT); sys.exit()
if WHAT=="man":                                                       # only the part of the picture where he moves
    r=sc.render; r.use_border=True; r.use_crop_to_border=False; r.border_min_x,r.border_max_x,r.border_min_y,r.border_max_y=.115,.50,.14,.575
if WHAT in("empty","boards"): [setattr(o,"hide_render",True) for o in DYN if o.parent is chest or o.parent is H or o.parent is neck]; shoot(OUT); sys.exit()
BR=0
for f in range(A,B,STEP):
    if f>=300: u=(f-300)/56; pose(3.3,ease(u/.42)*(1-ease((u-.46)/.54)))      # only a nod
    elif f>=200: BR=math.sin(math.radians((f-245)*2)); pose(3.3)      # 200..290: one slow breath, played back and forth
    else: pose(f/60)
    shoot(OUT%f)
