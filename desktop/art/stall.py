# ---- the stall: counter, posts, beam, boards
box(-.16,1.34,-.02,.20,.925,.965,WOOD,.006); box(-.13,1.31,.02,.05,.2,.925,WOOD,.004)
for k in range(10): x=-.13+k*.144; box(x+.070,x+.074,.012,.022,.2,.925,BLACK,0)
for x in(-.125,1.30): box(x-.020,x+.020,.17,.21,.9,1.625,WOOD,.004)
box(-.20,1.38,.165,.215,1.605,1.645,WOOD,.006); box(-.23,1.41,.10,.28,1.645,1.662,WOOD,.004)
BX0,BX1=.60,1.215
if not BOARDS: BX0=99
for i in range(4 if BOARDS else 0):
    z=1.425-i*.118; o=box(BX0,BX1,.150,.166,z-.046,z+.046,LIGHTW,.005,"board")
    for x in(BX0+.05,BX1-.05): rod([(x,.158,z+.040),(x,.158,z+(.075 if i else .185))],.0032,ROPE)
# a red paper lantern
lx,ly,lz=-.215,.12,1.415; o=lathe([(0.03,-.105),(.052,-.100)]+[(.058+.030*math.sin(math.pi*k/24)+.0022*math.cos(k*math.pi),-.096+.192*k/24) for k in range(25)]+[(.052,.100),(.03,.105)],RED,48); o.location=(lx,ly,lz)
for z in(-.108,.108): o=lathe([(0,z-.007),(.045,z-.007),(.045,z+.007),(0,z+.007)],BLACK,32); o.location=(lx,ly,lz)
rod([(lx,ly,lz+.11),(lx,ly,1.63)],.0025,BLACK); rod([(-.13,ly+.05,1.63),(lx-.01,ly,1.633)],.010,WOOD)
# a bowl of ramen
_n=set(bpy.data.objects)
bx,by,bz=.485,.085,.965; o=lathe([(0,0),(.034,0),(.036,.010),(.050,.018),(.078,.046),(.088,.074),(.0855,.075),(.073,.046),(.0,.03)],BOWL,72); o.location=(bx,by,bz)
o=lathe([(0,.060),(.080,.060)],SOUP,48); o.location=(bx,by,bz)
for k in range(16): a=rnd.uniform(0,6.28); r=rnd.uniform(.01,.045); rod([(bx+r*math.cos(a+t*.5)+.010*math.sin(t*2+k),by-.01+r*math.sin(a+t*.5),bz+.061+.004*math.sin(t*1.7+k)) for t in [q*.35 for q in range(10)]],.0030,NOODLE)
for dx,rt in((-.034,.3),(-.008,-.2)):
    o=lathe([(0,0),(.018,.002),(.021,.010),(.019,.016),(0,.017)],EGG,32); o.location=(bx+dx,by-.040,bz+.055); o=lathe([(0,.016),(.0105,.0165),(.009,.0195),(0,.021)],YOLK,24); o.location=(bx+dx,by-.040,bz+.055)
for k in range(2): o=lathe([(0,0),(.026,0),(.027,.005),(0,.006)],MEAT,32); o.location=(bx+.034,by-.016+k*.016,bz+.062+k*.006); o.rotation_euler=(.3,0,0)
for k in range(2): o=box(bx+.030+k*.012,bx+.068+k*.012,by+.040,by+.043,bz+.050,bz+.118-k*.01,NORI,.001); o.rotation_euler=(-.18,0,.12*k)
for k in range(26): a=rnd.uniform(0,6.28); r=rnd.uniform(0,.03); o=lathe([(.0028,0),(.0048,0),(.0048,.003),(.0028,.003)],NEGI,12); o.location=(bx-.004+r*math.cos(a),by+.012+r*math.sin(a)*.8,bz+.066); o.rotation_euler=(rnd.uniform(-.5,.5),rnd.uniform(-.5,.5),0)
bowl=empty((bx,by,bz)); bpy.context.view_layer.update()
for o in set(bpy.data.objects)-_n-{bowl}: o.location=Vector(o.location)-Vector((bx,by,bz)); o.parent=bowl
bowl.rotation_euler=(math.radians(15),0,0); bowl.location.z+=.010; bowl.scale=(1.12,)*3
