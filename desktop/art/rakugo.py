import sys; from people import *
OUT,SPP,RW=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); BOW=False
GREEN=noise(mat("kgreen",(.03,.12,.07),.85,Sheen_Weight=.4),(.022,.085,.052),(.034,.118,.072),ns=150,detail=3,bump=.2); GREY=noise(mat("kgrey",(.2,.22,.2),.9,Sheen_Weight=.3),(.115,.125,.110),(.17,.18,.16),ns=150,detail=3,bump=.2); CUSH=noise(mat("cush",(.3,.02,.05),.7,Sheen_Weight=.6),(.30,.020,.035),(.42,.035,.05),ns=90,bump=.2); GOLDL=noise(mat("leaf",(.7,.5,.2),.42,Metallic=.55),(.50,.34,.12),(.72,.52,.20),(1,1,1),ns=5,bump=.02); FAN=mat("fan",(.85,.82,.72),.8); LAMP=mat("lamp",(.9,.75,.5),.8,Emission_Color=(1,.58,.24,1),Emission_Strength=3.2); CLOTH=GREY; MASKW=mat("maskw",(.86,.84,.78),.35,Coat_Weight=.3); MRED=mat("maskr",(.60,.03,.02),.35)
# stage of planks, a gold folding screen, paper lamps
for k in range(16): box(-1.6+k*.2,-1.402+k*.2,-.55,1.05,.28,.33,WOOD,.004)
box(-1.62,1.62,-.57,-.55,.02,.335,WOOD,.004); box(-1.64,1.64,-.60,-.54,.325,.345,WOOD,.004)
for k in range(6):
    x0=-.93+k*.31; y=.72+(0 if k%2 else .07); y2=.72+(.07 if k%2 else 0); add("fold",[(x0,y2,.33),(x0+.31,y,.33),(x0+.31,y,1.36),(x0,y2,1.36)],[(0,1,2,3)],GOLDL)
    for z in(.335,1.355): rod([(x0,y2-.006,z),(x0+.31,y-.006,z)],.010,BLACK)
    rod([(x0,y2-.008,.33),(x0,y2-.008,1.365)],.007,BLACK)
rod([(.93,.72,.33),(.93,.72,1.365)],.007,BLACK)
PINE=noise(mat("pine",(.03,.12,.05),.8),(.02,.085,.035),(.05,.17,.07),ns=40); TR=mat("trunk",(.10,.05,.025),.8)
rod([(.60,.69,.34),(.55,.69,.62),(.66,.69,.86),(.58,.69,1.06)],[.020,.017,.013,.008],TR,None,10); rod([(.60,.69,.72),(.74,.69,.80),(.84,.69,.80)],[.010,.008,.004],TR,None,8); rod([(.64,.69,.90),(.50,.69,.98),(.44,.69,.97)],[.009,.007,.004],TR,None,8)
for x,z,r in((.58,1.10,.13),(.80,.83,.11),(.45,1.0,.09),(.68,.96,.10)): 
    for d in(-.45,0,.45): ball((x+d*r,.70,z+.012*(1-abs(d))),(r*.62,.010,r*.24),PINE,sub=4,bumpy=.15,seed=x+d)
for x in(-1.16,1.16):
    o=box(x-.085,x+.085,.20,.37,.38,.86,LAMP,.004)
    for dx in(-.088,.088):
        for yy in(.197,.373): box(x+dx-.006,x+dx+.006,yy-.006,yy+.006,.33,.89,BLACK,.001)
    for z in(.38,.62,.86): box(x-.092,x+.092,.191,.199,z-.005,z+.005,BLACK,0)
b=box(-.33,.33,-.16,.38,.335,.405,CUSH,.034); b.modifiers["b"].segments=8
# kneeling: the lap under the kimono
ball((0,.06,.475),(.245,.215,.105),GREY,sub=5,bumpy=.03); ball((-.105,-.10,.465),(.115,.135,.082),GREY,sub=5,bumpy=.03); ball((.105,-.10,.465),(.115,.135,.082),GREY,sub=5,bumpy=.03)
hip=empty((0,.10,.50)); chest=empty((0,0,.05),hip); neck=empty((0,-.012,.372),chest); H=empty((0,-.010,.135),neck); chest.rotation_euler=(.07,0,-.05); neck.rotation_euler=(-.02,.10,.20)
ball((0,0,.16),(.186,.135,.225),GREY,parent=chest,bumpy=.03); ball((0,.005,.280),(.172,.105,.095),GREY,parent=chest,bumpy=.03,seed=3)
# crossed collar: one side runs under the other
rod([(.072,-.020,.378),(.064,-.085,.325),(.034,-.124,.255),(.004,-.137,.205)],[.014,.017,.017,.014],WHITE,chest,8)
rod([(-.072,-.020,.378),(-.064,-.087,.325),(-.034,-.130,.255),(.010,-.147,.185),(.050,-.140,.088)],[.014,.018,.018,.018,.016],WHITE,chest,8)
rod([(.178*math.cos(a),.128*math.sin(a)-.004,.060) for a in [math.tau*k/60 for k in range(61)]],.018,BLACK,chest)
for s in(-1,1): rod([(s*.100,.03,.372),(s*.108,-.085,.315),(s*.086,-.140,.20),(s*.090,-.150,.06),(s*.120,-.165,-.05)],[.020,.024,.024,.024,.022],GREEN,chest,10)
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

ha=Vector((.150,-.235,.245)); el=Vector((.235,-.060,.120)); mid=el.lerp(ha,.42); sleeve((.140,.004,.275),el,mid,GREEN,chest); d=(ha-mid).normalized(); rod([tuple(mid),tuple(ha+d*.012)],[.031,.026],SKIN,chest); hand(ha,d,-1,.3)
ha=Vector((-.100,-.190,-.005)); el=Vector((-.225,-.030,.110)); mid=el.lerp(ha,.42); sleeve((-.140,.004,.275),el,mid,GREEN,chest); d=(ha-mid).normalized(); rod([tuple(mid),tuple(ha+d*.012)],[.031,.026],SKIN,chest); hand(ha,d,1,.5)
# the storyteller's fan, folded open
fv=empty((.155,-.262,.262),chest); fv.rotation_euler=(.15,.35,.1); nn=14; a0=math.radians(52); V=[];F=[]
for k in range(nn*2+1):
    a=-a0+2*a0*k/(nn*2); dy=.003 if k%2 else -.003
    for r in(.055,.155): V.append((r*math.sin(a),dy,r*math.cos(a)))
for k in range(nn*2): F.append((k*2,k*2+2,k*2+3,k*2+1))
o=add("fan",V,F,FAN); o.parent=fv
for k in range(0,nn*2+1,4): a=-a0+2*a0*k/(nn*2); rod([(0,.003,0),(.15*math.sin(a),.004,.15*math.cos(a))],[.002,.0014],LIGHTW,fv)
# the fox mask, worn on the side of his head
mk=empty((-.098,-.055,.088),H); mk.rotation_euler=(-.35,-.18,-.75); mk.scale=(.80,)*3
_m=ball((0,0,0),(.066,.030,.072),MASKW,parent=mk,sub=6)
for q in _m.data.vertices:
    u=max(0,-q.co.z/.072); q.co.x*=1-.62*u**1.1; w=max(0,1-((q.co.x/.026)**2+((q.co.z+.038)/.036)**2)); q.co.y-=.030*w if q.co.y<0 else 0
for s in(-1,1):
    rod([(s*.040,0,.045),(s*.054,-.002,.082),(s*.058,0,.112)],[.021,.014,.0015],MASKW,mk,8); rod([(s*.041,-.015,.056),(s*.053,-.010,.082),(s*.057,-.003,.102)],[.010,.007,.001],MRED,mk,8)
    rod([(s*.014,-.030,.006),(s*.029,-.029,.015),(s*.045,-.022,.026)],[.0012,.0040,.0008],DARK,mk,8); rod([(s*.018,-.0295,.030),(s*.032,-.026,.038)],[.003,.001],MRED,mk,4)
    for k in range(2): rod([(s*.020,-.036,-.026-.010*k),(s*.038,-.022,-.018-.012*k)],[.0018,.0006],MRED,mk)
ball((0,-.056,-.050),(.007,.005,.005),DARK,parent=mk,sub=4); ball((0,-.030,.046),(.006,.004,.013),MRED,parent=mk,sub=4)
c=bpy.data.cameras.new("c"); c.lens=50; c.sensor_width=36; o=bpy.data.objects.new("c",c); o.location=(0,-3.6,.98); o.rotation_euler=(math.radians(89),0,0); c.shift_y=-.01; sc.collection.objects.link(o); sc.camera=o
area((-1.3,-1.9,2.5),(0,0,.8),.7,46,(1,.80,.55)); area((1.16,.0,.7),(0,-.1,.8),.3,5,(1,.55,.22)); area((-1.16,.0,.7),(0,-.1,.8),.3,5,(1,.55,.22)); area((1.9,-1.6,2.2),(.2,.2,.7),1.2,10,(.55,.80,1)); area((0,2.2,2.4),(0,.4,1),1.5,16,(.5,.85,.8))
setup(SPP,RW,RW*10//16,.07,.35); sc.render.film_transparent=True; shoot(OUT)
