"""Verify Pi's tab-row layer PNGs, split state and keyboard ownership. Requires ImageMagick 7."""
from pathlib import Path
import re
import subprocess
import sys

def pixels(path):
    # The fixture uses 2x component snapshots. Only the 32 x 40 pt icon region
    # is sampled. No screenshot or page content is involved.
    data = subprocess.check_output(['magick', str(path), '-crop', '64x80+0+0',
                                    '+repage', '-depth', '8', 'rgba:-'])
    assert len(data)==64*80*4, path
    def pixel(x,y):
        offset = 4*(y*64+x)
        return tuple(data[offset:offset+4])
    return pixel

def verify_ring(folder, visit, current, enabled):
    path=lambda i: folder/'snapshots'/f'row{i}-{visit}.png'
    active = pixels(path(current))
    prior = pixels(path(1-current))
    dark = visit=='dark'
    ink = 255 if dark else 0
    points = [(15,39),(56,39),(36,19),(36,60)]
    for x,y in points:
        assert active(x,y)==active(10,39) and active(x,y)[3]>0, (visit,'current',x,y)
        if enabled:
            rgba = prior(x,y)
            assert rgba[:3]==(ink,)*3, (visit,rgba)
            assert abs(rgba[3]-(145 if dark else 102))<=1, (visit,rgba)
        else:
            assert prior(x,y)[3]==0, (visit,'unexpected mark',x,y)
    assert prior(36,39)[3]>0 and prior(10,39)[3]==prior(20,39)[3]==0
    # At 2x the regular 1.5 pt stroke is three pixels on each side.
    profile=[x for x in range(64) if (x<22 or x>=50) and prior(x,39)[3]>0]
    assert profile==([14,15,16,55,56,57] if enabled else []), (visit,profile)
    print(f'PASS {visit}: selected row {current}, previous icon RGBA {prior(15,39)}, ring pixels {profile}')

def verify(mode):
    folder=Path("build/scenarios")/("pi8-classic-"+mode)
    log=(folder/"stdout.log").read_text()
    def check(pattern):
        found=re.search(pattern,log)
        assert found, (mode,pattern)
        return found
    if mode=='default':
        check('snapshot: no visible PiClassicSplitButton')
    else:
        check('snapshot: PiClassicSplitButton at 1167,385 size 30x30')
    if mode!='edge':
        check('plus menu shown: .*open=1')
        check('plus menu done: .*open=0')
    page=r'http://127\.0\.0\.1:\d+/page\.html\?n='
    for step,tab in enumerate(('left','first','left')):
        check(fr'split visit{step}: panes=none selected={page}{tab} ')
        check(re.escape(f'"value":"?n={tab}true{step}"'))
        verify_ring(folder,'visit'+str(step),step%2, mode!='default')
    verify_ring(folder,'dark',0, mode!='default')
    check(fr'split before: panes={page}left \|  selected= downloads=0')
    check('command bar rows blank: open=1 mode=newTab')
    responses=re.findall(r'zoom level .*?, keys go to (\S+)',log)
    assert responses==['Cra.CommandFieldEditor','RenderWidgetHostViewCocoa'], responses
    end=check(fr'split after: panes=({page}left) \| ({page}right) selected=\2 downloads=0')
    for index,name,focus in [(0,'left','false'),(1,'right','true')]:
        check(fr'split pane keys {index}: {page}{name} .*"value":"{focus}"')
    signature=(tuple(t.split('=')[-1] for t in end.groups()),tuple(responses))
    print(f'PASS {mode}: {signature}, only the right document has keyboard focus')
    return signature

results=[verify(mode) for mode in sys.argv[1:]]
assert len(set(results))==1
print('PASS pane order and keyboard ownership agree for', *sys.argv[1:])
