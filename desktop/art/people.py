import bpy, math, random, sys
from mathutils import Vector, noise as mn
from shapes3d import *
rnd=random.Random(3)
SKIN=mat("skin",(.60,.335,.215),.52,Subsurface_Weight=.25,Subsurface_Scale=.02,Subsurface_Radius=(1,.35,.2)); BLUSH=mat("blush",(.66,.27,.19),.6,Subsurface_Weight=.25,Subsurface_Scale=.02); CREASE=mat("crease",(.33,.145,.09),.7); DARK=mat("dark",(.03,.018,.015),.5)
HAIR=noise(mat("hair",(.8,.8,.78),.75),(.58,.58,.56),(.90,.90,.87),(6,6,1),ns=40,detail=6,bump=.5); CLOTH=noise(mat("cloth",(.05,.09,.2),.95,Sheen_Weight=.35),(.022,.042,.105),(.045,.078,.17),(1,1,1),ns=170,detail=3,bump=.25); WHITE=noise(mat("white",(.82,.81,.76),.9,Sheen_Weight=.2),(.72,.71,.66),(.86,.85,.80),ns=150,detail=3,bump=.2); TRIM=mat("trim",(.80,.78,.72),.9)
WOOD=noise(mat("wood",(.3,.17,.08),.5,Coat_Weight=.15),(.185,.088,.035),(.36,.195,.085),(1.1,12,12),ns=2.6,bump=.08,dist=1.4); LIGHTW=noise(mat("lwood",(.6,.42,.24),.6),(.50,.325,.165),(.68,.48,.27),(1.3,10,16),ns=3,bump=.06,dist=1.1); ROPE=noise(mat("rope",(.55,.4,.2),.9),(.40,.28,.13),(.62,.46,.24),ns=60,bump=.5)
RED=mat("red",(.56,.035,.02),.6,Emission_Color=(1,.10,.03,1),Emission_Strength=.55); BLACK=mat("black",(.02,.018,.017),.4); BOWL=mat("bowl",(.50,.03,.02),.15,Coat_Weight=.7,Coat_Roughness=.05); SOUP=mat("soup",(.50,.25,.06),.08,Transmission_Weight=.1); EGG=mat("egg",(.90,.86,.76),.4); YOLK=mat("yolk",(.92,.38,.03),.25); NORI=mat("nori",(.014,.03,.014),.6); NEGI=mat("negi",(.22,.50,.08),.4); NOODLE=mat("noodle",(.84,.62,.24),.4); MEAT=mat("meat",(.52,.27,.17),.5)
DYN=[]; INSIDE=mat("inside",(.012,.016,.035),1,Specular_IOR_Level=0)
def ball(loc,scale,m,rot=(0,0,0),parent=None,sub=5,bumpy=0,seed=0):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub,radius=1,location=(0,0,0)); o=bpy.context.object
    for q in o.data.vertices:
        d=q.co.normalized(); k=1+bumpy*mn.noise(d*3+Vector((seed,0,0))); q.co=Vector((d.x*k*scale[0],d.y*k*scale[1],d.z*k*scale[2]))
    o.data.polygons.foreach_set("use_smooth",[True]*len(o.data.polygons)); o.data.materials.append(m); o.location=loc; o.rotation_euler=rot; o.parent=parent; DYN.append(o); return o
def rod(pts,r,m,parent=None,smooth=0):
    if smooth:                                                     # a soft line through the points
        P=[Vector(p) for p in pts]; R=list(r) if isinstance(r,(list,tuple)) else [r]*len(P); P=[P[0]*2-P[1]]+P+[P[-1]*2-P[-2]]; R=[R[0]]+R+[R[-1]]; pts=[];r=[]
        for i in range(1,len(P)-2):
            for k in range(smooth): t=k/smooth; pts.append(tuple(.5*((2*P[i])+(P[i+1]-P[i-1])*t+(2*P[i-1]-5*P[i]+4*P[i+1]-P[i+2])*t*t+(3*P[i]-P[i-1]-3*P[i+1]+P[i+2])*t**3))); r.append(R[i]+(R[i+1]-R[i])*(t*t*(3-2*t)))
        pts.append(tuple(P[-2])); r.append(R[-2])
    o=tube(pts,r if not isinstance(r,(list,tuple)) else 1,m); o.data.bevel_resolution=6; o.data.use_fill_caps=True; o.parent=parent
    if isinstance(r,(list,tuple)):
        for p,q in zip(o.data.splines[0].points,r): p.radius=q
    DYN.append(o)
    return o
def empty(loc,parent=None): e=bpy.data.objects.new("e",None); sc.collection.objects.link(e); e.location=loc; e.parent=parent; return e
def clear(keep):
    for o in DYN[keep:]:
        d=o.data; bpy.data.objects.remove(o,do_unlink=True)
        (bpy.data.meshes if isinstance(d,bpy.types.Mesh) else bpy.data.curves).remove(d)
    del DYN[keep:]
def lerp(a,b,t): return Vector(a).lerp(Vector(b),t)
def sleeve(sh,el,mid,cloth,parent,r=(.070,.066,.064,.074)):      # one soft sleeve with a wide, dark opening
    sh,el,mid=map(Vector,(sh,el,mid)); ball(tuple(sh),(r[0]*1.02,)*3,cloth,parent=parent,sub=4); n=18; P=[];R=[]
    for k in range(n+1): t=k/n; c=el*2-(sh+mid)/2; P.append(tuple(sh*(1-t)**2+c*2*t*(1-t)+mid*t*t)); R.append(r[0]+(r[3]-r[0])*t**1.5)
    rod(P,R,cloth,parent); d=(mid-Vector(P[-2])).normalized(); rod([tuple(mid-d*.004),tuple(mid+d*.0012)],[r[3]*.90]*2,INSIDE,parent); return d
def area(loc,to,size,power,color):
    l=bpy.data.lights.new("a","AREA"); l.energy=power; l.size=size; l.color=color; o=bpy.data.objects.new("a",l); o.location=loc; o.rotation_euler=(Vector(to)-Vector(loc)).to_track_quat("-Z","Y").to_euler(); sc.collection.objects.link(o)
def setup(spp,rw,rh,world=.30,exposure=.25):
    w=bpy.data.worlds.new("w"); sc.world=w; w.use_nodes=True; w.node_tree.nodes["Background"].inputs[0].default_value=(.70,.86,.62,1); w.node_tree.nodes["Background"].inputs[1].default_value=world
    sc.render.engine="CYCLES"; y=sc.cycles; y.device="CPU"; y.samples=spp; y.use_adaptive_sampling=True; y.adaptive_threshold=.04; y.use_denoising=True; y.max_bounces=5; y.sample_clamp_indirect=4; y.seed=7; y.use_animated_seed=False; sc.render.use_persistent_data=False
    sc.render.film_transparent=True; sc.render.resolution_x=rw; sc.render.resolution_y=rh; sc.view_settings.view_transform="AgX"; sc.view_settings.look="AgX - Medium High Contrast"; sc.view_settings.exposure=exposure
    sc.render.image_settings.file_format="PNG"; sc.render.image_settings.color_mode="RGBA"
def shoot(path): sc.render.filepath=path; bpy.ops.render.render(write_still=True)
def ease(t): t=max(0,min(1,t)); return t*t*t*(t*(6*t-15)+10)       # starts and stops without a jolt
