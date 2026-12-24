"""Verify the synthetic navigation traces without saving local ports or paths."""
import json, re, sys
from pathlib import Path
if not __debug__:
    raise RuntimeError("Run with assertions enabled")
base = Path(sys.argv[1])
rows = []
origin = '/page.html?n=original'
destination = '/page.html?n=landing'
def check(expr, text=None):
    if text is None:
        text = log
    match = re.search(expr, text, re.M)
    assert match, (name,expr)
    return match
def snapshot(tag, path, scroll, back, *, phase='hidden', committed=1, loading=0, title=None):
    check(r'back '+tag+r': selected=http://127\.0\.0\.1:\d+' + re.escape(path) + f' back={back} today=1$')
    check('page state '+tag+f': committed={committed} loading={loading}$')
    check('window state '+tag+r': main0 .* shown=1 phase='+phase+r'\b')
    if scroll is not None:
        check('scroll '+tag+f': {scroll}$')
        if title is not None:
            check(re.escape(f'"value":"{tag}={path} at {scroll} {title}"'))
    rows.append(dict(scenario=name, step=tag, address=path, scroll=scroll, back=bool(back), phase=phase, loading=bool(loading), committed=bool(committed)))
def report(message):
    print('PASS B01 '+name+' '+message)
for case in ['history','keyboard','stop','delay','reload','retry','form']:
    name='pi-nav-'+case
    root=base/'build/scenarios'/name
    assert ('PASS '+name) in (base/('case-'+case+'.log')).read_text().splitlines(),name
    log=(root/'stdout.log').read_text(errors='replace')
    server=(root/'server.log').read_text(errors='replace')
    if case=='history':
        check(r'GET /redirect\?to=/page.html\?n=landing HTTP/1.[01]" 302',server)
        check('side button back at 760,400: sent as a button')
        check('side button forward at 760,400: sent as a button')
        for label in ('redirect','keyForward','mouseForward'):
            snapshot(label,destination,780,1,title='Fixture landing')
        for label in ('mouseBack','keyBack'):
            snapshot(label,origin,1450,0,title='Fixture original')
        for label in ('backList','forwardList','focused'):
            focused=0 if label=='focused' else -1
            check(f'history menu {label}: rows=1 width=220 tail=0 gap=10 selected={focused}$')
        for label,address,amount,back in [('mouseList',origin,1450,0),('keyList',destination,780,1)]:
            check(r'back '+label+r': selected=http://127\.0\.0\.1:\d+'+re.escape(address)+f' back={back} today=1$')
            check('scroll '+label+f': {amount}$')
        report('302 collapsed into one entry. Back and Forward restored 1450 and 780 px with side buttons, shortcuts and both history menus.')
    elif case=='keyboard':
        for label in ('left','leftBracket'):
            snapshot(label,origin,0,0,title='Fixture original')
        for label in ('right','rightBracket'):
            snapshot(label,'/page.html?n=next',0,1,title='Fixture next')
        report('Both Command-arrow and Command-bracket pairs worked through the app queue with page focus.')
    elif case in ('stop','delay'):
        snapshot('early',origin,None,0,phase='waiting',committed=0,loading=1)
        snapshot('ongoing',origin,None,0,phase='loading',committed=0,loading=1)
        if case=='stop':
            for label in ['canceled','afterDelay']:
                snapshot(label,origin,920,0,committed=0,title='Fixture original')
            check(r'"value":"marker=1"')
            check(r'GET /page.html\?delay=13 HTTP/',server)
            report('Command-period stopped the pending load. The old URL, document marker and 920 px position survived beyond the delayed server response.')
        else:
            snapshot('loaded','/page.html?delay=10',0,1,title='Fixture 0')
            snapshot('restored',origin,920,0,title='Fixture original')
            report('The indicator changed from waiting to loading to hidden. The delayed response committed and Back restored 920 px.')
    elif case=='reload':
        for label,title in [('first','fresh 1 asset 1'),('reload','fresh 2 asset 1'),('hard','fresh 3 asset 2')]:
            snapshot(label,'/fresh',1320,1,title=title)
        snapshot('back',origin,0,0,title='Fixture original')
        check(r'"value":"fresh 4 asset 3"')
        assert re.findall('^NAV requests (.*)$',server,re.M)==['None','max-age=0','no-cache','no-cache'],name
        assert server.count('GET /pi-version.js HTTP/')==3,name
        report('Normal reload reused the asset. Shift-Command-R and the hard reload action bypassed its cache. Reload preserved 1320 px.')
    elif case=='retry':
        assert log.count('Network.emulateNetworkConditions → {}')==2,name
        check('failed to load: net error -106')
        snapshot('offline','/page.html?n=retry',0,1,committed=0)
        snapshot('reloaded','/page.html?n=retry',0,1,title='Fixture retry')
        snapshot('return',origin,835,0,title='Fixture original')
        assert server.count('GET /page.html?n=retry HTTP/')==1,name
        report('A tab-local offline error cleared progress. Reload recovered the same URL with a single network request and Back restored 835 px.')
    elif case=='form':
        snapshot('formCanceled','/echo',0,1,title='posted 8 bytes')
        snapshot('formAccepted','/echo',0,1,title='posted 8 bytes')
        snapshot('fromForm','/features.html?n=repost',0,0,title='Web features fixture')
        snapshot('toForm','/echo',0,1,title='posted 8 bytes')
        assert server.count('POST /echo 8 bytes application/x-www-form-urlencoded')==2,name
        for line in ['page dialogs repost-cancel: pressed Cancel','after cancel kept','page dialogs repost-again: pressed Continue','after continue undefined posted 8 bytes']:
            check(line)
        report('Two total POSTs including the original. Cancel kept the original document. Continue resubmitted once. Back and Forward added no POST.')
(base/'navigation.json').write_text(json.dumps(rows,indent=2)+'\n')
print(f'Validated {len(rows)} browser checkpoints and HTTP request logs.')
