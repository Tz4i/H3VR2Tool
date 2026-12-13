"""Builds catalog.json (item list for the app's Add Items page) from the game's OBB.
usage: python make_catalog.py footlong.base.hdog catalog.json [gameVersion]   (needs: pip install UnityPy)"""
import sys, zlib, struct, json, UnityPy

def bundles(path):
    f = open(path, 'rb'); raw = f.read(8_000_000)
    o = zlib.decompressobj(31); o.decompress(raw[5:]); pos = len(raw) - len(o.unused_data)
    f.seek(0, 2); end = f.tell()
    while pos < end:
        f.seek(pos); h = f.read(128)
        if not h.startswith(b'UnityFS\0'): break
        i = h.index(b'\0', 12) + 1; i = h.index(b'\0', i) + 1
        size = struct.unpack('>q', h[i:i + 8])[0]; f.seek(pos); data = f.read(size); pos += size
        try: yield UnityPy.load(data)
        except Exception: continue

def ref(x): return x.get('_refId') if isinstance(x, dict) else None

path, out = sys.argv[1], sys.argv[2]
items = {}
challenges = {}
scannables = set()
for env in bundles(path):
    objs = {o.path_id: o for o in env.objects}
    for ob in env.objects:
        if ob.type.name != 'MonoBehaviour': continue
        try: t = ob.read_typetree()
        except Exception: continue
        if 'goldScore' in t and 'challengeType' in t:
            challenges[t['m_Name']] = {'type': t.get('challengeType'), 'bronze': t.get('bronzeScore'), 'silver': t.get('silverScore'),
                                       'gold': t.get('goldScore'), 'targetTime': t.get('targetTime')}
            continue
        r0 = ref(t.get('RefId')) or ''
        if '/Scannable/' in r0 and 'Test' not in r0:
            scannables.add(r0)
        if '_propertiesList' not in t: continue
        rid = ref(t.get('RefId'))
        if not rid: continue
        rec = {'_prefab': (t.get('_prefab') or {}).get('_subAssetName')}
        for p in t['_propertiesList']:
            po = objs.get(p['m_PathID'])
            if po is None or p['m_FileID'] != 0: continue
            try: pt = po.read_typetree()
            except Exception: continue
            for k, v in pt.items():
                if not k.startswith('m_'): rec[k] = v
        items[rid] = rec
print('items', len(items), file=sys.stderr)

# container prefabs -> save component ids (needed to write loaded rounds)
want = {v['_prefab']: r for r, v in items.items() if v.get('_itemType') == 2 and v.get('_prefab')}
comps = {}
for env in bundles(path):
    if not want: break
    for ob in env.objects:
        if ob.type.name != 'GameObject': continue
        try: go = ob.read()
        except Exception: continue
        if go.m_Name not in want: continue
        for c in go.m_Components:
            try:
                co = c.deref() if hasattr(c, 'deref') else c.read()
                if co.type.name != 'MonoBehaviour': continue
                t = co.read_typetree()
            except Exception: continue
            if 'Components' in t and '_itemDef' in t:
                comps[want.pop(go.m_Name)] = [str(x.get('Id', x)) if isinstance(x, dict) else str(x) for x in t['Components']]
                break
print('container comps', len(comps), 'missing', len(want), file=sys.stderr)

cat = []
for r, v in items.items():
    g = v.get('gridSize') or {}
    folders = [ref(x) for x in v.get('_folders') or [] if ref(x)]
    e = {
        'id': r, 'name': v.get('_itemName') or r.split('/')[-1],
        'w': int(g.get('x', 1) or 1), 'h': int(g.get('y', 1) or 1),
        'type': v.get('_itemType'), 'hidden': bool(v.get('_isHidden')),
        'folder': folders[0].split('/')[-1] if folders else '',
        'folderPath': folders[0].replace('extref://footlong.base/', '') if folders else '',
    }
    if v.get('_capacity') is not None: e['capacity'] = int(v['_capacity'])
    if ref(v.get('_defaultRound')): e['defaultRound'] = ref(v['_defaultRound'])
    if ref(v.get('_type')) and '_compatibleRoundTypes' in v: e['containerType'] = ref(v['_type'])
    if v.get('_compatibleRoundTypes'): e['roundTypes'] = [ref(x) for x in v['_compatibleRoundTypes'] if ref(x)]
    if v.get('_compatibleContainers'): e['containers'] = [ref(x) for x in v['_compatibleContainers'] if ref(x)]
    if v.get('_defaultRounds'): e['gunDefaultRounds'] = [ref(x) for x in v['_defaultRounds'] if ref(x)]
    if v.get('_roundTypes'): e['gunRoundTypes'] = [ref(x) for x in v['_roundTypes'] if ref(x)]
    if r in comps: e['components'] = comps[r]
    cat.append(e)
cat.sort(key=lambda e: (e['folderPath'], e['name']))
json.dump({'version': 1, 'gameVersion': sys.argv[3] if len(sys.argv) > 3 else '', 'items': cat,
           'challenges': [dict(id=k, **v) for k, v in sorted(challenges.items())], 'scannables': sorted(scannables)}, open(out, 'w'), separators=(',', ':'))
print('catalog', len(cat), 'challenges', len(challenges), 'scannables', len(scannables), file=sys.stderr)
