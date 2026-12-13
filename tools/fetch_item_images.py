"""Downloads the real-world placeholder photos listed in tools/item_images.json (Wikipedia / Wikimedia Commons,
free licences only) and writes them to Resources/item_images/ with index.json and credits.json.
usage: python3 -I tools/fetch_item_images.py tools/item_images.json Resources/item_images <scratch dir>
Needs Pillow and curl. The scratch dir gets the raw downloads and contact sheets for checking by eye."""
import json, os, re, subprocess, sys, time, urllib.parse, hashlib, html
from PIL import Image, ImageDraw

UA = 'H3VR2SaveTool/1.0 (personal offline tool)'
MAX = 400   # long side in pixels

def api(params):
    url = 'https://en.wikipedia.org/w/api.php?' + urllib.parse.urlencode({**params, 'format': 'json'})
    for attempt in range(5):
        r = subprocess.run(['curl', '-s', '-m', '30', '-A', UA, url], capture_output=True)
        if r.returncode == 0 and r.stdout.startswith(b'{'): return json.loads(r.stdout)
        time.sleep(3 * (attempt + 1))
    raise SystemExit('API failed: ' + url)

def chunks(xs, n=50):
    for i in range(0, len(xs), n): yield xs[i:i + n]

def strip_html(s): return html.unescape(re.sub(r'<[^>]+>', '', s or '')).strip()

mapping_path, out_dir, scratch = sys.argv[1:4]
mapping = json.load(open(mapping_path))['items']
os.makedirs(out_dir, exist_ok=True); os.makedirs(scratch, exist_ok=True)

# 1. Wikipedia titles -> their free lead image
titles = sorted({v['src'][3:] for v in mapping.values() if (v['src'] or '').startswith('wp:')})
lead = {}
for part in chunks(titles):
    d = api({'action': 'query', 'prop': 'pageimages', 'piprop': 'name', 'pilicense': 'free', 'redirects': 1, 'titles': '|'.join(part)})
    q = d['query']; norm = {r['from']: r['to'] for r in q.get('normalized', [])}; red = {r['from']: r['to'] for r in q.get('redirects', [])}
    pages = {p['title']: p for p in q['pages'].values()}
    for t in part:
        n = norm.get(t, t); p = pages.get(red.get(n, n), {})
        if p.get('pageimage'): lead[t] = 'File:' + p['pageimage'].replace('_', ' ')
        else: print('no free lead image for', t)
    time.sleep(1)

def file_of(v):
    s = v['src']
    if not s: return None
    return lead.get(s[3:]) if s.startswith('wp:') else s

# 2. File info: thumbnail URL and licence
files = sorted({f for f in (file_of(v) for v in mapping.values()) if f})
info = {}
for part in chunks(files):
    d = api({'action': 'query', 'prop': 'imageinfo', 'iiprop': 'url|extmetadata', 'iiurlwidth': MAX * 2, 'titles': '|'.join(part)})
    norm = {r['from']: r['to'] for r in d['query'].get('normalized', [])}
    pages = {p['title']: p for p in d['query']['pages'].values()}
    for f in part:
        p = pages.get(norm.get(f, f), {})
        if 'imageinfo' not in p: print('file not found:', f); continue
        ii = p['imageinfo'][0]; md = ii.get('extmetadata', {})
        info[f] = {'thumb': ii.get('thumburl') or ii['url'], 'page': ii.get('descriptionurl', ''),
                   'artist': strip_html(md.get('Artist', {}).get('value')), 'license': md.get('LicenseShortName', {}).get('value', ''),
                   'licenseUrl': md.get('LicenseUrl', {}).get('value', '')}
    time.sleep(1)

# 3. Download, re-encode (strips metadata, proves it's an image), write
credits, names = {}, {}
for f, i in info.items():
    lic = i['license'].lower()
    if not any(k in lic for k in ('cc', 'public domain', 'pd', 'gfdl', 'attribution')):
        print('skipping, licence not free:', f, i['license']); continue
    raw = os.path.join(scratch, hashlib.sha1(f.encode()).hexdigest()[:12] + '.raw')
    if not os.path.exists(raw):
        subprocess.run(['curl', '-s', '-m', '60', '-A', UA, '-o', raw, i['thumb']]); time.sleep(0.4)
    try:
        im = Image.open(raw); im.load()
    except Exception as e:
        print('not an image:', f, e); continue
    im.thumbnail((MAX, MAX))
    stem = re.sub(r'[^A-Za-z0-9]+', '_', os.path.splitext(f[5:])[0]).strip('_')[:40] + '_' + hashlib.sha1(f.encode()).hexdigest()[:6]
    if im.mode in ('RGBA', 'LA', 'P') and 'transparency' in im.info or im.mode in ('RGBA', 'LA'):
        name = stem + '.png'; im.convert('RGBA').save(os.path.join(out_dir, name), optimize=True)
    else:
        name = stem + '.jpg'; im.convert('RGB').save(os.path.join(out_dir, name), quality=85, optimize=True)
    names[f] = name
    credits[name] = {'file': f, 'page': i['page'], 'artist': i['artist'], 'license': i['license'], 'licenseUrl': i['licenseUrl']}

index = {}
for k, v in mapping.items():
    f = file_of(v)
    if f in names: index[k] = {'image': names[f], 'tag': v['tag']}
# remove images no longer used
for n in os.listdir(out_dir):
    if n not in credits and n not in ('index.json', 'credits.json'): os.remove(os.path.join(out_dir, n))
json.dump(index, open(os.path.join(out_dir, 'index.json'), 'w'), indent=1, sort_keys=True)
json.dump(credits, open(os.path.join(out_dir, 'credits.json'), 'w'), indent=1, sort_keys=True, ensure_ascii=False)
print(f'{len(index)} items have an image, {len(credits)} distinct images, {sum(1 for v in mapping.values() if v["tag"] == "none")} items left without')

# 4. Contact sheets for checking by eye
rows = sorted(index.items()); per = 30; cols = 5; cw, ch = 240, 190
for s in range(0, len(rows), per):
    part = rows[s:s + per]
    sheet = Image.new('RGB', (cols * cw, ((len(part) + cols - 1) // cols) * ch), 'white'); dr = ImageDraw.Draw(sheet)
    for j, (k, v) in enumerate(part):
        x, y = (j % cols) * cw, (j // cols) * ch
        im = Image.open(os.path.join(out_dir, v['image'])).convert('RGB'); im.thumbnail((cw - 10, ch - 34))
        sheet.paste(im, (x + 5, y + 4))
        dr.text((x + 5, y + ch - 28), k[:34], fill='black'); dr.text((x + 5, y + ch - 15), v['tag'], fill='red' if v['tag'] == 'generic' else 'green')
    sheet.save(os.path.join(scratch, f'final_{s // per}.png'))
