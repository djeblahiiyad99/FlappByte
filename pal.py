from PIL import Image
import numpy as np, collections, zlib, lzma, math
R="assets/"
G=R+"Game Objects/";U=R+"UI/"
names=[G+"background-day.png",G+"base.png",G+"pipe-green.png",G+"yellowbird-downflap.png",G+"yellowbird-midflap.png",G+"yellowbird-upflap.png",U+"message.png",U+"gameover.png"]+[U+"Numbers/%d.png"%i for i in range(10)]
ims=[np.array(Image.open(f).convert('RGBA')) for f in names]
cnt=collections.Counter()
for a in ims:
    for p in a.reshape(-1,4):
        if p[3]>=128: cnt[tuple(int(v) for v in p[:3])]+=1
cols=list(cnt);w=dict(cnt);mp={c:c for c in cols}
P=np.array(cols,float);W=np.array([w[c] for c in cols],float);alive=np.ones(len(cols),bool)
# merge cheapest (rare & close) colours until 255 remain
D=((P[:,None]-P[None])**2*[2,4,3]).sum(2);np.fill_diagonal(D,1e18)
parent=list(range(len(cols)))
while alive.sum()>255:
    C=D*np.minimum(W[:,None],W[None]);C[~alive]=1e30;C[:,~alive]=1e30;np.fill_diagonal(C,1e30)
    i,j=divmod(int(C.argmin()),len(cols))
    if W[i]<W[j]: i,j=j,i
    alive[j]=False;W[i]+=W[j];parent[j]=i
def root(i):
    while parent[i]!=i:i=parent[i]
    return i
keep=[i for i in range(len(cols)) if alive[i]]
idx={cols[i]:1+keep.index(root(i)) for i in range(len(cols))}
err=max(np.abs(P[i]-P[root(i)]).max() for i in range(len(cols)))
pal=[(255,0,255)]+[cols[i] for i in keep]
maps=[np.array([[idx[tuple(int(v) for v in p[:3])] if p[3]>=128 else 0 for p in r] for r in a],np.uint8) for a in ims]
print(len(cols),len(pal),"maxerr",err)
