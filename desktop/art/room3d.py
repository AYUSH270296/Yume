"""The view from under a kotatsu on a snowy evening, rendered with Blender (Cycles).
usage: python room3d.py out.png width samples [light]
With "light", only the glow of a plain white TV picture is rendered; the player tints it with the real picture."""
import bpy, math, random, sys, os
from mathutils import Vector
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT,RW,SPP=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); TMP=os.path.dirname(os.path.abspath(OUT))
SERIF="/usr/share/fonts/opentype/noto/NotoSerifCJK-Black.ttc"
F=24.0; CAMZ=.70; TVD=2.30; HOR=.4835                      # lens, eye height, distance to the TV, horizon from the top
HX0,HX1,HY0,HY1=.232,.712,.055,.695                         # where the picture goes (exactly 4:3)
LIGHT=len(sys.argv)>4
mm=lambda fx,fy:((fx-.5)*36,(HOR-fy)*20.25)
def at(fx,fy,d): x,y=mm(fx,fy); return x*d/F, CAMZ+y*d/F     # screen position to room position at a distance
bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene; rnd=random.Random(5)

# ---------- materials
def mat(name,color,rough=.6,**k):
    m=bpy.data.materials.new(name); m.use_nodes=True; b=m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value=(*color,1); b.inputs["Roughness"].default_value=rough
    for n,v in k.items(): b.inputs[n.replace("_"," ")].default_value=v
    return m
def tex(m,img,scale=(1,1,1),bump=0,coord="UV",rot=0):
    t=m.node_tree; b=t.nodes["Principled BSDF"]; i=t.nodes.new("ShaderNodeTexImage"); i.image=bpy.data.images.load(img); c=t.nodes.new("ShaderNodeTexCoord"); p=t.nodes.new("ShaderNodeMapping"); p.inputs["Scale"].default_value=scale; p.inputs["Rotation"].default_value=(0,0,rot)
    t.links.new(c.outputs[coord],p.inputs[0]); t.links.new(p.outputs[0],i.inputs[0]); t.links.new(i.outputs[0],b.inputs["Base Color"])
    if bump: u=t.nodes.new("ShaderNodeBump"); u.inputs["Strength"].default_value=bump; u.inputs["Distance"].default_value=.002; t.links.new(i.outputs[0],u.inputs["Height"]); t.links.new(u.outputs[0],b.inputs["Normal"])
def noise(m,c1,c2,scale=(1,1,1),detail=6,bump=.1,ns=5,dist=.6):
    t=m.node_tree; b=t.nodes["Principled BSDF"]; c=t.nodes.new("ShaderNodeTexCoord"); p=t.nodes.new("ShaderNodeMapping"); p.inputs["Scale"].default_value=scale; n=t.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value=ns; n.inputs["Detail"].default_value=detail; n.inputs["Distortion"].default_value=dist
    r=t.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].position=.3; r.color_ramp.elements[1].position=.72; r.color_ramp.elements[0].color=(*c1,1); r.color_ramp.elements[1].color=(*c2,1)
    t.links.new(c.outputs["Object"],p.inputs[0]); t.links.new(p.outputs[0],n.inputs["Vector"]); t.links.new(n.outputs[0],r.inputs[0]); t.links.new(r.outputs[0],b.inputs["Base Color"])
    if bump: u=t.nodes.new("ShaderNodeBump"); u.inputs["Strength"].default_value=bump; u.inputs["Distance"].default_value=.003; t.links.new(n.outputs[0],u.inputs["Height"]); t.links.new(u.outputs[0],b.inputs["Normal"])
    return m
def glow(name,color,power): return mat(name,color,.8,Emission_Color=(*color,1),Emission_Strength=power)
WALL=noise(mat("wall",(.55,.42,.28),.95),(.46,.36,.25),(.56,.45,.32),ns=60,detail=8,bump=.35)
WOOD=noise(mat("wood",(.2,.1,.05),.42),(.085,.038,.018),(.20,.10,.05),(1,14,14),ns=3,bump=.08)
TOP=noise(mat("top",(.3,.15,.07),.26,Coat_Weight=.5,Coat_Roughness=.18),(.20,.088,.035),(.42,.21,.09),(1.2,13,13),ns=2.2,bump=.03,dist=1.2)
PAPER=mat("paper",(.93,.88,.76),.9); BLACK=mat("black",(.012,.012,.014),.32); BRASS=mat("brass",(.7,.45,.18),.3,Metallic=1)

# ---------- shapes
def add(name,verts,faces,m,smooth=False,uv=None):
    me=bpy.data.meshes.new(name); me.from_pydata(verts,[],faces); me.update(); o=bpy.data.objects.new(name,me); sc.collection.objects.link(o); me.materials.append(m)
    if smooth: me.polygons.foreach_set("use_smooth",[True]*len(me.polygons))
    if uv:
        l=me.uv_layers.new()
        for lp in me.loops: l.data[lp.index].uv=uv(me.vertices[lp.vertex_index].co)
    return o
def box(x0,x1,y0,y1,z0,z1,m,bevel=.004,name="box"):
    c=((x0+x1)/2,(y0+y1)/2,(z0+z1)/2); h=((x1-x0)/2,(y1-y0)/2,(z1-z0)/2)
    o=add(name,[(a*h[0],b*h[1],e*h[2]) for a in(-1,1) for b in(-1,1) for e in(-1,1)],[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],m); o.location=c
    if bevel: b=o.modifiers.new("b","BEVEL"); b.width=bevel; b.segments=3
    return o
def lathe(prof,m,n=64,wob=None,name="lathe"):
    v=[];f=[]
    for r,z in prof:
        for k in range(n):
            a=k/n*math.tau; q=r*(wob(a,z) if wob else 1); v.append((q*math.cos(a),q*math.sin(a),z))
    for i in range(len(prof)-1):
        for k in range(n): a,b=i*n+k,i*n+(k+1)%n; f.append((a,b,b+n,a+n))
    return add(name,v,f,m,True)
def tube(pts,r,m,closed=False):
    c=bpy.data.curves.new("t","CURVE"); c.dimensions="3D"; c.bevel_depth=r; c.bevel_resolution=2; s=c.splines.new("POLY"); s.points.add(len(pts)-1)
    for p,q in zip(s.points,pts): p.co=(*q,1)
    s.use_cyclic_u=closed; c.materials.append(m); o=bpy.data.objects.new("t",c); sc.collection.objects.link(o); return o

# ---------- room
WY=TVD+.16
x0,zt=at(-.05,-.1,WY); x1,_=at(1.05,0,WY); L,R=x0-.25,x1+.25
wx0,wz1=at(.028,.12,WY); wx1,wz0=at(.196,.565,WY)          # window opening
for a in((L,wx0,0,2.6),(wx1,R,0,2.6),(wx0,wx1,0,wz0),(wx0,wx1,wz1,2.6)): box(a[0],a[1],WY,WY+.12,a[2],a[3],WALL,0)
for x in(L+.02,R-.12): box(x,x+.10,WY-.03,WY+.05,0,2.6,WOOD)
_,rz=at(0,.055,WY); box(L,R,WY-.035,WY+.05,rz,rz+.07,WOOD); box(L,R,WY-.02,WY+.05,0,.09,WOOD)
im=Image.new("RGB",(1024,1024),(150,146,92)); d=ImageDraw.Draw(im)
for y in range(0,1024,4): d.line((0,y,1024,y),fill=tuple(int(c*(.74+.3*rnd.random())) for c in(168,160,104)),width=2)
for x in range(0,1024,32): d.line((x,0,x,1024),fill=(118,112,70))
im.save(TMP+"/tatami.png"); TAT=mat("tatami",(.5,.48,.3),.8); tex(TAT,TMP+"/tatami.png",(1.6,1.6,1),.5,"Object")
box(L,R,-1,WY,-.05,0,TAT,0)
for x in(-1.35,1.35): box(x-.02,x+.02,-1,WY,0,.004,mat("heri",(.05,.09,.07),.8),0)
box(L,R,-1,WY,2.55,2.6,WOOD,0)
box(L-.1,L,-1,WY,0,2.6,WALL,0); box(R,R+.1,-1,WY,0,2.6,WALL,0)

# window with lattice, and the garden beyond
t=.028
for a in((wx0-t,wx0+t*.4,wz0-t,wz1+t),(wx1-t*.4,wx1+t,wz0-t,wz1+t),(wx0-t,wx1+t,wz1-t*.4,wz1+t),(wx0-t-.02,wx1+t+.02,wz0-t,wz0+t*.4)): box(a[0],a[1],WY-.05,WY+.12,a[2],a[3],WOOD)
BARS=[]
for k in(1,2): x=wx0+(wx1-wx0)*k/3; BARS.append((x-.006,x+.006,wz0,wz1))
for k in(1,2,3): z=wz0+(wz1-wz0)*k/4; BARS.append((wx0,wx1,z-.006,z+.006))
for a in BARS: box(a[0],a[1],WY+.02,WY+.045,a[2],a[3],WOOD,.002)
SNOW=mat("snow",(.86,.90,.98),.7,Subsurface_Weight=.3); G=WY
def hill(x,y): return -.05+.10*math.sin(x*1.3+1)+.06*math.sin(y*1.7)+(y-G)*.05
n=60; xs=[-5+7*i/n for i in range(n+1)]; ys=[G+.3+9*j/n for j in range(n+1)]
add("garden",[(x,y,hill(x,y)+.35) for y in ys for x in xs],[(j*(n+1)+i,j*(n+1)+i+1,(j+1)*(n+1)+i+1,(j+1)*(n+1)+i) for j in range(n) for i in range(n)],SNOW,True)
SKY=bpy.data.materials.new("sky"); SKY.use_nodes=True; nt=SKY.node_tree; nt.nodes.clear(); o=nt.nodes.new("ShaderNodeOutputMaterial"); e=nt.nodes.new("ShaderNodeEmission"); r=nt.nodes.new("ShaderNodeValToRGB"); c=nt.nodes.new("ShaderNodeTexCoord"); s=nt.nodes.new("ShaderNodeSeparateXYZ")
nt.links.new(c.outputs["Generated"],s.inputs[0]); nt.links.new(s.outputs["Z"],r.inputs[0]); nt.links.new(r.outputs[0],e.inputs[0]); nt.links.new(e.outputs[0],o.inputs[0]); e.inputs[1].default_value=.55
el=r.color_ramp.elements; el[0].position=.10; el[0].color=(.24,.30,.52,1); el[1].position=.62; el[1].color=(.018,.034,.12,1)
add("sky",[(-14,G+11,-1),(8,G+11,-1),(8,G+11,9),(-14,G+11,9)],[(0,1,2,3)],SKY)
mx,mz=at(.158,.205,G+10.5); bpy.ops.mesh.primitive_uv_sphere_add(radius=.26,location=(mx,G+10.5,mz),segments=48,ring_count=24); bpy.context.object.data.materials.append(glow("moon",(1,.93,.78),2.6))
BARK=noise(mat("bark",(.05,.035,.03),.9),(.02,.014,.012),(.07,.05,.04),ns=20)
def branch(p,v,r,depth):
    pts=[p]; q=Vector(p); d=Vector(v)
    for i in range(6): q=q+d*.17; d=(d+Vector((rnd.uniform(-.22,.22),rnd.uniform(-.1,.1),rnd.uniform(-.05,.16)))).normalized()*d.length; pts.append(tuple(q))
    tube(pts,r,BARK); tube([(a,b,c+r*.85) for a,b,c in pts[1:]],r*.62,SNOW)
    if depth: 
        for i in(2,3,4,5): branch(pts[i],(d+Vector((rnd.uniform(-1.1,1.1),rnd.uniform(-.4,.4),rnd.uniform(.0,.7)))).normalized()*d.length*.72,r*.55,depth-1)
    else: tips.append(pts[-1])
tips=[]; tx,_=at(.06,.5,G+3.2); branch((tx,G+3.2,.45),(.18,0,1.35),.05,2)
KAKI=mat("kaki",(.86,.22,.02),.28,Subsurface_Weight=.15,Coat_Weight=.25,Coat_Roughness=.25)
for p in tips[::4]: bpy.ops.mesh.primitive_uv_sphere_add(radius=.052,location=(p[0],p[1],p[2]-.06)); bpy.context.object.data.materials.append(KAKI)
lx,_=at(.15,.5,G+2.4); STONE=noise(mat("stone",(.3,.3,.32),.95),(.2,.2,.22),(.4,.4,.43),ns=30)
for r0,r1,z0,z1,m in((.05,.045,.4,.72,STONE),(.12,.12,.72,.76,STONE),(.075,.075,.76,.90,glow("lan",(1,.55,.2),7)),(.19,.03,.90,1.02,STONE),(.18,.02,.925,1.05,SNOW)):
    o=lathe([(0,z0),(r0,z0),(r1,z1),(0,z1)],m,6); o.location=(lx,G+2.4,.12)

# an old colour TV on a low board
GD=TVD-.018                                                 # distance of the glass edge
sx0,sz1=at(HX0,HY0,GD); sx1,sz0=at(HX1,HY1,GD); SWD,SHT=sx1-sx0,sz1-sz0; mx0,mz0=(sx0+sx1)/2,(sz0+sz1)/2
bx0,bz1=at(HX0-.038,HY0-.045,TVD); bx1,bz0=at(HX1+.094,HY1+.044,TVD)
VENEER=noise(mat("veneer",(.3,.15,.07),.33,Coat_Weight=.35,Coat_Roughness=.2),(.20,.082,.030),(.40,.19,.075),(1.5,10,16),ns=2.6,bump=.03,dist=1.5)
PLASTIC=mat("plastic",(.030,.028,.027),.42); RING=mat("ring",(.055,.052,.05),.28,Coat_Weight=.3); CHROME=mat("chrome",(.75,.74,.72),.18,Metallic=1); CREAM=mat("cream",(.72,.66,.52),.45); GLASS=mat("glass",(.006,.007,.008),.07,Coat_Weight=1,Coat_Roughness=.03,Emission_Color=(1,1,1,1),Emission_Strength=0)
box(bx0,bx1,TVD,TVD+.30,bz0,bz1,VENEER,.018,"cabinet"); box(bx0+.035,bx1-.035,TVD+.28,TVD+.40,bz0+.05,bz1-.05,PLASTIC,.03)
e=.046; box(bx0+e,bx1-e,TVD-.010,TVD+.01,bz0+e,bz1-e,PLASTIC,.004,"front")
for a in((bx0+e-.004,bx1-e+.004,bz1-e-.001,bz1-e+.004),(bx0+e-.004,bx1-e+.004,bz0+e-.004,bz0+e+.001),(bx0+e-.004,bx0+e+.001,bz0+e,bz1-e),(bx1-e-.001,bx1-e+.004,bz0+e,bz1-e)): box(a[0],a[1],TVD-.013,TVD,a[2],a[3],CHROME,.001)
def rrect(w,h,r,n=12,bow=0):
    P=[]
    for cx,cy,a0 in((w/2-r,h/2-r,0),(-w/2+r,h/2-r,90),(-w/2+r,-h/2+r,180),(w/2-r,-h/2+r,270)):
        for k in range(n+1): a=math.radians(a0+90*k/n); P.append((cx+r*math.cos(a),cy+r*math.sin(a)))
    return P
loops=[(SWD+.056,SHT+.056,.070,TVD-.010),(SWD+.052,SHT+.052,.068,TVD-.036),(SWD+.036,SHT+.036,.062,TVD-.040),(SWD-.004,SHT-.004,.052,TVD-.016)]
v=[];f=[]; n=52
for w,h,r,yy in loops: v+=[(mx0+x,yy,mz0+z) for x,z in rrect(w,h,r)]
for q in range(3):
    for k in range(n): f.append((q*n+k,q*n+(k+1)%n,(q+1)*n+(k+1)%n,(q+1)*n+k))
add("ring",v,f,RING,True)
N=40; v=[];f=[]
for j in range(N+1):
    for i in range(N+1): u,w=i/N*2-1,j/N*2-1; v.append((mx0+u*SWD/2,GD-.030*(1-(u*u+w*w)/2),mz0+w*SHT/2))
for j in range(N):
    for i in range(N): k=j*(N+1)+i; f.append((k,k+1,k+N+2,k+N+1))
add("glass",v,f,GLASS,True)
# controls on the right: two channel dials, speaker, small knobs
px=(sx1+.040+bx1-e)/2; hw=(bx1-e-sx1-.040)/2-.012
box(px-hw,px+hw,TVD-.014,TVD-.008,bz0+e+.02,bz1-e-.02,mat("panel",(.16,.15,.14),.35,Metallic=.7),.003)
def knob(x,z,r,d,m,marks=0):
    y0=TVD-.014
    o=lathe([(0,0),(r,0),(r,d*.75),(r*.93,d),(0,d)],m,48,(lambda a,zz:1+.012*math.cos(24*a)) if marks else None); o.rotation_euler=(math.pi/2,0,0); o.location=(x,y0,z)
    if marks:
        o=lathe([(0,0),(r*1.38,0),(r*1.36,.0035),(0,.0035)],CREAM,64); o.rotation_euler=(math.pi/2,0,0); o.location=(x,y0,z)
        for k in range(marks): a=k/marks*math.tau; c=(x+math.sin(a)*r*1.2,z+math.cos(a)*r*1.2); box(c[0]-.0012,c[0]+.0012,y0-.0045,y0,c[1]-.004,c[1]+.004,BLACK,0)
        a=.6; tube([(x,y0-d-.001,z),(x+math.sin(a)*r*.85,y0-d-.001,z+math.cos(a)*r*.85)],.0022,CREAM)
kr=hw*.60
knob(px,bz1-e-.092,kr,.030,PLASTIC,12); knob(px,bz1-e-.092-kr*3.35,kr,.030,PLASTIC,14)
zt2=bz1-e-.092-kr*5.4
for k in range(3): knob(px-hw*.55+hw*.55*k,zt2,hw*.17,.016,CHROME)
zz=zt2-.050
while zz>bz0+e+.050: box(px-hw*.80,px+hw*.80,TVD-.017,TVD-.0135,zz-.0035,zz+.0035,BLACK,.0015); zz-=.0155
box(px-.004,px+.004,TVD-.019,TVD-.013,bz0+e+.030,bz0+e+.038,glow("led",(1,.08,.03),2.5),.001)
box(-1.35,1.35,TVD-.10,TVD+.12,.02,bz0-.002,WOOD,.008)
az_board=bz0-.002

# hanging scroll and paper lamp
im=Image.new("RGB",(400,1100),(96,40,48)); d=ImageDraw.Draw(im)
for y in range(0,1100,20):
    for x in range(0,400,20): d.ellipse((x+(y//20%2)*10,y,x+(y//20%2)*10+5,y+5),fill=(138,74,66))
d.rectangle((52,190,348,900),fill=(243,234,212)); f=ImageFont.truetype(SERIF,230); q=Image.new("L",(400,1100)); ImageDraw.Draw(q).text((200,480),"夢",font=f,fill=255,anchor="mm"); im.paste((24,18,20),(0,0),q); d.rectangle((262,790,312,840),fill=(176,34,38)); im.save(TMP+"/scroll.png")
SCR=mat("scroll",(1,1,1),.9); tex(SCR,TMP+"/scroll.png"); kx0,kz1=at(.835,.13,WY); kx1,kz0=at(.93,.575,WY)
add("scroll",[(kx0,WY-.012,kz0),(kx1,WY-.012,kz0),(kx1,WY-.012,kz1),(kx0,WY-.012,kz1)],[(0,1,2,3)],SCR,uv=lambda c:((c.x-kx0)/(kx1-kx0),(c.z-kz0)/(kz1-kz0)))
for z in(kz0,kz1): tube([(kx0-.02,WY-.015,z),(kx1+.02,WY-.015,z)],.011,BLACK)
xm=(kx0+kx1)/2; tube([(kx0+.04,WY-.012,kz1),(xm,WY-.012,kz1+.07),(kx1-.04,WY-.012,kz1)],.0018,BLACK)
ax,_=at(.832,.6,TVD-.05); az=az_board; LAMP=glow("lamp",(1,.62,.28),5.5)
o=box(ax+.02,ax+.15,TVD-.12,TVD+.01,az+.02,az+.24,LAMP,.004)
for x in(ax+.014,ax+.152):
    for y in(TVD-.126,TVD+.012): box(x-.005,x+.007,y-.005,y+.007,az,az+.26,BLACK,.001)
for z in(az+.02,az+.13,az+.24): 
    for y in(TVD-.126,): box(ax+.01,ax+.158,y-.003,y+.003,z-.004,z+.004,BLACK,0)

# ---------- the kotatsu we sit at
TY0,TY1,TX,TZ=.87,1.50,.90,.38
im=Image.new("RGB",(1200,1200),(28,40,84)); d=ImageDraw.Draw(im); s=100   # asanoha, the hemp-leaf pattern
h=s*math.sqrt(3)/2; lc=(196,178,138)
for j in range(-1,16):
    for i in range(-1,14):
        x=(i+(j%2)*.5)*s; y=j*h
        A,B,C,D=(x,y),(x+s,y),(x+s/2,y+h),(x+1.5*s,y+h)
        for tri in((A,B,C),(B,C,D)):
            g=(sum(p[0] for p in tri)/3,sum(p[1] for p in tri)/3)
            for p in tri: d.line((*p,*g),fill=lc,width=3)
            for a,b2 in((0,1),(1,2),(2,0)): d.line((*tri[a],*tri[b2]),fill=lc,width=3)
im=im.resize((2400,2400)); im.save(TMP+"/quilt.png"); QUILT=mat("quilt",(.1,.1,.3),.95,Sheen_Weight=.6,Sheen_Roughness=.4); tex(QUILT,TMP+"/quilt.png",(2.1,2.1,1),.25)
v=[];f=[];uvs=[]; N,M=240,34; cx,cy=0,(TY0+TY1)/2; hx,hy=TX-.05,(TY1-TY0)/2-.04
for j in range(M+1):
    r=j/M
    for i in range(N):
        a=i/N*math.tau; c,s2=math.cos(a),math.sin(a); k=1/(abs(c)**8+abs(s2)**8)**(1/8); ex,ey=c*k*hx,s2*k*hy; L2=.62*r; fold=(.5+.5*math.sin(a*17+2.2*math.sin(a*3)))*.7+.3*math.sin(a*41)
        out=.10*math.sin(min(1,r*2.2)*math.pi/2)+max(0,r-.42)*.66; dz=.33*(1-math.cos(min(1,r*1.65)*math.pi/2)); w=min(1,r*2)
        nx,ny=(c,s2); x=ex+nx*(out+fold*.045*w); y=ey+ny*(out+fold*.045*w); z=TZ-.032-dz+fold*.022*w*(1-r*.5)+.018*(r>.0)
        v.append((cx+x,cy+y,max(.012+.02*fold*w,z))); uvs.append(((ex+nx*L2)*.5,(ey+ny*L2)*.5))
for j in range(M):
    for i in range(N): f.append((j*N+i,j*N+(i+1)%N,(j+1)*N+(i+1)%N,(j+1)*N+i))
q=add("quilt",v,f,QUILT,True); l=q.data.uv_layers.new()
for lp in q.data.loops: l.data[lp.index].uv=uvs[lp.vertex_index]
so=q.modifiers.new("s","SOLIDIFY"); so.thickness=.03; so.offset=1; ss=q.modifiers.new("u","SUBSURF"); ss.levels=ss.render_levels=1
top=box(-TX,TX,TY0,TY1,TZ-.034,TZ,TOP,.012,"top")

# persimmons in a woven basket
def kaki(x,y,z,r,tilt=(0,0),turn=0):
    prof=[(math.sin(t2/24*math.pi)*r*(1+.0),-math.cos(t2/24*math.pi)*r*.74-(.10*r*math.exp(-((t2-24)/3)**2))+(.05*r*math.exp(-(t2/3)**2))) for t2 in range(25)]
    b=lathe(prof,KAKI,64,lambda a,zz:1+.035*math.cos(4*a)); e=bpy.data.objects.new("e",None); sc.collection.objects.link(e); e.location=(x,y,z); e.rotation_euler=(tilt[0],tilt[1],turn); b.parent=e
    for k in range(4):   # calyx
        a=k*math.pi/2+math.pi/4; w=r*.34; ln=r*.62; pts=[]; 
        for i in range(7):
            u=i/6; ww=w*math.sin(math.pi*min(1,u*.9+.12))**.8*(1-u*.25); rr=u*ln; zz=r*.66-.20*r*u*u+.05*r*math.sin(u*5)
            for sd in(-1,0,1): pts.append((math.cos(a)*rr-math.sin(a)*ww*sd,math.sin(a)*rr+math.cos(a)*ww*sd,zz+(.03*r if sd==0 else .0)))
        o=add("leaf",pts,[(i*3+q2,i*3+q2+1,i*3+q2+4,i*3+q2+3) for i in range(6) for q2 in(0,1)],LEAF,True); o.modifiers.new("s","SOLIDIFY").thickness=.0012; o.parent=e
    st=lathe([(0,r*.62),(r*.085,r*.62),(r*.07,r*.82),(0,r*.83)],BARK,12); st.parent=e
LEAF=noise(mat("leaf",(.16,.2,.06),.6),(.10,.13,.04),(.24,.24,.09),ns=25)
BX,BY=-.675,1.21; CANE=noise(mat("cane",(.5,.3,.12),.5),(.36,.20,.075),(.60,.39,.17),ns=14,bump=.1)
rad=lambda z:.098+.036*(z/.082)**.75
for lay in range(13):
    z=.007+lay*.0062; r=rad(z); P=[]
    for i in range(288): a=i/288*math.tau; q3=r+.0036*math.cos(a*18+lay*math.pi); P.append((BX+q3*math.cos(a),BY+q3*math.sin(a),TZ+z))
    tube(P,.0037,CANE,True)
for i in range(36): a=(i+.0)/36*math.tau; tube([(BX+rad(z)*math.cos(a),BY+rad(z)*math.sin(a),TZ+z) for z in(.002,.02,.04,.06,.085)],.0026,CANE)
for k in range(2): tube([(BX+(rad(.088)+.003*math.cos(i*.5+k*math.pi))*math.cos(i/200*math.tau),BY+(rad(.088)+.003*math.cos(i*.5+k*math.pi))*math.sin(i/200*math.tau),TZ+.088+.004*math.sin(i*.5+k*math.pi)) for i in range(200)],.0055,CANE,True)
o=lathe([(0,.004),(.095,.004),(.12,.06)],mat("in",(.12,.07,.03),.9)); o.location=(BX,BY,TZ)
for x,y,z,r,t2,u in((-.062,-.045,.072,.043,(.15,-.3),.3),(.03,-.066,.074,.042,(.35,.12),1.1),(.075,.02,.072,.042,(-.1,.35),.6),(-.02,.06,.072,.043,(-.3,-.1),2),(-.08,.035,.07,.038,(-.1,-.4),.9),(-.012,-.012,.125,.044,(.22,.05),.5),(.052,-.028,.118,.036,(.3,.45),1.7)): kaki(BX+x,BY+y,TZ+z,r,t2,u)
kaki(BX+.215,BY-.09,TZ+.030,.042,(.1,.06),.4)

# tea
CX,CY=.545,1.15; GLAZE=noise(mat("glaze",(.1,.2,.19),.16,Coat_Weight=.6),(.035,.095,.095),(.13,.23,.20),(1,1,2),ns=9,bump=.05); CLAY=mat("clay",(.30,.17,.10),.8)
o=lathe([(0,.0),(.062,0),(.064,.004),(.06,.009),(0,.009)],WOOD); o.location=(CX,CY,TZ)
o=lathe([(0,.010),(.026,.010),(.028,.016),(.036,.026),(.0395,.05),(.0405,.086),(.0395,.089),(.0375,.086),(.036,.05),(.03,.03),(0,.026)],GLAZE); o.location=(CX,CY,TZ)
o=lathe([(0,.074),(.0372,.074)],mat("tea",(.23,.27,.045),.04,Transmission_Weight=.2)); o.location=(CX,CY,TZ)
PX,PY=.715,1.30   # side-handled teapot
o=lathe([(0,.0),(.045,0),(.066,.018),(.074,.043),(.064,.068),(.04,.079),(.036,.08)],GLAZE); o.location=(PX,PY,TZ+.004)
o=lathe([(.041,.080),(.034,.088),(.012,.093),(.008,.096),(.0125,.104),(.008,.111),(0,.112)],GLAZE); o.location=(PX,PY,TZ+.004)
tube([(PX-.055,PY-.012,TZ+.045),(PX-.085,PY-.018,TZ+.062),(PX-.102,PY-.021,TZ+.083)],.0095,GLAZE); tube([(PX+.02,PY-.06,TZ+.05),(PX+.035,PY-.105,TZ+.062),(PX+.045,PY-.145,TZ+.074)],.011,GLAZE)

# ---------- light and camera
def area(loc,rot,size,power,color,sy=None):
    l=bpy.data.lights.new("a","AREA"); l.energy=power; l.size=size; l.color=color
    if sy: l.shape="RECTANGLE"; l.size_y=sy
    o=bpy.data.objects.new("a",l); o.location=loc; o.rotation_euler=rot; sc.collection.objects.link(o); o.visible_camera=False; return o
area((.1,.75,2.25),(0,0,0),.8,26,(1,.72,.45)).visible_glossy=False; area((1.75,1.2,1.7),(0,math.radians(55),0),.5,9,(1,.60,.32)); area((-1.9,1.0,1.8),(0,math.radians(-55),0),.6,5,(.62,.72,1)); area(((wx0+wx1)/2,WY+1.6,3.2),(math.radians(-25),0,0),2.5,60,(.55,.68,1))
w=bpy.data.worlds.new("w"); sc.world=w; w.use_nodes=True; w.node_tree.nodes["Background"].inputs[0].default_value=(.10,.09,.12,1); w.node_tree.nodes["Background"].inputs[1].default_value=.25
c=bpy.data.cameras.new("c"); c.lens=F; c.sensor_width=36; c.shift_y=-(.5-HOR)*20.25/36; c.clip_start=.05; o=bpy.data.objects.new("c",c); o.location=(0,0,CAMZ); o.rotation_euler=(math.pi/2,0,0); sc.collection.objects.link(o); sc.camera=o
c.dof.use_dof=True; c.dof.focus_distance=1.75; c.dof.aperture_fstop=9
sc.render.engine="CYCLES"; y=sc.cycles; y.device="CPU"; y.samples=SPP; y.use_adaptive_sampling=True; y.adaptive_threshold=.03; y.use_denoising=True; y.max_bounces=7; y.sample_clamp_indirect=4
sc.render.resolution_x=RW; sc.render.resolution_y=RW*9//16; sc.view_settings.view_transform="AgX"; sc.view_settings.look="AgX - Medium High Contrast"; sc.view_settings.exposure=.35
if LIGHT:
    for o in bpy.data.objects:
        if o.type=="LIGHT": o.data.energy=0
    for m in bpy.data.materials:
        for nd in m.node_tree.nodes if m.node_tree else ():
            if nd.type=="EMISSION": nd.inputs[1].default_value=0
            if nd.type=="BSDF_PRINCIPLED": nd.inputs["Emission Strength"].default_value=2.2 if m.name=="glass" else 0
    w.node_tree.nodes["Background"].inputs[1].default_value=0; sc.view_settings.view_transform="Standard"; sc.view_settings.look="None"; sc.view_settings.exposure=0
sc.render.filepath=OUT; sc.render.image_settings.file_format="PNG"; bpy.ops.render.render(write_still=True)
# where the window bars are on screen, for the falling snow
S=lambda x,z:(.5+x/WY*F/36, HOR-(z-CAMZ)/WY*F/20.25)
print("WINDOW",S(wx0+t*.4,wz1-t*.4),S(wx1-t*.4,wz0+t*.4)); print("BARS",[(*S(a[0]*WY/(WY+.03),CAMZ+(a[3]-CAMZ)*WY/(WY+.03)),*S(a[1]*WY/(WY+.03),CAMZ+(a[2]-CAMZ)*WY/(WY+.03))) for a in BARS])
print("CUP",.5+CX/CY*F/36,HOR-(TZ+.085-CAMZ)/CY*F/20.25)
