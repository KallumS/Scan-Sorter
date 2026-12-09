import numpy as np, sys
from PIL import Image
from collections import deque
def maxf(m, r):  # square dilation
    out = m.copy()
    for d in range(1, r+1):
        out[d:] |= m[:-d]; out[:-d] |= m[d:]
    o2 = out.copy()
    for d in range(1, r+1):
        o2[:, d:] |= out[:, :-d]; o2[:, :-d] |= out[:, d:]
    return o2
def minf(m, r): return ~maxf(~m, r)
def hull(pts):
    pts = sorted(set(pts))
    def cross(o,a,b): return (a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0])
    lo=[];hi=[]
    for p in pts:
        while len(lo)>=2 and cross(lo[-2],lo[-1],p)<=0: lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(hi)>=2 and cross(hi[-2],hi[-1],p)<=0: hi.pop()
        hi.append(p)
    return lo[:-1]+hi[:-1]
def minrect(h):
    best=None
    n=len(h)
    for i in range(n):
        ex,ey=h[(i+1)%n][0]-h[i][0],h[(i+1)%n][1]-h[i][1]
        L=np.hypot(ex,ey); ux,uy=ex/L,ey/L
        us=[p[0]*ux+p[1]*uy for p in h]; vs=[-p[0]*uy+p[1]*ux for p in h]
        a=(max(us)-min(us))*(max(vs)-min(vs))
        if best is None or a<best[0]: best=(a,np.arctan2(uy,ux),min(us),max(us),min(vs),max(vs))
    return best
def detect(path, sens=0.5, bgmode='auto', maxdim=1500):
    im = Image.open(path).convert('RGB'); s = maxdim/max(im.size)
    im = im.resize((round(im.width*s), round(im.height*s)), Image.BILINEAR)
    a = np.asarray(im).astype(np.int32); H, W, _ = a.shape
    lum = (a[...,0]*299+a[...,1]*587+a[...,2]*114)//1000
    md = min(W,H); band = max(2, int(md*0.03))
    bm = np.zeros((H,W),bool); bm[:band]=bm[-band:]=True; bm[:,:band]=bm[:,-band:]=True
    bl = lum[bm]; bp = a[bm]
    white = (bl>=160).sum() >= (bl<=95).sum() if bgmode=='auto' else bgmode=='white'
    sel = bp[bl>=160] if white else bp[bl<=95]
    bg = np.median(sel,axis=0)
    Pa=np.pad(a.astype(float),((1,1),(1,1),(0,0)),mode='edge')
    ab=sum(Pa[dy:dy+H,dx:dx+W] for dy in range(3) for dx in range(3))/9
    dist = np.abs(ab-bg).max(axis=2)
    bsel = (lum>=160) if white else (lum<=95)
    noise = np.median(dist[bm & bsel])
    t = max(noise*4+4, 24-16*sens)
    # 3x3 box blur lum then sobel
    L = lum.astype(float); P=np.pad(L,1,mode='edge')
    B = sum(P[dy:dy+H,dx:dx+W] for dy in range(3) for dx in range(3))/9
    P=np.pad(B,1,mode='edge')
    gx = (P[0:H,2:]+2*P[1:H+1,2:]+P[2:,2:])-(P[0:H,:W]+2*P[1:H+1,:W]+P[2:,:W])
    gy = (P[2:,0:W]+2*P[2:,1:W+1]+P[2:,2:])-(P[:H,0:W]+2*P[:H,1:W+1]+P[:H,2:])
    mag = np.hypot(gx,gy); mn=np.median(mag[bm & bsel]); et = max(mn*6, 80-56*sens)
    mask = (dist>t)|(mag>et)
    rc = max(1, round(md*0.002)); mask = minf(maxf(mask,rc),rc)
    # fill holes
    reach = np.zeros_like(mask); q=deque()
    for x in range(W):
        for y in (0,H-1):
            if not mask[y,x] and not reach[y,x]: reach[y,x]=True; q.append((y,x))
    for y in range(H):
        for x in (0,W-1):
            if not mask[y,x] and not reach[y,x]: reach[y,x]=True; q.append((y,x))
    while q:
        y,x=q.popleft()
        for yy,xx in ((y+1,x),(y-1,x),(y,x+1),(y,x-1)):
            if 0<=yy<H and 0<=xx<W and not mask[yy,xx] and not reach[yy,xx]: reach[yy,xx]=True; q.append((yy,xx))
    mask = ~reach
    ro = max(2, round(md*0.004)); mask = maxf(minf(mask,ro),ro)
    # components
    lab = np.zeros((H,W),np.int32); n=0; res=[]
    ys,xs = np.nonzero(mask)
    for y0,x0 in zip(ys,xs):
        if lab[y0,x0]: continue
        n+=1; lab[y0,x0]=n; q=deque([(y0,x0)]); area=0; rows={}
        while q:
            y,x=q.popleft(); area+=1
            r=rows.get(y); rows[y]=(min(r[0],x),max(r[1],x)) if r else (x,x)
            for yy,xx in ((y+1,x),(y-1,x),(y,x+1),(y,x-1)):
                if 0<=yy<H and 0<=xx<W and mask[yy,xx] and not lab[yy,xx]: lab[yy,xx]=n; q.append((yy,xx))
        if area < 0.01*W*H: continue
        pts=[]
        for y,(x1,x2) in rows.items(): pts += [(x1,y),(x2+1,y),(x1,y+1),(x2+1,y+1)]
        A,ang,u0,u1,v0,v1 = minrect(hull(pts))
        res.append(dict(area=area, fill=area/A, angle=np.degrees(ang)%90, w=(u1-u0)/s, h=(v1-v0)/s, t=t, et=et, bg=bg, white=bool(white)))
    return res
for f in sys.argv[2:]:
    print(f)
    for r in detect(f, float(sys.argv[1])): print('  ', {k:(np.round(v,2) if not isinstance(v,(bool,np.bool_)) else v) for k,v in r.items()})
