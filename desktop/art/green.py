import bpy, math, random, sys
from mathutils import Vector, noise as mn
from shapes3d import *
OUT,RW,SPP=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); rnd=random.Random(7)
F=30.0; CAMZ=1.55; HOR=.40
def at(fx,fy,d): return (fx-.5)*36*d/F, CAMZ+(HOR-fy)*22.5*d/F
def nz(x,y,s,o=0): return mn.noise(Vector((x*s+o,y*s,o)))
PX,PY,PA,PB=.9,8.6,3.6,2.3
def shore(x,y): a=math.atan2((y-PY)/PB,(x-PX)/PA); return math.hypot((x-PX)/PA,(y-PY)/PB)/(1+.14*math.sin(a*3+2)+.08*math.sin(a*5))
def ground(x,y):
    s=shore(x,y); h=.10+.30*nz(x,y,.28)+.10*nz(x,y,1.0,7)+.03*nz(x,y,3.2,3)+.05*max(0,y-10)+.55*math.exp(-((x+4.6)**2/4+(y-8.5)**2/9))+.25*math.exp(-((x-5.6)**2/4+(y-9.5)**2/7)); w=min(1,max(0,(s-.97)/.28)); w=w*w*(3-2*w); return -.5*(1-w)+w*h
def leafy(name,c,t=.55):                                 # light shines through it
    m=bpy.data.materials.new(name); m.use_nodes=True; nt=m.node_tree; nt.nodes.clear(); o=nt.nodes.new("ShaderNodeOutputMaterial"); d=nt.nodes.new("ShaderNodeBsdfDiffuse"); tr=nt.nodes.new("ShaderNodeBsdfTranslucent"); g=nt.nodes.new("ShaderNodeBsdfGlossy"); g.inputs["Roughness"].default_value=.35; mx=nt.nodes.new("ShaderNodeMixShader"); m2=nt.nodes.new("ShaderNodeMixShader"); mx.inputs[0].default_value=t; m2.inputs[0].default_value=.05
    d.inputs[0].default_value=(*c,1); tr.inputs[0].default_value=(min(1,c[0]*1.7),min(1,c[1]*1.5),c[2]*.8,1); nt.links.new(d.outputs[0],mx.inputs[1]); nt.links.new(tr.outputs[0],mx.inputs[2]); nt.links.new(mx.outputs[0],m2.inputs[1]); nt.links.new(g.outputs[0],m2.inputs[2]); nt.links.new(m2.outputs[0],o.inputs[0]); return m
MOSS=noise(mat("moss",(.1,.2,.03),.95,Sheen_Weight=.5,Sheen_Roughness=.5),(.018,.060,.006),(.060,.135,.012),ns=9,detail=12,bump=1)
n,m=260,240; xs=[-13+26*i/n for i in range(n+1)]; ys=[2.2+22*(j/m)**1.5 for j in range(m+1)]
add("ground",[(x,y,ground(x,y)) for y in ys for x in xs],[(j*(n+1)+i,j*(n+1)+i+1,(j+1)*(n+1)+i+1,(j+1)*(n+1)+i) for j in range(m) for i in range(n)],MOSS,True)
# short moss and grass, so that the edges are soft
v=[];f=[];mi=[]; 
for _ in range(170000):
    y=2.6+9.5*rnd.random()**1.6; x=rnd.uniform(-.75,.75)*y*1.05; s=shore(x,y)
    if s<1.05: continue
    z=ground(x,y); h=rnd.uniform(.012,.030)*(1+1.2*max(0,nz(x,y,1.7,9))); a=rnd.uniform(0,6.28); w=.0035; b=len(v); v+=[(x-w*math.cos(a),y-w*math.sin(a),z-.004),(x+w*math.cos(a),y+w*math.sin(a),z-.004),(x+rnd.gauss(0,.010),y+rnd.gauss(0,.010),z+h)]; f.append((b,b+1,b+2)); mi.append(rnd.randrange(3))
G=[leafy("g%d"%i,c) for i,c in enumerate(((.050,.130,.012),(.080,.175,.018),(.032,.095,.010)))]
o=add("tufts",v,f,G[0]); [o.data.materials.append(q) for q in G[1:]]; o.data.polygons.foreach_set("material_index",mi)
WATER=mat("water",(.012,.035,.022),.015,Specular_IOR_Level=.9); t=WATER.node_tree; b=t.nodes["Principled BSDF"]; q=t.nodes.new("ShaderNodeTexNoise"); q.inputs["Scale"].default_value=1.8; q.inputs["Detail"].default_value=2; c=t.nodes.new("ShaderNodeTexCoord"); p=t.nodes.new("ShaderNodeMapping"); p.inputs["Scale"].default_value=(1,3,1); u=t.nodes.new("ShaderNodeBump"); u.inputs["Strength"].default_value=.05; u.inputs["Distance"].default_value=.05
t.links.new(c.outputs["Object"],p.inputs[0]); t.links.new(p.outputs[0],q.inputs["Vector"]); t.links.new(q.outputs[0],u.inputs["Height"]); t.links.new(u.outputs[0],b.inputs["Normal"])
add("water",[(-5,5,-.10),(7,5,-.10),(7,12.5,-.10),(-5,12.5,-.10)],[(0,1,2,3)],WATER)
STONE=noise(mat("stone",(.2,.2,.2),.92),(.13,.14,.125),(.36,.37,.34),ns=4,detail=12,bump=.6)
# moss lies on top of the stones
def mossy(m):
    nt=m.node_tree; b=nt.nodes["Principled BSDF"]; old=b.inputs["Base Color"].links[0].from_socket; g=nt.nodes.new("ShaderNodeNewGeometry"); s=nt.nodes.new("ShaderNodeSeparateXYZ"); nn=nt.nodes.new("ShaderNodeTexNoise"); nn.inputs["Scale"].default_value=6; ad=nt.nodes.new("ShaderNodeMath"); ad.operation="ADD"; r=nt.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].position=.72; r.color_ramp.elements[1].position=.9; sc2=nt.nodes.new("ShaderNodeMath"); sc2.operation="MULTIPLY_ADD"; sc2.inputs[1].default_value=.5; sc2.inputs[2].default_value=-.05; mx=nt.nodes.new("ShaderNodeMixRGB"); mx.inputs[2].default_value=(.045,.115,.010,1)
    nt.links.new(g.outputs["Normal"],s.inputs[0]); nt.links.new(s.outputs["Z"],ad.inputs[0]); nt.links.new(nn.outputs[0],sc2.inputs[0]); nt.links.new(sc2.outputs[0],ad.inputs[1]); ad.use_clamp=False; d=nt.nodes.new("ShaderNodeMath"); d.operation="MULTIPLY"; d.inputs[1].default_value=.72; nt.links.new(ad.outputs[0],d.inputs[0]); nt.links.new(d.outputs[0],r.inputs[0]); nt.links.new(r.outputs[0],mx.inputs[0]); nt.links.new(old,mx.inputs[1]); nt.links.new(mx.outputs[0],b.inputs["Base Color"])
mossy(STONE); PATH=noise(mat("path",(.3,.3,.3),.9),(.20,.205,.19),(.40,.40,.37),ns=5,detail=12,bump=.5)
def rock(x,y,z,r,flat=.7,seed=0,m=STONE):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=5,radius=1,location=(x,y,z)); o=bpy.context.object
    for q in o.data.vertices: d=q.co.normalized(); k=1+.34*mn.noise(d*1.1+Vector((seed,0,0)))+.16*mn.noise(d*2.6+Vector((seed,3,0)))+.05*mn.noise(d*7); q.co=Vector((d.x*k*r,d.y*k*r,d.z*k*r*flat))
    o.data.polygons.foreach_set("use_smooth",[True]*len(o.data.polygons)); o.data.materials.append(m); return o
for i in range(64):
    a=i/64*math.tau+rnd.uniform(-.05,.05); k=(1+.14*math.sin(a*3+2)+.08*math.sin(a*5))*1.06; x,y=PX+PA*k*math.cos(a),PY+PB*k*math.sin(a); r=rnd.uniform(.09,.24)*(1.5 if math.sin(a)>.1 else .85); rock(x,y,-.06,r,rnd.uniform(.55,1),i+10)
rock(-1.9,10.9,.15,.55,1.0,90); rock(-1.2,11.1,.05,.36,.8,91); rock(4.3,10.6,.12,.50,.9,92)
# stepping stones lead to the water
for k,(x,y,r) in enumerate(((-1.55,3.5,.33),(-1.95,4.15,.30),(-1.72,4.85,.31),(-2.25,5.5,.28),(-2.05,6.2,.27),(-2.6,6.85,.27),(-2.75,7.6,.25))):
    bpy.ops.mesh.primitive_cylinder_add(vertices=64,radius=1,depth=1,location=(x,y,ground(x,y)+.020)); o=bpy.context.object
    for q in o.data.vertices: a=math.atan2(q.co.y,q.co.x); rr=r*(1+.13*math.sin(a*2+k)+.07*math.sin(a*3+k*2)+.03*math.sin(a*7)); q.co=Vector((math.cos(a)*rr*1.15,math.sin(a)*rr*.95,q.co.z*.055)) if q.co.xy.length>.1 else q.co
    b=o.modifiers.new("b","BEVEL"); b.width=.02; b.segments=3; o.data.materials.append(PATH)
# clipped bushes and ferns
BUSH=noise(mat("bush",(.06,.13,.03),.9),(.014,.055,.008),(.060,.140,.018),ns=30,detail=8,bump=1)
def bush(x,y,r,h=.74):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=6,radius=1,location=(x,y,ground(x,y)+.02)); o=bpy.context.object
    for q in o.data.vertices: d=q.co.normalized(); k=1+.05*mn.noise(d*3+Vector((x,y,0)))+.05*mn.noise(d*22)+.05*mn.noise(d*45); q.co=Vector((d.x*k*r,d.y*k*r,d.z*k*r*h))
    o.data.materials.append(BUSH)
for x,y,r in((-4.6,8.1,.72),(-5.7,9.4,1.0),(-3.9,10.6,.66),(-3.0,12.3,.8),(5.4,8.4,.62),(5.9,10.2,.85),(3.2,12.2,.7),(1.2,12.6,.5),(-4.2,5.6,.46)): bush(x,y,r)
# the stone lantern
def lantern(x,y,s):
    g=ground(x,y)-.02; L=mat("light",(1,.75,.4),.8,Emission_Color=(1,.62,.28,1),Emission_Strength=5)
    for pr,m,n in(([(0,0),(.30,0),(.27,.09),(.13,.13)],STONE,6),([(.095,.1),(.08,.35),(.10,.66)],STONE,24),([(0,.64),(.17,.66),(.25,.74),(.25,.79),(0,.79)],STONE,6),([(0,.80),(.135,.80),(.135,1.06),(0,1.06)],L,6),([(.0,1.05),(.44,1.07),(.45,1.10),(.24,1.20),(.10,1.30),(.05,1.34),(.085,1.40),(.07,1.48),(0,1.55)],STONE,6)):
        o=lathe([(a*s,b*s) for a,b in pr],m,n); o.location=(x,y,g); o.rotation_euler=(0,0,.35)
        if n==6: o.data.polygons.foreach_set("use_smooth",[False]*len(o.data.polygons))
    for k in range(6): a=k/6*math.tau+.35; box(x+.155*s*math.cos(a)-.03*s,x+.155*s*math.cos(a)+.03*s,y+.155*s*math.sin(a)-.03*s,y+.155*s*math.sin(a)+.03*s,g+.79*s,g+1.07*s,STONE,.004)
lantern(-3.25,8.7,1.12)
# bamboo
CULM=[noise(mat("culm%d"%i,c,.35,Coat_Weight=.2),tuple(q*.7 for q in c),c,(1,1,.4),ns=3,bump=0) for i,c in enumerate(((.070,.185,.020),(.110,.225,.030),(.050,.145,.020)))]; NODE=mat("node",(.30,.36,.20),.6)
BL=[leafy("b%d"%i,c,.6) for i,c in enumerate(((.050,.160,.012),(.085,.220,.018),(.130,.270,.025)))]
v=[];f=[];mi=[]
def blade(p,d,L,w):
    d=d.normalized(); sd=d.cross(Vector((rnd.gauss(0,.4),rnd.gauss(0,.4),1))).normalized()*w; b=len(v); mid=Vector(p)+d*L*.4; v.extend([tuple(p),tuple(mid+sd),tuple(Vector(p)+d*L+Vector((0,0,-L*.18))),tuple(mid-sd)]); f.append((b,b+1,b+2,b+3)); mi.append(rnd.randrange(3))
def bamboo(x,y,r):
    g=ground(x,y); lx,ly=rnd.gauss(0,.035),rnd.gauss(0,.02); top=9; P=lambda z:(x+lx*z+.012*lx*z*z,y+ly*z,g+z); tube([P(k*.5-.1) for k in range(20)],r,rnd.choice(CULM)); z=rnd.uniform(.1,.3)
    while z<8:
        q=P(z); o=lathe([(r*.98,-.006),(r*1.10,0),(r*.98,.006)],NODE,14); o.location=q
        if z>1.5 and rnd.random()<.95:
            a=rnd.uniform(0,6.28); d=Vector((math.cos(a),math.sin(a),.45)); ln=rnd.uniform(.5,1.1); e=Vector(q); pts=[tuple(e)]
            for k in range(5): e=e+d.normalized()*ln/5; d.z-=.16; pts.append(tuple(e))
            tube(pts,.0045,rnd.choice(CULM))
            for pt in pts[1:]:
                for _ in range(15): blade(Vector(pt)+Vector((rnd.gauss(0,.05),rnd.gauss(0,.05),0)),Vector((math.cos(a)+rnd.gauss(0,.8),math.sin(a)+rnd.gauss(0,.8),rnd.uniform(-.7,.1))),rnd.uniform(.13,.24),rnd.uniform(.009,.015))
        z+=rnd.uniform(.26,.36)
for _ in range(125):
    y=rnd.uniform(11.5,21); fx=rnd.uniform(-.06,1.06)
    if y<17.2 and .46<fx<.93: continue
    x,_z=at(fx,.5,y)
    if shore(x,y)>1.3: bamboo(x,y,rnd.uniform(.032,.05))
for x,y in((-6.1,10.4),(-5.5,11.2),(-6.7,9.3),(-5.0,11.9),(-4.4,12.6),(6.6,11.4),(7.3,10.6),(7.9,11.6),(7.0,12.6)): bamboo(x,y,.05)
o=add("bambooleaves",v,f,BL[0]); [o.data.materials.append(q) for q in BL[1:]]; o.data.polygons.foreach_set("material_index",mi)
# a green maple reaches in from the upper left, near the viewer
BARK=noise(mat("bark",(.05,.035,.03),.95),(.045,.036,.028),(.12,.10,.08),ns=24,bump=.8); tips=[]
def bough(p,v,n,r,depth):
    q=Vector(p); d=Vector(v).normalized(); pts=[tuple(q)]
    for i in range(n): d=(d+Vector((rnd.uniform(-.16,.16),rnd.uniform(-.12,.12),rnd.uniform(-.15,.13)))).normalized(); q=q+d*.16; pts.append(tuple(q))
    for i in range(n): tube(pts[i:i+2],r*(1-.75*i/n),BARK)
    if depth==0: tips.extend(pts[1:]); return
    for i in range(2,n+1): sd=1 if i%2 else -1; bough(pts[i],d*.55+Vector((rnd.uniform(-.1,.25),rnd.uniform(-.6,.6),sd*rnd.uniform(.20,.6)-.06)),max(3,int(n*.55)),r*.45,depth-1)
def maple(places,size,mats,lobes=7):
    v=[];f=[];mi=[]
    for p,tilt in places:
        s=size*rnd.uniform(.7,1.25); R1=Vector((rnd.gauss(0,tilt),rnd.gauss(0,tilt),1)).normalized(); X=R1.orthogonal().normalized(); Y=R1.cross(X); a0=rnd.uniform(0,6.28); b=len(v); v.append(tuple(p))
        for i in range(lobes*2): a=a0+(i/(lobes*2-1)-.5)*4.9; r=s*((1-.5*abs(i/(lobes*2-1)-.5)) if i%2==0 else .40); v.append(tuple(Vector(p)+X*math.cos(a)*r+Y*math.sin(a)*r-R1*.18*r))
        mm=rnd.randrange(len(mats))
        for i in range(lobes*2-1): f.append((b,b+1+i,b+2+i)); mi.append(mm)
    o=add("maple",v,f,mats[0]); [o.data.materials.append(q) for q in mats[1:]]; o.data.polygons.foreach_set("material_index",mi)
MG=[leafy("l%d"%i,c,.62) for i,c in enumerate(((.085,.235,.012),(.135,.300,.018),(.055,.180,.010)))]
for fx,fy,y,vv,nn in((-.10,.12,4.6,(1,.05,-.05),10),(-.06,-.06,4.2,(1,.1,-.10),9),(-.08,.28,5.4,(1,.1,.05),7)): tx,tz=at(fx,fy,y); bough((tx,y,tz),vv,nn,.032,2)
maple([(Vector(p)+Vector((rnd.gauss(0,.08),rnd.gauss(0,.13),rnd.gauss(0,.024)-.02)),.40) for p in tips for _ in range(16)],.055,MG)
# morning mist between the rows
def mist(y,z0,z1,c,a,x0=-26,x1=26):
    m=bpy.data.materials.new("mist"); m.use_nodes=True; nt=m.node_tree; nt.nodes.clear(); o=nt.nodes.new("ShaderNodeOutputMaterial"); mx=nt.nodes.new("ShaderNodeMixShader"); tr=nt.nodes.new("ShaderNodeBsdfTransparent"); e=nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value=(*c,1); co=nt.nodes.new("ShaderNodeTexCoord"); se=nt.nodes.new("ShaderNodeSeparateXYZ"); rp=nt.nodes.new("ShaderNodeValToRGB"); m2=nt.nodes.new("ShaderNodeMath"); m2.operation="MULTIPLY"; m2.inputs[1].default_value=a
    nt.links.new(co.outputs["Generated"],se.inputs[0]); nt.links.new(se.outputs["Z"],rp.inputs[0]); nt.links.new(rp.outputs[0],m2.inputs[0]); nt.links.new(m2.outputs[0],mx.inputs[0]); nt.links.new(tr.outputs[0],mx.inputs[1]); nt.links.new(e.outputs[0],mx.inputs[2]); nt.links.new(mx.outputs[0],o.inputs[0])
    el=rp.color_ramp.elements; el[0].position=0; el[0].color=(.35,.35,.35,1); el[1].position=1; el[1].color=(.75,.75,.75,1); q=el.new(.3); q.color=(1,1,1,1); ob=add("mist",[(x0,y,z0),(x1,y,z0),(x1,y,z1),(x0,y,z1)],[(0,1,2,3)],m); ob.visible_shadow=False
FOG=(.52,.70,.40)
mist(22.5,-1,14,FOG,1.3); mist(19,-1,14,FOG,.34); mist(16.6,-1,14,FOG,.26); mist(13.8,-.2,12,FOG,.10)
l=bpy.data.lights.new("sun","SUN"); l.energy=4.6; l.color=(1,.90,.66); l.angle=.05; o=bpy.data.objects.new("s",l); sc.collection.objects.link(o); o.rotation_euler=Vector((.55,-.62,-.62)).to_track_quat("-Z","Y").to_euler()
w=bpy.data.worlds.new("w"); sc.world=w; w.use_nodes=True; w.node_tree.nodes["Background"].inputs[0].default_value=(.74,.86,.80,1); w.node_tree.nodes["Background"].inputs[1].default_value=.42
c=bpy.data.cameras.new("c"); c.lens=F; c.sensor_width=36; c.shift_y=-(.5-HOR)*22.5/36; c.clip_end=200; o=bpy.data.objects.new("c",c); o.location=(0,0,CAMZ); o.rotation_euler=(math.pi/2,0,0); sc.collection.objects.link(o); sc.camera=o; c.dof.use_dof=True; c.dof.focus_distance=8.5; c.dof.aperture_fstop=5.6
sc.render.engine="CYCLES"; y=sc.cycles; y.device="CPU"; y.samples=SPP; y.use_adaptive_sampling=True; y.adaptive_threshold=.04; y.use_denoising=True; y.max_bounces=7; y.transparent_max_bounces=16; y.sample_clamp_indirect=4
sc.render.resolution_x=RW; sc.render.resolution_y=RW*10//16; sc.view_settings.view_transform="AgX"; sc.view_settings.look="AgX - Medium High Contrast"; sc.view_settings.exposure=.10
sc.render.filepath=OUT; sc.render.image_settings.file_format="PNG"; bpy.ops.render.render(write_still=True)
