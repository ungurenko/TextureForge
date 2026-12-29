"""Audit Blood VFX exports as an independent consumer. Run after building the CLI."""
from collections import Counter
from itertools import accumulate
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import time

import numpy as np
from PIL import Image

from check import ROOT, CLI, digest


PRESETS = ROOT / 'vfx/presets'
FAMILIES = 'orb fire frost lightning vortex smoke aura shield portal impact'.split()
STAGES = 'appear charge hold release flight impact residue fade'.split()
FILES = {'effect.json', 'field.png', 'timeline.json', 'particles.json'}
QUALITY = {'mobile': (64, 25), 'low': (128, 45), 'medium': (256, 70),
           'high': (512, 100), 'cinematic': (1024, 125)}
SEED_RANGES = {'phase': (0, 1), 'radius': (0, 1), 'height': (-1, 1),
               'size': (.4, 1.6), 'rate': (.4, 1.6), 'tilt': (-1, 1)}


def vfx(*args, fail=False, serial=False):
    env = dict(os.environ, BLOOD_THREADS='1') if serial else None
    proc = subprocess.run([CLI, 'vfx', *map(str, args)], capture_output=True, timeout=30, env=env)
    if fail:
        assert proc.returncode == 2 and not proc.stdout and json.loads(proc.stderr)['error'], (args, proc)
        return
    assert proc.returncode == 0 and not proc.stderr, (args, proc.stderr)
    return json.loads(proc.stdout)


def catalog():
    library = vfx('list')
    items = library['items']
    assert library['version'] == 1 and len(items) == library['count'] == 50
    assert Counter(r['generator'] for r in items) == {kind: 5 for kind in FAMILIES}
    assert [r['id'] for r in items] == sorted(p.stem for p in PRESETS.glob('*.json'))
    for key in ('id', 'name', 'nameRu', 'seed'):
        assert len({r[key] for r in items}) == 50, key
    assert len({tuple(r['timeline'][s] for s in STAGES) for r in items}) == 50
    for r in items:
        path = PRESETS / (r['id'] + '.json')
        assert json.loads(path.read_bytes()) == r
        a = vfx('validate', '--recipe', path)
        assert a == vfx('validate', '--preset', r['id'])
        assert a['valid'] is True and a['id'] == r['id']
    return items


def timeline(frames, lengths, report):
    end = list(accumulate(lengths[s] for s in STAGES))
    start = [0, *end[:-1]]
    times = np.array([f['time'] for f in frames], dtype=np.float32)
    assert 2 <= len(frames) == report['frames'] <= 14416
    assert times[0] == 0 and frames[-1]['time'] == report['duration'] == end[-1]
    assert np.all(np.diff(times) > 0)
    # A track has a regular grid plus exact boundaries. Keys that coincide
    # at game precision are merged. The very last interval may be shorter.
    required = list(np.arange(math.ceil(60 * end[-1])) / 60) + end
    assert set(np.array(required, dtype=np.float32)).issubset(set(times))
    assert frames[-1]['size'] == frames[-1]['energy'] == 0
    assert frames[-1]['progress'] == 1
    assert {f['stage'] for f in frames} == {i for i, s in enumerate(STAGES) if lengths[s] > 0}
    assert frames[-1]['travel'] == int(lengths['flight'] > 0)
    if lengths['impact']:
        assert math.isclose(max(f['energy'] for f in frames), 1.70, abs_tol=1e-6)
    for i, f in enumerate(frames):
        stage = f['stage']
        p = f['progress']
        assert isinstance(stage, int) and 0 <= stage < len(STAGES)
        assert 0 <= p <= 1 and 0 <= f['size'] <= 1.5 and 0 <= f['energy'] <= 1.8
        assert 0 <= f['travel'] <= 1 and 0 <= f['scatter'] <= 1
        assert math.isclose(p, (f['time'] - start[stage]) / lengths[STAGES[stage]], abs_tol=1e-6)
        if i:
            prev = frames[i-1]
            assert prev['stage'] <= stage and prev['travel'] <= f['travel'] and prev['scatter'] <= f['scatter']
        if stage == 2 and i+1 < len(frames):
            assert f['size'] == f['energy'] == 1
        if stage < 4 or not lengths['flight']:
            assert f['travel'] == 0
        if stage >= 5 and lengths['flight']:
            assert f['travel'] == 1
        if stage < 5 or not lengths['impact']:
            assert f['scatter'] == 0


def field(path, side):
    with Image.open(path) as image:
        assert image.mode == 'RGBA' and image.size == (side, side)
        assert 'srgb' not in image.info and 'gamma' not in image.info
        data = np.asarray(image).astype(np.int16)
    assert np.all(np.ptp(data, axis=(0, 1)) > 20)
    # Alpha stores flecks. A premultiplying encoder would silently destroy RGB.
    assert data[..., :3][data[..., 3] == 0].mean() > 25
    # Pixel centres on opposite sides are neighbours, not identical samples.
    # This flags anomalous full rows/columns. Exact periodicity is tested in Blood.
    for axis in (0, 1):
        inside = np.abs(np.diff(data, axis=axis)).mean(axis=(0, 1))
        seam = np.abs(data.take(0, axis) - data.take(-1, axis)).mean(axis=0)
        assert np.all(seam <= 5 * inside + 1), (path, axis, seam, inside)


def package(folder, recipe, report, previous=None):
    assert set(p.name for p in folder.iterdir()) == FILES
    assert json.loads((folder/'effect.json').read_bytes()) == recipe
    side, percent = QUALITY[recipe['quality']]
    assert report['out'] == str(folder) and report['valid'] is True and report['size'] == side
    assert all(report[k] == recipe[k] for k in ('id', 'generator', 'quality'))
    field(folder/'field.png', side)
    timeline(json.loads((folder/'timeline.json').read_bytes())['frames'], recipe['timeline'], report)
    seeds = json.loads((folder/'particles.json').read_bytes())
    for group, cap in (('particles', 512), ('shards', 64)):
        n = recipe[group]
        count = min(cap, max(int(n > 0), (n * percent + 50) // 100))
        entries = seeds[group]
        assert len(entries) == report[group] == count
        if previous:
            assert entries[:len(previous[group])] == previous[group]
        for mote in entries:
            assert mote.keys() == SEED_RANGES.keys()
            assert all(lo <= mote[k] <= hi for k, (lo, hi) in SEED_RANGES.items())
    return seeds


def matrix(items):
    seen = set()
    for r in items:
        with tempfile.TemporaryDirectory() as tmp:
            previous = None
            tracks = set()
            for quality in QUALITY:
                out = Path(tmp)/quality
                report = vfx('export', '--preset', r['id'], '--out', out, '--quality', quality)
                previous = package(out, {**r, 'quality': quality}, report, previous)
                seen.add(digest(out/'field.png'))
                tracks.add(digest(out/'timeline.json'))
            assert len(tracks) == 1, r['id']
    assert len(seen) == len(items) * len(QUALITY)
    print(f'PASS {len(items)} bilingual recipes, {len(seen)} distinct fields and stable timeline/particle prefixes.', flush=True)


def invalid_inputs(root, base):
    path = root/'bad.json'
    out = root/'reject-invalid-input'
    text = json.dumps(base, ensure_ascii=False)
    trials = [
        b'', b'\xff', b' ', b'{', b'[]', b'null', b'{}', b'false', text[:-1], text+' true',
        text+' ' * 65536, text.replace('"seed":', '"seed": 1, "seed":'),
        text.replace('"seed":', r'"se\u0065d": 1, "seed":'),
        text.replace('"appear":', '"appear": 0.1, "appear":'),
        text.replace('"opacity": 0.84', '"opacity": NaN'),
        text.replace('"spin": 28.0', '"spin": 1e500'),
        text.replace('"seed": 7462', '"seed": 7462.0'),
        text.replace('"seed": 7462', '"seed": 7462e0'),
    ]
    values = {
        'version': [0, 2, '1'], 'id': ['', 'A', '.', 'a-b', '../ice_orb', 'лёд', 'a'*65],
        'name': ['', '   ', '\u00a0', 'a\nb'], 'nameRu': ['', None, '\u0000'],
        'generator': ['Orb', 'orb|smoke', 'spark'], 'binding': ['none', True],
        'quality': ['extreme', 'HIGH'], 'seed': [-1, 2147483648, 2**64, 3.5, '42', True],
        'color': ['000123', '#000'], 'accent': ['#fFgG33'], 'core': ['#ffffffff'],
        'diameter': [.01999, 8.001], 'lift': [-2.001, 4.001],
        'opacity': [-.1, 1.000000001], 'intensity': [-.001, 6.001],
        'spin': [-721, 721], 'pulse': [-.01, 10.1], 'particles': [-1, 1.5, 513],
        'shards': [-1, 1.1, 65], 'mist': [-.1, 1.1], 'lightRadius': [-.1, 10.01],
        'speed': [0, 8.1], 'spread': [.009, 5.1], 'turbulence': [-.01, 2.01],
        'timeline': [{}, None, [], dict.fromkeys(STAGES, 0), {**base['timeline'], 'extra': 1}],
        'spellingError': ['not ignored'],
    }
    # The compact input can fit at the exact limit while normalized decimal
    # durations such as 1.0 would make the exported file impossible to reopen.
    compact = dict(base, name='', nameRu='Ru', spin=0, pulse=0, timeline=dict.fromkeys(STAGES, 1))
    compact['name'] = 'X' * (65536 - len(json.dumps(compact, separators=(',', ':'))))
    expanded = json.dumps(compact, separators=(',', ':'))
    assert len(expanded) == 65536
    trials.append(expanded)
    for key, bad in values.items():
        trials.extend({**base, key: value} for value in bad)
    for key in base:
        trials.append({k: v for k, v in base.items() if k != key})
    for key in STAGES:
        trials.append({**base, 'timeline': {k: v for k, v in base['timeline'].items() if k != key}})
        for bad in (-.001, 30.001, '0', False):
            trials.append({**base, 'timeline': {**base['timeline'], key: bad}})
    for trial in trials:
        if isinstance(trial, dict):
            trial = json.dumps(trial)
        path.write_bytes(trial if isinstance(trial, bytes) else trial.encode())
        vfx('validate', '--recipe', path, fail=True)
        vfx('export', '--recipe', path, '--quality', 'high', '--out', out, fail=True)
        assert not out.exists()
    print(f'PASS {len(trials)} invalid recipes rejected by both validation and export.', flush=True)


def invalid_options(root):
    path = PRESETS/'ice_orb.json'
    out = root/'reject'
    for args in [(), ('unknown',), ('list', '--quality', 'mobile'), ('validate',),
                 ('validate', '--recipe', path, '--out', out),
                 ('validate', '--recipe', path, '--preset', 'ice_orb'),
                 ('validate', '--preset', '../ice_orb'), ('validate', '--preset', 'missing'),
                 ('export', '--recipe', path), ('export', '--out', out),
                 ('export', '--preset', '', '--out', out), ('export', '--preset', '--out', out),
                 ('export', '--preset', 'ice_orb', '--out', out, '--quality', 'low|high'),
                 ('export', '--preset', 'ice_orb', '--out', out, '--out', out),
                 ('export', '--preset', 'ice_orb', '--out', out, '--seed', '7')]:
        vfx(*args, fail=True)
        assert not out.exists()
    out.mkdir()
    (out/'sentinel').write_text('keep')
    vfx('export', '--preset', 'ice_orb', '--out', out, fail=True)
    assert list(out.iterdir()) == [out/'sentinel'] and (out/'sentinel').read_text() == 'keep'


def edge_cases(root, base):
    zero = dict.fromkeys(STAGES, 0)
    # Check both sides of the first float32 precision break as well as the
    # upper edge of Unity's signed int. An accidental float conversion here
    # would make adjacent seeds produce identical maps or trajectories.
    seeds = [0, 16777216, 16777217, 2147483646, 2147483647]
    inputs = [{**base, 'seed': seed} for seed in seeds]
    inputs += [
        dict(base, id='a'*64, name='Quote " and backslash \\', nameRu='Свет 🌕', seed=0,
             quality='mobile', intensity=0, opacity=0, lift=-2, diameter=.02, spin=-720, pulse=0,
             particles=0, shards=0, mist=0, lightRadius=0, speed=.01, spread=.01, turbulence=0,
             timeline={**zero, 'hold': .002}),
        dict(base, seed=2147483647, quality='cinematic', intensity=6, opacity=1, lift=4,
             diameter=8, spin=720, pulse=10, particles=512, shards=64, mist=1, lightRadius=10,
             speed=8, spread=5, turbulence=2, timeline=dict.fromkeys(STAGES, 30)),
        dict(base, quality='mobile', particles=1, shards=1, timeline=dict.fromkeys(STAGES, .0007)),
        dict(base, timeline={**zero, 'appear': .0002, 'flight': .0003, 'impact': .0007, 'fade': .0004}),
        dict(base, timeline={**zero, 'appear': .02, 'charge': .03, 'hold': .25, 'fade': .00001}),
        dict(base, timeline={**zero, 'impact': 1/60}),
        dict(base, timeline={**zero, 'appear': 1/60}),
    ]
    path = root/'Зимний свет.json'
    path.write_bytes(json.dumps(base).encode().ljust(65536))
    assert vfx('validate', '--recipe', path)['valid']
    fields, motions = set(), set()
    for i, recipe in enumerate(inputs):
        path.write_text(json.dumps(recipe))
        check = vfx('validate', '--recipe', path)
        out = root/f'Эффект {i}'
        out.mkdir()
        report = vfx('export', '--recipe', path, '--out', out)
        assert report == dict(check, out=str(out))
        package(out, recipe, report)
        if i < len(seeds):
            fields.add(digest(out/'field.png'))
            motions.add(digest(out/'particles.json'))
        replay = root/f'replay-{i}'
        vfx('export', '--recipe', out/'effect.json', '--out', replay, serial=True)
        assert all((out/name).read_bytes() == (replay/name).read_bytes() for name in FILES)
    assert len(fields) == len(motions) == len(seeds)
    print(f'PASS {len(inputs)} round trips, upper and lower bounds, seed precision, Unicode paths and worker-count invariance.')


def main():
    start = time.monotonic()
    items = catalog()
    base = next(r for r in items if r['id'] == 'ice_orb')
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        invalid_options(root)
        invalid_inputs(root, base)
        edge_cases(root, base)
    matrix(items)
    print(f'PASS complete VFX acceptance test in {time.monotonic() - start:.2f} s.')


if __name__ == '__main__':
    main()
