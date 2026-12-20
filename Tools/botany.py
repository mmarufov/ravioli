"""Build the color and silhouette atlas from radial leaf venation and petal profiles."""
from PIL import Image,ImageDraw
import numpy as np
from scipy.ndimage import gaussian_filter
from math import pi
N=512
rng=np.random.default_rng(21)
U=rng.uniform
y,x=np.mgrid[-1:1:complex(N),-1:1:complex(N)].astype('f')
def noise(s):
    n=gaussian_filter(rng.normal(size=x.shape).astype('f'),s)
    return n/n.std()
def col(*v):return np.array(v,'f')
def v(z):return z[...,None]
def near(x,w):return np.exp(-np.minimum((x/w)**2,90))
def clip(z):return np.clip(z,0,1)
def tile(rgb,a):
    return Image.fromarray(np.concatenate([np.clip(rgb,0,255),v(clip(a)*255)],axis=2).astype('uint8'))
def pad(i):
    m=noise(17)
    f=noise(3)
    r=np.hypot(x,y*1.04)
    a=np.arctan2(y,x)
    sector=a*(15+i)/(2*pi)+.036*m+.01*f
    d=np.abs(sector-np.round(sector))
    edge=.919+.027*np.sin(5*a+i)+.016*np.sin(11*a+.6)+.018*m+.003*f+.013*np.cos(2*pi*d)+.003*np.sin(93*a)
    slit=np.abs(a-.038*np.sin(9*r+i))-.085-.072*r
    alpha=clip((edge-r)*260)*clip((slit*r+.008)*260)
    vein=near(d*r,.013)*(.88-r*.7)
    side=r*19+1.36*d+.27*m+.035*f
    fine=near(side-np.round(side),.08)*(.22+.6*d)
    warp=.31*noise(40)+.52*m+.1*f
    base=[(92,130,42),(58,105,55),(138,151,43)][i]
    rgb=col(*base)+v(warp)*col(29,22,7)+v(1-r)*col(18,18,3)+v(vein+.42*fine)*col(49,41,16)
    rgb+=v(near(r-edge,.014)+near(slit,.014)*.5)*col(70,56,18)
    rgb+=v(near(r,.14))*col(72,55,20)
    rgb+=v(clip((noise(6)+.3*f-1.4)*1.6))*col(32,8,-13)
    rgb*=v(1+.048*noise(0)+.025*f+.086*np.sin(2*pi*sector))
    return tile(rgb,alpha)
def maple(gold):
    # Seven palmate lobes and paired secondary ribs, with a tapering petiole.
    rgb=np.zeros((N,N,3),'f')
    a=np.zeros(x.shape,'f')
    f=noise(3)
    m=noise(15)
    stem=abs(y-.075*(x+.23)**2)
    mask=(x<-.18)&(x>-.95)&(stem<.013+.006*x)
    rgb[mask]=[196,76,22]
    a[mask]=1
    for j in [-3,3,-2,2,-1,1,0]:
        ang=j*.62+U(-.08,.08)
        l=[1.13,1.03,.78,.51][abs(j)]
        t=((x+.22)*np.cos(ang)+y*np.sin(ang))/l
        z=(y*np.cos(ang)-(x+.22)*np.sin(ang))/l+.028*np.sin(t*5)
        rib=t*11+abs(z)*6+.15*m+.044*f
        width=(np.sin(pi*clip(t))**.88)*(.24-.13*t)+.012*np.sin(2*pi*rib)+.004*f
        show=(abs(z)<width)&(t>0)&(t<1)
        mid=near(z,.009*(1.2-clip(t)))
        veins=near(rib-np.round(rib),.078)*.45+mid
        base=col(246,144,19) if gold else col(212,42,11)
        c=base+v(t)*col(25,32,5)+v(m)*col(19,17,4)+v(veins)*col(53,86,34)
        c*=v(.9+.065*f+.05*noise(0)+.1*np.tanh(z*52)+.28*near(width-abs(z),.01))
        rgb[show]=c[show]
        a[show]=1
    return tile(rgb,a)
def bloom():
    rgb=np.zeros((N,N,3),'f')
    a=np.zeros(x.shape,'f')
    n=noise(1)
    # Overlapping whorls and the shadow of each emerging petal.
    for ring,(count,l,w) in enumerate([(13,.91,.18),(10,.71,.173),(8,.48,.155)]):
        for i in range(count):
            angle=(i+.64*ring+U(-.09,.09))*2*pi/count
            t=(x*np.cos(angle)+y*np.sin(angle))/(l*U(.92,1.06))
            bend=U(-.4,.4)
            u=(y*np.cos(angle)-x*np.sin(angle))/w + bend*np.sin(t*3.1)
            width=np.power(np.maximum(0,np.sin(pi*clip(t))),.73)*(.94+.07*np.sin(t*4))
            d=width-abs(u)
            mask=d>0
            rgb*=v(1-.38*clip(1+d*2.7)*clip((1.05-t)*12)*clip(t*12))
            glow=near(t-.72,.395)
            c=col(234,103,135)+v(glow)*col(27,121,78)+v(abs(u))*col(11,29,30)
            c+=v(near(d,.09))*col(21,58,37)
            c-=v(clip((t-.73)*4))*col(10,83,39)
            c*=v(.72+.28*glow+.02*n+.02*np.cos(48*u)+.09*u)
            rgb[mask]=c[mask]
            a[mask]=1
    r=np.hypot(x,y)
    rgb*=v(1-.55*near(r,.19))
    im=tile(rgb,a)
    draw=ImageDraw.Draw(im)
    for j in range(116):
        ang=j*2.39996
        l=U(19,53)
        px,py=N/2+np.cos(ang)*l,N/2+np.sin(ang)*l
        draw.line((N/2,N/2,px,py),fill=(241,int(U(104,184)),23),width=3)
        draw.ellipse((px-3,py-3,px+3,py+3),fill=(255,int(U(173,249)),int(U(40,118))))
    return im
def petal():
    t=(x+.87)/1.75
    z=y+.13*np.sin(t*3.14)
    d=.59*clip(np.sin(pi*clip(t)**1.34))**.6-abs(z)-.10*near(z,.07)*clip(t*5-3.5)
    c=col(188,70,88)+v(t)*col(92,162,133)+v(z)*col(64,97,90)+v(near(d,.05))*col(34,65,57)
    return tile(c,(d+.006*noise(3))*190)
def stone():
    d=.83-np.hypot(x,y*1.18)+.038*noise(30)
    c=col(53,63,70)+v(noise(3)*7+noise(0)*6+noise(16)*8)
    return tile(c+v(near(y+x*.38+.08*noise(28),.036))*col(118,108,93),d*240)
if __name__=='__main__':
    atlas=Image.new('RGBA',(4*N,2*N))
    for i,img in enumerate([pad(0),pad(1),pad(2),bloom(),maple(False),maple(True),petal(),stone()]):
        atlas.paste(img,((i%4)*N,(i//4)*N))
    atlas.save('Art/Botany.png')
