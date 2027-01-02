from scene import *
# one plaque: words from top to bottom in brush, and the same in English with the pen
JP=["動画","番組","リンク","字幕"]; EN=[["Open","a video"],["Live","TV"],["YouTube","or link"],["Subtitles","& more"]]; FULL=["Open a video","Live TV and channels","YouTube or web link","Subtitles and settings"]
P=Image.open('pq.png').convert("RGBA").resize((W,H),Image.LANCZOS)
def words(c,i,dy=0,sel=False):
    cx=716+i*121+55; n=len(JP[i]); s=74 if n==2 else 54; st=80 if n==2 else 56; y=652+dy if n==2 else 640+dy; col=(30,16,8)
    for k,ch in enumerate(JP[i]): L=Image.new("L",(W,H)); ImageDraw.Draw(L).text((cx,y+k*st),ch,font=ImageFont.truetype(BR,s),fill=255,anchor="mm",stroke_width=1); c.paste(col,(0,0),L)
    for k,t in enumerate(EN[i]): hand(c,(cx,836+dy+k*30),t,25,(92,30,20) if sel else (58,36,20),"ms",w=1.25,seed=k+i*3)
def bubble(w=520,h=210,S=3):                      # a bubble drawn with one brush line, its tail pointing to him
    M=Image.new("L",((w+120)*S,(h+60)*S)); d=ImageDraw.Draw(M); x0,y0=100*S,14*S; r=(h*.47)*S
    d.rounded_rectangle((x0,y0,x0+w*S,y0+h*S),int(r),fill=255); d.polygon([(x0+34*S,y0+h*S*.56),(6*S,y0+h*S*.90),(x0+78*S,y0+h*S*.86)],fill=255)
    M=M.filter(ImageFilter.GaussianBlur(3*S)).point(lambda v:255 if v>127 else 0); big=M.resize((w+120,h+60),Image.LANCZOS)
    wob=gaussian_filter(np.random.default_rng(3).standard_normal((M.height,M.width)),26*S); wob/=wob.std(); dist=distance_transform_edt(np.asarray(M)>0)/S; line=np.clip((3.4+1.2*wob-dist)*1.4,0,1)*(np.asarray(M)>0); line=Image.fromarray((line*255).astype(np.uint8)).resize(big.size,Image.LANCZOS)
    o=Image.new("RGBA",big.size,(0,0,0,0)); o.paste(paper(*big.size,4),(0,0)); o.putalpha(big); o.paste((30,36,28),(0,0),line); o.putalpha(big)
    q=Image.new("RGB",big.size,(0,0,0)); f=ImageFont.truetype(BR,76); ad2=[62,60,46,46,46,62,62,66,40]; gx=100+w/2-sum(ad2)/2
    L=Image.new("L",big.size); 
    for ch,a in zip("いらっしゃいませ！",ad2): b=f.getbbox(ch); ImageDraw.Draw(L).text((gx+a/2-(b[0]+b[2])/2,92),ch,font=f,fill=255,anchor="lm",stroke_width=1); gx+=a
    o.paste(INK,(0,0),L); T=Image.new("RGB",big.size); hand(T,(100+w/2,176),"Welcome, come on in!",36,(255,255,255),"ms",w=1.1); o.paste((70,96,52),(0,0),T.convert("L")); return o
def put(c,man,plaques,bub,sel=0):
    c.paste(FRONT,(0,0),FRONT); 
    if plaques:
        for i in range(4):
            cr=P.crop((712+i*121,524,712+i*121+118,912)); dy=12 if i==sel else 0
            sh=Image.new("L",(W,H)); ImageDraw.Draw(sh).rectangle((722+i*121,590+dy,722+i*121+112,914+dy),fill=120); c.paste((6,8,4),(0,0),sh.filter(ImageFilter.GaussianBlur(7)))
            if i==sel: a=np.asarray(cr,float).copy(); a[...,:3]=(a[...,:3]*np.array([1.13,1.10,1.0])+np.array([10,10,4])).clip(0,255); cr=Image.fromarray(a.astype(np.uint8),"RGBA")
            c.paste(cr,(712+i*121,524+dy),cr); words(c,i,dy,i==sel)
        L=Image.new("L",(W,H)); L.paste(strip.resize((430,58),Image.LANCZOS),(744,936)); c.paste((172,206,92),(0,0),L.point(lambda v:int(v*.95))); hand(c,(958,976),FULL[sel],36,(22,34,14),"ms",w=1.4)
    r=lay(man); c.paste(r,(0,0),ImageChops.multiply(r.getchannel("A"),feather))
    if bub: b=bubble(); sh=Image.new("RGBA",(W,H)); sh.paste(b,(560,560)); c.paste((4,10,4),(0,8),sh.getchannel("A").filter(ImageFilter.GaussianBlur(12)).point(lambda v:int(v*.45))); c.paste(b,(560,560),b)
    return c
if __name__=="__main__":
    # the greeting stays away from the opening text drawn before
    a=put(BACK.copy(),"man2/0100.png" if os.path.exists("man2/0100.png") else "man/0100.png",False,True); b=put(BACK.copy(),"man2/0192.png" if os.path.exists("man2/0192.png") else "man2/0160.png",True,False)
    o=Image.new("RGB",(W,H*2)); o.paste(a,(0,0)); o.paste(b,(0,H)); a.save("iz1.jpg",quality=92); b.save("iz2.jpg",quality=92); o.resize((1440,1800),Image.LANCZOS).save("sv.jpg",quality=90)
