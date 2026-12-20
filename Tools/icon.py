"""Generate the app emblem at every macOS icon scale."""
from PIL import Image, ImageDraw, ImageFilter
from pathlib import Path
import subprocess
import numpy as np
import math
n=1024
y,x=np.mgrid[-1:1:complex(n),-1:1:complex(n)]
r=np.hypot(x,y)
edge=(np.maximum(0,abs(x)-.44)**2+np.maximum(0,abs(y)-.44)**2)**.5
def ink(t,rgb):
    return t[:,:,None]*np.array(rgb)[None,None,:]
mist=np.exp(-2*((x+.34)**2+(y+.57)**2))
light=np.exp(-17*(r-.32)**2)
col=ink(mist,[21,97,92])+ink(light,[2,44,46])+[1,20,35]
a=np.arctan2(y,x)
for i in range(4):
    dist=.42+i*.087+.012*np.sin(4*a+i)+.011*np.sin(5*a-2*i)
    col+=ink(np.exp(-((r-dist)/.009)**2)*(.5+.45*np.sin(i+3*a)),[40,115,121])
col+=ink(np.exp(-((edge-.384)/.005)**2),[48,60,51])
col=np.concatenate([col,(255*(edge<.39))[:,:,None]],2)
im=Image.fromarray(np.clip(col,0,255).astype('uint8'))
def flower():
    lab=Image.new('RGBA',im.size)
    draw=ImageDraw.Draw(lab)
    for idx in range(10):
        t=idx*math.pi/5
        def xy(u,v):
            return (512+u*math.cos(t)+v*math.sin(t),512+u*math.sin(t)-v*math.cos(t))
        def shape(width,height):
            return [xy(width*(math.sin(k*math.pi/72)**.82)*side,height*k/72) for side in (1,-1) for k in (range(73) if side==1 else range(72,-1,-1))]
        draw.polygon(shape(75,322),fill='#ed7940',outline='#ffd18d',width=4)
        draw.polygon(shape(67,316),fill='#ffa268')
        draw.polygon(shape(59,263),fill='#fff3c7')
        draw.polygon([xy(0,85),xy(8,135),xy(0,279),xy(-8,135)],fill='#ffac4b')
    draw.ellipse((418,418,606,606),fill='#4c382d',outline='#fff0ae',width=8)
    draw.ellipse((460,460,564,564),fill='#ffd078')
    for i in range(16):
        t=i*math.pi/8
        u,v=512+71*math.cos(t),512+71*math.sin(t)
        draw.ellipse((u-7,v-7,u+7,v+7),fill='#fff0ae')
    return lab
lab=flower()
im.alpha_composite(lab.filter(ImageFilter.GaussianBlur(37)))
im.alpha_composite(lab)
folder=Path('.context/tmp/Rain.iconset')
folder.mkdir(parents=True,exist_ok=True)
for scale in [1,2]:
    for size in [16,32,128,256,512]:
        im.resize((size*scale,)*2,Image.Resampling.LANCZOS).save(folder/('icon_%dx%d%s.png'%(size,size,'@2x' if scale==2 else '')))
subprocess.run(['iconutil','-c','icns',folder,'-o','Art/Rain.icns'],check=True)
