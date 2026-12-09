# SPDX-License-Identifier: MIT
"""Verify packed glTF geometry, medium budgets, wind data and world placement."""
from pathlib import Path
import json, math, struct
from collections import Counter
import numpy as np

root=Path(__file__).resolve().parent
limits=dict(grass=260,dock=200,moss=480,ivy=4000,litter=520)
vertices={};triangles={};bounds={};counts=Counter()
for species,limit in limits.items():
    b=(root/species/(species+'.glb')).read_bytes()
    n=struct.unpack_from('<I',b,12)[0];d=json.loads(b[20:20+n]);binary=b[28+n:]
    assert d['asset']['version']=='2.0' and len(d['nodes'])==3 and len(d['materials'])==1
    def attr(i):
        a=d['accessors'][i];v=d['bufferViews'][a['bufferView']]
        typ={5126:'<f4',5123:'<u2',5121:'u1'}[a['componentType']]
        k={'VEC3':3,'VEC4':4}[a['type']]
        start=v.get('byteOffset',0)+a.get('byteOffset',0)
        return np.frombuffer(binary,dtype=typ,count=k*a['count'],offset=start).reshape(-1,k)
    for node in d['nodes']:
        name=node['name'];assert name in [species+'_v'+str(i) for i in range(3)]
        primitive,=d['meshes'][node['mesh']]['primitives']
        pos=attr(primitive['attributes']['POSITION']);col=attr(primitive['attributes']['COLOR_0'])
        assert col.shape==(len(pos),4) and np.isfinite(pos).all()
        assert col[:,3].min()==0 and col[:,3].max()>0
        tri=d['accessors'][primitive['indices']]['count']//3
        assert tri<=limit and pos[:,1].min()>=-1e-6
        if species=='ivy':assert pos[:,2].min()>=-1e-6 and pos[:,2].max()<=.1 and 1<=pos[:,1].max()<=3
        triangles[name]=tri;vertices[name]=pos
    points=np.concatenate([vertices[species+'_v'+str(i)] for i in range(3)])
    bounds[species]=np.ptp(points,axis=0).tolist()
total=0
for p in json.loads((root/'placement.json').read_text()):
    name=p['asset']+'_v'+str(p['variant']);v=vertices[name]*p['scale']
    a=p['rotation_y'];x=p['position'][0]+math.cos(a)*v[:,0]+math.sin(a)*v[:,2]
    z=p['position'][2]-math.sin(a)*v[:,0]+math.cos(a)*v[:,2]
    assert np.min(np.hypot(x,z))>=5
    assert not np.any(((abs(x)<2)&(abs(z)>6))|((abs(z)<2)&(abs(x)>6)))
    for cx,cz in [(-5.6,-5.4),(-4.9,-5.9),(5.3,5.6),(6,4.9),(-6.2,4.6),(5.8,-4.8),(-2.6,2.9),(-10.4,-6),(10.6,6.5),(4.5,-10.6)]:
        assert np.min(np.hypot(x-cx,z-cz))>.47
    total+=triangles[name];counts[p['asset']]+=1
print(json.dumps(dict(instances=counts,foliage_triangles=total,variant_triangles=triangles,dimensions_m=bounds),indent=2))
