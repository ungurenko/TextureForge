"""Material Library acceptance test. Optionally compare complete 1K exports on CPU and Metal."""
import argparse
from collections import Counter
import json
from pathlib import Path
import tempfile
import time
import numpy as np
from check import ROOT, run, validate, read, digest


def catalog():
    names = run('list')['presets']
    assert len(names) == len(set(names)) == run('doctor')['presets'] == 150
    patterns = run('patterns')
    labels = json.loads((ROOT/'locales/library.json').read_text())
    assert len(patterns) == 32
    for generator, values in patterns.items():
        assert len(values) == len(set(values)) and generator in labels
        for pattern in values:
            assert f'{generator}.{pattern}' in labels
    installed = set()
    for lang in ('en','ru'):
        doc = run('library','--language',lang)
        assert doc['count'] == len(doc['items']) == len(names)
        assert [x['id'] for x in doc['items']] == names
        unique = Counter(x['name'].casefold().strip() for x in doc['items'])
        assert max(unique.values()) == 1, [k for k,v in unique.items() if v != 1]
        for x in doc['items']:
            assert x['description'] and x['tags'] and x['pattern'] in patterns[x['generator']]
            preset = json.loads((ROOT/'presets'/(x['id']+'.json')).read_text())
            assert preset['seed'] == x['seed'] and preset['origin'] and 'dependencies' in preset
            installed.add((x['generator'], x['pattern']))
    assert len(installed) == 134
    assert run('library','--query','МАХОВЫЕ feather','--language','en')['items'][0]['id'] == 'wild_feather_flight'
    assert run('library','--category','metal','--generator','lace')['items'] == []
    assert run('library','--generator','mail')['count'] == 4
    assert run('library','--material','silver')['count'] == 1
    assert run('library','--query','no_such_texture')['count'] == 0
    for args in (('library','--material','../silver'), ('library','--query','bad','--query','more'),
                 ('library','--generator','unknown'),('library','--seed','5'),('library','--serial'),
                 ('generate','--query','silver')):
        run(*args,fail=True)
    print(f'PASS {len(names)} bilingual presets, {len(installed)} distinct structures, filters, invalid input',flush=True)
    return names


def bake(directory, size, names, metal):
    directory.mkdir(exist_ok=True,parents=True)
    details = []
    colors = set()
    heights = set()
    for idx, key in enumerate(names):
        out = directory/key
        start = time.perf_counter()
        backend = 'metal' if metal else 'cpu'
        event = run('generate','--material',key,'--size',size,'--backend',backend,'--out',out)
        seconds = time.perf_counter()-start
        assert event['backend'] == backend
        warnings = validate(out)
        quality = json.loads((out/'quality.json').read_text())
        channels = sorted(path.name for path in out.glob('*.png'))
        assert len(channels) == (19 if key.startswith('studio_') else 17)
        colors.add(digest(out/'basecolor.png'))
        heights.add(digest(out/'height.png'))
        gpu = json.loads((out/'metal.json').read_text()) if metal else None
        drift = {}
        if metal:
            with tempfile.TemporaryDirectory() as tmp:
                cpu = Path(tmp)/key
                # A round trip from the exported, editable recipe also tests reproducibility.
                run('render','--recipe',out/'recipe.json','--backend','cpu','--out',cpu)
                assert [*sorted(p.name for p in cpu.glob('*.png'))] == channels
                for channel in channels:
                    a, b = read(out/channel), read(cpu/channel)
                    assert a.shape == b.shape and a.dtype == b.dtype
                    delta = int(np.max(np.abs(a.astype(np.int32) - b)))
                    drift[channel] = delta
                    assert delta <= 1, (key, channel, delta)
        details.append(dict(id=key,seconds=round(seconds,4),backend=backend,device=gpu,
                            channels=channels,max_delta=drift,warnings=warnings,
                            range_height=[quality['height_min'],quality['height_max']],
                            range_roughness=[quality['roughness_min'],quality['roughness_max']]))
        if (idx+1)%10 == 0:
            print('Checked',idx+1,'of',len(names),flush=True)
    assert len(colors) == len(names)
    report = dict(size=size,materials=len(names),colors=len(colors),height_fields=len(heights),
                  maps=sum(len(x['channels']) for x in details),details=details)
    (directory/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    print(f'PASS {len(names)} exported materials, {len(colors)} colors, {len(heights)} height fields, {report["maps"]} images')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--export',type=Path)
    parser.add_argument('--size',type=int,default=512)
    parser.add_argument('--metal',action='store_true')
    args = parser.parse_args()
    ids = catalog()
    if args.export:
        bake(args.export,args.size,ids,args.metal)
