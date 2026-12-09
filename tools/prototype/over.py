import numpy as np
from PIL import Image
import detect as D
W,H=1000,1400
yy,xx=np.mgrid[0:H,0:W]
img=np.full((H,W,3),250.0)
for (cx,cy,w,h,ang) in [(280,250,420,280,3),(740,420,280,420,-6),(500,1050,600,400,0.5),(300,200,600,400,0)][:3]:
    a=np.radians(ang); dx=xx+.5-cx; dy=yy+.5-cy
    u=dx*np.cos(a)+dy*np.sin(a); v=-dx*np.sin(a)+dy*np.cos(a)
    m=(abs(u)<=w/2)&(abs(v)<=h/2)
    lu=u+w/2; lv=v+h/2
    img[m,0]=(90+70*np.sin(lu/16)*np.cos(lv/17))[m]; img[m,1]=(80+60*np.sin(lv/12))[m]; img[m,2]=(70+50*np.cos((lu+lv)/21))[m]
    sky=m&(lv<h*0.2); img[sky]=(232,235,240)
img+=np.random.default_rng(0).integers(-3,4,img.shape)
Image.fromarray(np.clip(img,0,255).astype(np.uint8)).save('t.png')
for r in D.detect('t.png',0.6): print(round(r['w'],1),round(r['h'],1),round(r['angle'],2))
