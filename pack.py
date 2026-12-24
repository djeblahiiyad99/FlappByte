exec(open('pal.py').read())
import numpy as np
cols=sorted(pal[1:],key=lambda c:(c[1],c[0],c[2]))
new={c:i+1 for i,c in enumerate(cols)}
lut=np.array([0]+[new[c] for c in pal[1:]],np.uint8)
maps=[lut[m] for m in maps]
pd=np.array([[(cols[i][ch]-(cols[i-1][ch] if i else 0))&255 for i in range(255)] for ch in (2,1,0)],np.uint8)
allm=[pd]+maps
x1,x2,out=0,0xffffffff,bytearray(); M={}
def code(k,b):
    global x1,x2
    p,n=M.get(k,(32768,0))
    xm=x1+(((x2-x1)*p)>>16)
    if b:x2=xm
    else:x1=xm+1
    d=((65535 if b else 0)-p)*2; q=abs(d)//(2*n+3); p+=q if d>=0 else -q
    M[k]=(p,min(n+1,15))
    while not (x1^x2)&0xff000000:
        out.append(x2>>24);x1=(x1<<8)&0xffffffff;x2=((x2<<8)|255)&0xffffffff
for m in allm:
    h,w=m.shape
    def g(x,y): return int(m[y,x]) if 0<=x<w and y>=0 else 0
    for y in range(h):
        for x in range(w):
            v,L,N,NE,NW=g(x,y),g(x-1,y),g(x,y-1),g(x+1,y-1),g(x-1,y-1)
            s=0
            for c in (L==N,N==NE,N==NW,L==g(x-2,y),N==g(x,y-2),NE==g(x+2,y-1),L==NW): s=s*2+int(c)
            code(s,v==L)
            if v==L: continue
            if N!=L:
                code(128+s,v==N)
                if v==N: continue
            c=1
            for i in range(7,-1,-1):
                b=v>>i&1;code(256+N*256+c,b);c=c*2+b
out+=x1.to_bytes(4,'big')
open('data.bin','wb').write(out)
open('dims.inc','w').write("dims: dw "+",".join("%d,%d"%(m.shape[1],m.shape[0]) for m in allm)+"\n")
open('const.inc','w').write("NIMG equ %d\nHEAP equ %d\nIMG_BG equ 1\nIMG_BASE equ 2\nIMG_PIPE equ 3\nIMG_BIRD equ 4\nIMG_MSG equ 7\nIMG_OVER equ 8\nIMG_DIGIT equ 9\n"%(len(allm),sum(m.size for m in allm)))
np.save('maps.npy',np.concatenate([m.ravel() for m in allm]))
b=maps[1]; print('compressed',len(out),'base periods',[p for p in (12,24,48) if (b[:,p:]==b[:,:-p]).all()])

# --- icon: yellowbird-upflap as a 32x32 4-bit icon
from PIL import Image
import struct
im=Image.open('assets/Game Objects/yellowbird-upflap.png').convert('RGBA')
im=im.crop(im.getchannel('A').getbbox())
while im.width>32:   # drop the most redundant column, so no detail (the pupil) is lost
    w,h=im.size
    x=min(range(1,w-1),key=lambda x:sum(im.getpixel((x,y))!=im.getpixel((x-1,y)) for y in range(h)))
    n=Image.new('RGBA',(w-1,h)); n.paste(im.crop((0,0,x,h)),(0,0)); n.paste(im.crop((x+1,0,w,h)),(x,0)); im=n
c=Image.new('RGBA',(32,32)); c.paste(im,((32-im.width)//2,(32-im.height)//2))
px=list(c.getdata()); P=[(0,0,0)]
for p in px:
    if p[3]>=128 and p[:3] not in P[1:]: P.append(p[:3])
assert len(P)<=16
ix=[P.index(p[:3],1) if p[3]>=128 else 0 for p in px]
dib=struct.pack('<IiiHHIIiiII',40,32,64,1,4,0,0,0,0,16,0)
for i in range(16):
    r,g,b=P[i] if i<len(P) else (0,0,0); dib+=bytes((b,g,r,0))
for y in range(31,-1,-1):
    dib+=bytes(ix[y*32+x]<<4|ix[y*32+x+1] for x in range(0,32,2))
for y in range(31,-1,-1):
    bits=0
    for x in range(32): bits=bits<<1|(ix[y*32+x]==0)
    dib+=bits.to_bytes(4,'big')
open('icon.bin','wb').write(dib)
c.resize((256,256),Image.NEAREST).save('icon_want.png')
