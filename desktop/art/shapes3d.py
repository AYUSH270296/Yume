"""What the 3D pictures have in common: materials and shapes, for Blender."""
import bpy, math
bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene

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

