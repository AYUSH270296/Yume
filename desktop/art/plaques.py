import sys; from people import *
OUT,SPP,RW=sys.argv[1],int(sys.argv[2]),int(sys.argv[3])
PW=noise(mat("pw",(.6,.42,.24),.62),(.52,.345,.175),(.70,.50,.285),(13,10,1.3),ns=3.1,bump=.07,dist=1.2); NAIL=mat("nail",(.05,.045,.04),.4,Metallic=.8); CORD=noise(mat("cord",(.5,.05,.04),.9),(.34,.03,.02),(.5,.06,.04),ns=90,bump=.5)
K=1920*50/36/3.608
def X(px): return .45+(px-.5*1920+.185*1920)/K
def Z(py): return 1.5-(py-600)/K
for i in range(4):
    x0,x1,z0,z1=X(716+i*121),X(716+i*121+110),Z(905),Z(580); o=box(x0,x1,.148,.166,z0,z1,PW,.006); o.rotation_euler=(0,0,0); cx=(x0+x1)/2
    rod([(cx,.146,z1-.020),(cx-.016,.150,z1+.022),(cx,.158,Z(524))],.0034,CORD); rod([(cx,.146,z1-.020),(cx+.016,.150,z1+.022),(cx,.158,Z(524))],.0034,CORD); ball((cx,.143,z1-.020),(.0075,.005,.0075),NAIL,sub=4)
c=bpy.data.cameras.new("c"); c.lens=50; c.sensor_width=36; c.shift_x=.185; o=bpy.data.objects.new("c",c); o.location=(.45,-3.45,1.5); o.rotation_euler=(math.pi/2,0,0); sc.collection.objects.link(o); sc.camera=o
area((-2.2,-2.0,3.0),(.4,.3,1.2),1.2,74,(1,.94,.80)); area((2.4,-2.2,1.6),(.5,.3,1.2),2.0,26,(.80,1,.78)); area((.4,2.2,2.6),(.4,.3,1.3),1.6,60,(.92,1,.80))
setup(SPP,RW,RW*10//16); shoot(OUT)
