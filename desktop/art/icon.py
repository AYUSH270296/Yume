import sys
from PIL import Image, ImageDraw, ImageFont
im=Image.new("RGBA",(32,32)); d=ImageDraw.Draw(im)
d.rounded_rectangle((0,0,31,31),6,fill=(20,24,70)); d.ellipse((2,2,29,29),fill=(255,226,160)); d.ellipse((3,3,28,28),fill=(255,244,214))
m=Image.new("L",(32,32)); ImageDraw.Draw(m).text((16,16),"夢",font=ImageFont.truetype("/usr/share/fonts/opentype/noto/NotoSerifCJK-Black.ttc",22),fill=255,anchor="mm"); im.paste((200,34,64,255),(0,0),m.point(lambda v:255 if v>110 else 0))
b=im.resize((1024,1024),0); b.save(sys.argv[1]+"/Yume.icns"); b.resize((256,256),0).save(sys.argv[1]+"/Yume.ico",sizes=[(16,16),(32,32),(48,48),(256,256)])
