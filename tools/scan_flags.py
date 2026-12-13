"""Lists every facility flag (unlock/upgrade/merchant/level) and loadout in the game data.
usage: python scan_flags.py footlong.base.hdog out.json   (needs: pip install UnityPy)
Prints a summary; compare against Sources/H3VR2Tool/GameData.swift after a game update."""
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

flags, loadouts, upgrades = {}, {}, []
for env in bundles(sys.argv[1]):
    for ob in env.objects:
        if ob.type.name != 'MonoBehaviour': continue
        try: t = ob.read_typetree()
        except Exception: continue
        rid = (t.get('RefId') or {}).get('_refId', '') if isinstance(t.get('RefId'), dict) else ''
        if '/FacilityFlag/' in rid and '_maxValue' in t:
            flags[rid.split('/FacilityFlag/')[1]] = {'init': t.get('_initialValue'), 'min': t.get('_minValue'), 'max': t.get('_maxValue')}
        elif '/FacilityLoadout/' in rid or ('unlockFlag' in t and 'loot' in t):
            loadouts[t.get('m_Name')] = {'name': t.get('displayName'), 'cost': t.get('cost'), 'paid': t.get('paid'),
                                         'unlockFlag': (t.get('unlockFlag') or {}).get('_refId', ''), 'loot': (t.get('loot') or {}).get('_refId', '')}
        if '/BaseUpgrade/' in rid and '_levels' in t:
            upgrades.append({'id': rid.split('/')[-1], 'flag': (t.get('_flag') or {}).get('_refId', '').split('FacilityFlag/')[-1],
                             'levels': len(t['_levels'])})
json.dump({'flags': flags, 'loadouts': loadouts, 'upgrades': upgrades}, open(sys.argv[2], 'w'), indent=1)
print('== loadouts')
for k, v in sorted(loadouts.items()): print(f"{k:28} {v['name']!s:14} cost={v['cost']} unlock={v['unlockFlag'].split('/')[-1] or '-'} loot={v['loot'].split('/')[-1]}")
print('== flags (init/min/max)')
for k, v in sorted(flags.items()): print(f"{k:45} {v['init']}/{v['min']}/{v['max']}")
print('== UpgradR upgrades')
for u in upgrades: print(u)
