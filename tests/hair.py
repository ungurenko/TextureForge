"""End-to-end Hair Studio checks. No external images or network required."""
from pathlib import Path
import tempfile
import json
import numpy as np
from check import ROOT, run, read, validate, digest


def verify_card(path, bands, cov, horizontal):
    rows = path.read_text().splitlines()
    verts = np.array([s.split()[1:] for s in rows if s.startswith('v ')], dtype=float)
    uv = np.array([s.split()[1:] for s in rows if s.startswith('vt ')], dtype=float)
    faces = np.array([[int(v.split('/')[0])-1 for v in s.split()[1:]]
                      for s in rows if s.startswith('f ')])
    assert len(verts) == 2*(bands+1) and len(faces) == bands*2
    assert np.allclose(uv, verts[:, :2]+.5, atol=1e-6)
    a, b, c = verts[faces].transpose(1, 0, 2)
    assert np.all(np.cross(b-a,c-a)[:, 2] > 0)
    y, x = (np.nonzero(cov) + np.array([[.5],[.5]]))/cov.shape[0]
    axis, span = (x, y) if horizontal else (y, x)
    envelope = (1-uv[:, 1] if horizontal else uv[:, 0]).reshape(-1, 2)
    for end in [0,1]:
        low, high = envelope[(axis*bands).astype(int)+end].T
        assert np.all((span >= low) & (span <= high)), path


def test(tmp):
    for pattern in ('locks','wisps','brows','lashes','fur'):
        dest = tmp/pattern
        run('generate','--material','studio_'+pattern,'--out',dest,'--size',257,'--backend','cpu')
        validate(dest)
        card = read(dest/'basecolor.png')
        cov = card[...,3]
        assert np.count_nonzero(cov) > 400 and np.count_nonzero(cov == 0) > 400
        assert not (cov[[0,-1]].any() or cov[:,[0,-1]].any()), pattern
        flow = read(dest/'flow.png')
        ids = read(dest/'strand.png')
        for aux in [flow,ids]:
            assert np.array_equal(aux[...,3],cov)
        assert np.max(abs(np.linalg.norm(flow[cov>0,:2]/127.5-1, axis=1)-1)) < .007
        assert len(np.unique(ids[cov>0,0])) >= 16
        for lod, bands in [('',16),('_lod1',4),('_lod2',1)]:
            verify_card(dest/('card'+lod+'.obj'),bands,cov,pattern=='brows')
        rep = tmp/(pattern+'-replay')
        run('render','--recipe',dest/'recipe.json','--out',rep,'--serial')
        for file in dest.iterdir():
            if file.suffix in ('.png','.obj','.mtl'):
                assert digest(file) == digest(rep/file.name)
        recipe = json.loads((dest/'recipe.json').read_text())
        change = tmp/'edit.json'
        change.write_text(json.dumps({**recipe, "mirror": True}))
        rev = tmp/(pattern+'-mirror')
        run('render','--recipe',change,'--out',rev)
        reverse = read(rev/'flow.png')[:, ::-1]
        assert np.max(np.abs(reverse[...,3].astype(int)-cov)) <= 1
        mask = cov > 96
        assert np.mean(np.abs(reverse[...,0][mask].astype(int)+flow[...,0][mask]-255)) < .1
        assert np.mean(np.abs(reverse[...,1][mask].astype(int)-flow[...,1][mask])) < .1
        controls = ['clump', 'curl', 'flyaway', 'spread', 'taper', 'thickness', 'grayness']
        if pattern == 'brows':
            controls.append('shape')
        for field in controls:
            change.write_text(json.dumps({**recipe, field: .99}))
            updated = tmp/(pattern+'-changed-'+field)
            run('render','--recipe',change,'--out',updated)
            assert digest(updated/'basecolor.png') != digest(dest/'basecolor.png'), (pattern,field)
    recipe = json.loads((tmp/'locks/recipe.json').read_text())
    for name in ('thickness','curl','clump','flyaway','grayness','spread','taper'):
        change = tmp/'edit.json'
        change.write_text(json.dumps({**recipe,name:.97}))
        run('render','--recipe',change,'--out',tmp/name)
        assert digest(tmp/name/'basecolor.png') != digest(tmp/'locks/basecolor.png')
        change.write_text(json.dumps({**recipe,name:1.01}))
        run('render','--recipe',change,'--out',tmp/'bad',fail=True)
    print("PASS five grooms, three mesh tiers, UV coverage, directions, replay, mirrored tangents, brow arch and all seven controls per groom")


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as d:
        test(Path(d))
