"""Bake CC0 Poly Haven scans into game-ready diffuse, relief and environment maps."""
from pathlib import Path
import json, hashlib, subprocess
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
import numpy as np
cache = Path('.context/tmp/maps')
cache.mkdir(exist_ok=True,parents=True)
def fetch(name):
    meta = cache / (name + '.json')
    if not meta.exists():
        subprocess.run(['curl','-fsSL','--retry','3','https://api.polyhaven.com/files/'+name,'-o',meta], check=True)
    maps = json.loads(meta.read_text())
    def load(key):
        ext = 'hdr' if key == 'hdri' else 'jpg'
        info = maps[key]['2k'][ext]
        p = cache / info['url'].split('/')[-1]
        if not p.exists() or hashlib.md5(p.read_bytes()).hexdigest()!=info['md5']:
            subprocess.run(['curl','-fsSL','--retry','3',info['url'],'-o',p], check=True)
        assert hashlib.md5(p.read_bytes()).hexdigest()==info['md5']
        if ext=='hdr': return p
        return Image.open(p)
    if name=='forest_slope':
        p = load('hdri')
        subprocess.run(['sips','-s','format','png',p,'--out','Art/Sky.png'],check=True)
    else:
        with ThreadPoolExecutor(4) as pool:
            diffuse,ao,relief,normals = pool.map(load,['Diffuse','AO','Displacement','nor_gl'])
        rgb = np.asarray(diffuse.convert('RGB')) * ((np.asarray(ao.convert('L'))/255)**0.84)[:,:,None]
        label = 'Gravel' if name.startswith('ganges') else 'Stones'
        Image.fromarray(rgb.astype('uint8')).save('Art/'+label+'.jpg', quality=94,subsampling=0)
        Image.merge('RGB', (*normals.convert('RGB').split()[:2],relief.convert('L'))).save('Art/'+label+'N.jpg',quality=95,subsampling=0)
with ThreadPoolExecutor(3) as pool:
    list(pool.map(fetch,['ganges_river_pebbles','large_pebbles','forest_slope']))
