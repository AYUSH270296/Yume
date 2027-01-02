import sys; from people import *
OUT,SPP,RW,A,B=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),int(sys.argv[5]); STEP=int(sys.argv[6]) if len(sys.argv)>6 else 1
OSHI=mat("oshiroi",(.86,.70,.62),.5,Subsurface_Weight=.22,Subsurface_Scale=.02,Subsurface_Radius=(1,.5,.4)); PINK=mat("pink",(.80,.38,.36),.6); LIP=mat("lip",(.55,.015,.03),.25,Coat_Weight=.5); JET=noise(mat("jet",(.012,.010,.012),.28,Coat_Weight=.5,Coat_Roughness=.2),(.006,.005,.007),(.030,.025,.028),(1,1,1),ns=9,bump=.05); GOLD=mat("gold",(.75,.48,.14),.28,Metallic=1); KIM=noise(mat("kim",(.10,.05,.18),.8,Sheen_Weight=.4),(.020,.085,.060),(.035,.120,.082),ns=150,detail=3,bump=.15); RED_=mat("redc",(.50,.025,.03),.7); BROWN=mat("iris",(.05,.018,.008),.15,Coat_Weight=1); EYEW=mat("eyew",(.85,.82,.78),.3); SHINE=glow("shine",(1,1,1),2); LINE=mat("line",(.48,.27,.24),.8); JADE=mat("jade",(.04,.30,.17),.15,Coat_Weight=.6); PET=mat("petal",(.85,.42,.48),.6); SILK=mat("silk",(.72,.55,.20),.45,Sheen_Weight=.4); FAN=mat("fan",(.55,.020,.025),.75); FANG=mat("fang",(.80,.55,.16),.35,Metallic=.7)
hip=empty((0,0,0)); chest=empty((0,0,0),hip); neck=empty((0,0,.40),chest); H=empty((0,-.014,.146),neck)
# body: kimono, white and red inner collars, gold obi
ball((0,0,.15),(.165,.118,.235),KIM,parent=chest); ball((0,.004,.285),(.158,.092,.082),KIM,parent=chest); ball((0,-.040,.335),(.056,.052,.050),OSHI,parent=chest); rod([(0,0,.33),(0,-.004,.47)],[.045,.037],OSHI,chest)
for m,dr,w in((WHITE,.0,.013),(RED_,.007,.014),(KIM,.016,.020)):
    k=1+dr*6
    rod([(.060*k,.030,.395-dr),(.066*k,-.045,.360-dr),(.042*k,-.088-dr*.3,.305-dr),(.006+dr*2.2,-.112-dr*.5,.235)],[w*.8,w,w,w*.8],m,chest,8)
    rod([(-.060*k,.030,.395-dr),(-.066*k,-.045,.360-dr),(-.042*k,-.090-dr*.3,.305-dr),(.004-dr*2.2,-.118-dr*.5,.235),(.05-dr*2,-.122-dr*.3,.16)],[w*.8,w,w,w,w*.8],m,chest,8)
o=lathe([(.164,-.02),(.172,.0),(.172,.125),(.160,.14)],SILK,64); o.scale=(1,.74,1); o.parent=chest; o=lathe([(.1725,.052),(.179,.058),(.179,.070),(.1725,.076)],JADE,64); o.scale=(1,.74,1); o.parent=chest; ball((0,-.136,.064),(.019,.010,.015),GOLD,parent=chest,sub=4)
# head: an oval face
_h=ball((0,0,0),(.097,.100,.120),OSHI,parent=H,sub=6)
for q in _h.data.vertices: u=max(0,-q.co.z/.12)**1.6; q.co.x*=1-.25*u; q.co.y=q.co.y*(1-.16*u)-.011*u; q.co.z-=.007*u
ball((0,-.098,-.018),(.0105,.011,.010),OSHI,parent=H,sub=4)
for s in(-1,1): ball((s*.050,-.079,-.034),(.023,.0095,.0155),PINK,parent=H,sub=4); ball((s*.095,.010,-.012),(.012,.020,.028),OSHI,rot=(0,0,s*.35),parent=H,sub=4)
ball((-.030,-.0865,-.060),(.0024,.0015,.0024),DARK,parent=H,sub=3)
# the great hairdo: front roll, side wings, top knot
ball((0,.022,.052),(.110,.098,.092),JET,parent=H); ball((0,-.030,.100),(.082,.056,.046),JET,rot=(.25,0,0),parent=H)
for s in(-1,1): ball((s*.098,.006,.018),(.042,.072,.062),JET,rot=(0,s*-.35,0),parent=H); rod([(s*.058,-.082,.074),(s*.088,-.062,.040),(s*.104,-.030,-.004)],[.012,.018,.016],JET,H,8)
ball((0,.045,.160),(.060,.056,.046),JET,parent=H); ball((0,.090,.030),(.066,.060,.080),JET,parent=H); rod([(-.030,.02,.128),(0,.005,.132),(.030,.02,.128)],[.010,.012,.010],RED_,H,6)
rod([(.020,-.082,.108),(.036,-.074,.128),(.046,-.050,.143)],[.0012,.0026,.0012],HAIR,H,8); rod([(.030,-.080,.104),(.047,-.070,.122),(.058,-.046,.136)],[.0010,.0020,.0010],HAIR,H,8)   # a little silver
P=[(.070*math.cos(a),-.052-.024*math.sin(a),.128+.026*math.sin(a)) for a in [math.pi*(.06+.88*k/20) for k in range(21)]]; rod(P,[.0045+.004*math.sin(math.pi*k/20) for k in range(21)],GOLD,H)   # comb
FX,FY,FZ=-.096,-.060,.078
def flower(x,y,z,r,m,n=5):
    for k in range(n): a=k/n*math.tau; ball((x+r*.62*math.cos(a),y-.002*math.cos(a),z+r*.62*math.sin(a)),(r*.50,r*.20,r*.50),m,parent=H,sub=4)
    ball((x,y-r*.16,z),(r*.24,r*.14,r*.24),GOLD,parent=H,sub=4)
flower(FX,FY,FZ,.027,PET); flower(FX+.030,FY-.016,FZ+.028,.020,RED_); flower(FX-.006,FY+.010,FZ-.034,.018,WHITE)
rod([(.06,.03,.14),(.150,-.010,.176)],[.0030,.0026],GOLD,H); ball((.150,-.010,.176),(.013,.013,.013),JADE,parent=H,sub=4)
# ---- what moves
def eye(s,op,laugh):                     # op 1 open .. 0 closed into a happy arc
    x,y,z=s*.0365,-.0885,.006
    if op>.12:
        h=.0165*op; ball((x,y+.004,z),(.0205,.0080,h),EYEW,rot=(0,s*-.10,s*.42),parent=H,sub=4); ball((x-s*.001-.003,y-.0015,z-.001),(.0120,.0065,min(.0135,h*.97)),BROWN,parent=H,sub=4)
        if op>.5: ball((x-.0075,y-.0078,z+.0055*op),(.0032,.0014,.0034),SHINE,parent=H,sub=3)
    c=[(-.0215,-.002),(-.012,.0115),(0,.0165),(.012,.0135),(.0225,.0045),(.030,.0065)]; d=[(-.0205,-.007),(-.011,.001),(0,.0045),(.011,.0015),(.0215,-.006),(.027,-.0075)]
    q=[(x+s*(a[0]*op+b[0]*(1-op)),-.0965+.016*(abs(b[0])/.022)**2*.55+(.010 if i==5 else 0)*.4,z+a[1]*op+b[1]*(1-op)) for i,(a,b) in enumerate(zip(c,d))]; rod(q,[.0012,.0024,.0030,.0030,.0028,.0006],DARK,H,6)
    up=.006*laugh+.003*(op>.6); rod([(s*.016,-.0955,.040+up),(s*.034,-.0925,.047+up),(s*.055,-.080,.041+up)],[.0012,.0030,.0008],DARK,H,6); rod([(s*.024,-.0925,.0285+.2*up),(s*.040,-.088,.0305+.2*up),(s*.054,-.078,.024+.2*up)],[.0003,.0007,.0003],LINE,H,6)
    rod([(s*.062,-.074,.004),(s*.071,-.067,.008)],[.0003,.0008],LINE,H)
def mouth(o):
    w=.0195+.003*o; rod([(-w,-.0895,-.0545+.002*o),(-w*.45,-.0965,-.0620),(0,-.0980,-.0605),(w*.45,-.0965,-.0620),(w,-.0895,-.0545+.002*o)],[.0008,.0040,.0042,.0040,.0008],LIP,H,6)
    if o>.05: ball((0,-.0885,-.0655-.004*o),(.0125,.0080,.0095*o),mouthin,parent=H,sub=4)
    rod([(-w*.75,-.0905,-.0625-.008*o),(0,-.0955,-.0690-.013*o),(w*.75,-.0905,-.0625-.008*o)],[.0008,.0046,.0008],LIP,H,6)
mouthin=mat("mouthin",(.12,.01,.015),.5)
fanv=empty((0,0,0),chest)
def fan(pos,rot,spread):                 # folded paper between ribs; spread 0..1
    fanv.location=pos; fanv.rotation_euler=rot; n=20; a0=math.radians(8+66*spread); V=[];F=[]
    for k in range(n*2+1):
        a=-a0+2*a0*k/(n*2); dy=.0034 if k%2 else -.0034
        for r in(.062,.108,.172): V.append((r*math.sin(a),dy,r*math.cos(a)))
    for k in range(n*2): F+=[(k*3,k*3+3,k*3+4,k*3+1),(k*3+1,k*3+4,k*3+5,k*3+2)]
    o=add("fan",V,F,FAN); o.data.materials.append(FANG); o.parent=fanv; DYN.append(o)
    for i,p in enumerate(o.data.polygons): p.material_index=1 if i%2==0 else 0
    for k in range(0,n*2+1,4): a=-a0+2*a0*k/(n*2); rod([(0,.003,0),(.166*math.sin(a),.0045,.166*math.cos(a))],[.0022,.0014],LIGHTW,fanv)
def arm(s,el,ha,fing):
    sh=Vector((s*.128,.004,.275)); el=Vector(el); ha=Vector(ha); mid=el.lerp(ha,.55); d=sleeve(sh,el,mid,KIM,chest,(.060,.06,.06,.064))
    V=[];F=[]; n=10; q=(mid-el).normalized()                                                             # the long hanging sleeve
    for i in range(n+1):
        t=i/n; top=el.lerp(mid,t*1.02); 
        for j in range(6): u=j/5; V.append(tuple(top+Vector((s*.012*u,.010*math.sin(u*3+t*2),-(.045+.150*(.55+.45*t))*u))))
    for i in range(n):
        for j in range(5): k=i*6+j; F.append((k,k+6,k+7,k+1))
    o=add("slv",V,F,KIM,True); o.modifiers.new("s","SOLIDIFY").thickness=.018; w=o.modifiers.new("b","SUBSURF"); w.levels=w.render_levels=1; o.parent=chest; DYN.append(o)
    rod([tuple(mid-d*.02),tuple(ha)],[.022,.018],OSHI,chest); ball(tuple(ha+d*.014),(.022,.017,.026),OSHI,parent=chest,sub=4)
    for k in range(4): b=ha+d*.018+Vector((0,-.008,.014-.0095*k)); e=b+Vector((-s*.030,-.006,.004)) if fing else b+d*.040; rod([tuple(b),tuple(b.lerp(e,.55)+Vector((0,-.006,0))),tuple(e)],[.0070,.0070,.0055],OSHI,chest,4)
KEEP=len(DYN)
def seg(t,a,b): return ease((t-a)/(b-a))
def pose(t):
    wink=seg(t,1.05,1.20)*(1-seg(t,1.72,1.95)); lift=seg(t,1.80,2.35)*(1-seg(t,3.95,4.45)); laugh=seg(t,2.15,2.45)*(1-seg(t,3.80,4.15)); joy=seg(t,4.15,4.5)
    ha=abs(math.sin((t-2.3)*math.pi*2.6))*laugh; sway=math.sin(t*1.5)*.6
    hip.location=(0,0,.010*ha); chest.rotation_euler=(math.radians(1-5*laugh+1.6*ha),math.radians(sway*.6),math.radians(-4+5*laugh)); neck.rotation_euler=(math.radians(2-9*laugh+4*ha+3*joy),math.radians(-4-7*wink*1.0+5*laugh-5*joy+sway),math.radians(10-5*wink-8*laugh))
    clear(KEEP); eye(-1,1-max(laugh,.0),laugh); eye(1,1-max(wink,laugh),max(wink*.3,laugh)); mouth(max(laugh*.9,joy*.25))
    p=Vector((-.085,-.165,.215)).lerp(Vector((-.018,-.172,.375)),lift); spread=.55+.45*seg(t,1.7,2.3)-.1*seg(t,3.9,4.5); fan(p,(math.radians(8),math.radians(-24+22*lift+3*math.sin(t*9)*laugh),0),spread)
    arm(-1,(-.215,-.055,.120+.045*lift),tuple(p+Vector((-.026,.012,-.014))),True); arm(1,(.205,-.030,.100),(.060,-.165,.085),True)
c=bpy.data.cameras.new("c"); c.lens=70; c.sensor_width=36; o=bpy.data.objects.new("c",c); o.location=(0,-2.1,.40); o.rotation_euler=(math.radians(90),0,0); c.shift_y=-.02; sc.collection.objects.link(o); sc.camera=o
area((-1.5,-1.6,1.6),(0,0,.4),.9,26,(1,.95,.86)); area((1.4,-1.5,.9),(0,0,.4),1.4,9,(.85,1,.85)); area((.5,1.4,1.5),(0,0,.5),1.0,32,(.90,1,.82))
setup(SPP,RW,RW*3//4,.35,.15)
for f in range(A,B,STEP): pose(f/60); shoot(OUT%f)
