from pathlib import Path
import re,sys
if not __debug__: raise RuntimeError("Run with assertions enabled")
root=Path(sys.argv[1])
def log(case):
    name='pi-media-'+case
    assert ('PASS '+name) in (root/(case+'.log')).read_text().splitlines()
    return (root/'build/scenarios'/name/'stdout.log').read_text(errors='replace')
decline=log('decline')
assert 'media introduction first: card=1' in decline
for tag in ('closed','again'):
    assert f'media introduction {tag}: card=0 empty=Nothing here yet!' in decline
for tag in ('before','closed','again'):
    assert re.search(r'media files '+tag+': *$',decline,re.M)
assert 'media preview image08.png: no such tile' in decline
print('PASS U42 pi-media-decline showed no entries from a populated folder before permission, after dismissal and after reopening.')
scroll=log('scroll')
names=[f'image{i:02}.png' for i in range(24)]
assert ('media files opened: '+' | '.join(names)) in scroll
offsets=re.findall(r'library scroll: (\d+)$',scroll,re.M)
assert len(offsets)==3 and len(set(offsets))==1 and 500<=int(offsets[0])<=600,offsets
for pair in ['first: image08.png 9 of 24','forward: image09.png 10 of 24','back: image08.png 9 of 24','closed: none','missing: image10.png 11 of 24','survivor: image11.png 12 of 24','gone: none']:
    assert 'media preview shows '+pair in scroll,pair
print(f'PASS U42 pi-media-scroll opened the ninth image, advanced to the tenth and returned with Left. Escape preserved the {offsets[0]} pt offset.')
names.remove('image10.png')
assert ('media files changed: '+' | '.join(names)) in scroll
assert 'media preview image10.png: no such tile' in scroll
print('PASS U42 the folder watcher removed one missing original. The open preview kept its snapshot, stepped to a surviving file and dismissed. Reopening the missing file failed cleanly.')
