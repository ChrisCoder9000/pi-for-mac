from pathlib import Path
import json,re
q=Path('build/qa')
for case in ['pi-reader-passage','reader-menu']:
    f=max(q.glob(case+'.*/log'),key=lambda f:f.stat().st_mtime)
    assert case+': passed' in f.read_text(),f.read_text()[-440:]
text=Path('build/scenarios/pi-reader-passage/cra.log').read_text()
def extract(match):
    m=re.search(match,text)
    assert m,match
    return m[1]
headings=extract(r'reader eval headings: (H1[^\n]+)').strip()
assert len(headings.split('/'))==13 and text.count(headings)>=2
pics=extract(r'reader eval illustrations: (blue[^\n]+)').strip()
assert text.count(pics)>=2
r=extract('reader eval selection: selected:true:([0-9.]+):Follow the blue channel at dawn')
before=extract('"value":"start:true:([0-9.]+):Follow the blue channel at dawn"')
after=extract('"value":"back:true:([0-9.]+):0:true:0:Follow the blue channel at dawn"')
assert before==after
data=dict(state='Checked',checks='reader-menu, pi-reader-passage',gap='',notes=f'In Preview 6 a local 13-heading article retained the same heading order and levels, two loaded images and alt text. A DOM selection spanning emphasized words matched in Chromium and Reader. After scrolling Reader from {r} to 100 px and pressing Escape, the underlying URL, history length, selection, text position and {before} px scroll offset matched exactly. A short index page did not offer Reader.')
Path('build/pi-reader-result.json').write_text(json.dumps({'C05':data},indent=2)+'\n')
print(data['notes'])
