"""Verify progress and controls before comparing bytes, owner IDs and persisted rows."""
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
if not __debug__:
    raise RuntimeError("Run with assertions enabled")
base=Path(sys.argv[1]).resolve()

def verify(suffix, info):
    name='pi9-transfer-'+suffix
    assert 'PASS '+name in (base/('case-'+suffix+'.log')).read_text().splitlines()
    folder=base/'files'/name
    browser=base/'build/scenarios'/name
    before=(browser/'cra.previous.log').read_text()
    after=(browser/'cra.log').read_text()
    server=(browser/'server.log').read_text()
    stdout=(browser/'stdout.log').read_text()
    assert not (browser/'default-folder.txt').read_text().strip()
    assert 'gate timeout' not in server
    requests=re.findall('^B10 start ([A-Z])$',server,re.M)
    info['requests']=requests
    assert requests==['A','B'],requests
    def line(log, label):
        values=[l.partition(label)[2] for l in log.splitlines() if label in l]
        assert len(values)==1,(label,len(values))
        return values[0]
    def state(label, expected, finished, running=True, log=before):
        desc=line(log,'download state '+label+': ')
        progress='running=true progress=0.250' if running else 'running=false progress=none'
        assert desc.startswith(progress+' '),(label,desc)
        assert f' finished={finished} ' in desc,(label,desc)
        rows=json.loads(desc.partition(' rows=')[2].partition(' bin=')[0])
        assert len(rows)==len(expected) and all(t.startswith(key) for t,key in zip(rows,expected)),(label,rows)
        assert json.loads(desc.partition(' hosts=')[2])==['127.0.0.1']*len(rows),(label,desc)
        info[label]={'rows':expected,'completed':finished,'running':running}
    progress='65.5/262.1 KB'
    state('both',[progress,progress],0)
    state('retained',[progress,progress],0)
    commands=re.findall('download control: (.*)$',before,re.M)
    info['commands']=commands
    manager=suffix.startswith('manager')
    cancel=manager or suffix.endswith('cancel')
    direct=[] if manager else ['pause','resume']+(['cancel'] if cancel else [])
    assert commands==['no unique active target']*3+['open profile manager']+direct,commands
    normal='Default'
    other='Profile B0000000-0000-0000-0000-000000000001'
    first,second=(other,normal) if suffix.endswith('reverse') else (normal,other)
    opened=line(stdout,'Cra browser windows manager: ')
    assert 'open=chrome://downloads/' in opened and opened.endswith(' profile='+second),opened
    info['manager']=second
    if manager:
        actions=re.findall(r'"value":"clicked ([a-z-]+)"',stdout)
        assert actions==['more-actions','pause-or-resume']*2+['more-actions','cancel'],actions
        info['actions']=actions
        state('paused',[progress,'Paused'],0)
        state('resumed',[progress,progress],0)
        state('cancelled',[progress,'Cancelled'],0)
    else:
        state('remaining',[progress],1)
        state('paused',['Paused'],1)
        state('resumed',[progress],1)
    total=1 if cancel else 2
    state('done',['Cancelled'] if cancel else [],total,False)
    state('restarted',[],0,False,after)
    for label,log in [('done',before),('restarted',after)]:
        items=line(log,'library downloads '+label+': ')
        assert items.count('report.bin: ')==total,(label,items)
    def path(owner):
        return ('chosen/' if owner==normal else 'profile/')+'report.bin'
    expected={path(first):first}
    payload={path(first):b'A'}
    if not cancel:
        expected[path(second)]=second
        payload[path(second)]=b'B'
    actual={str(p.relative_to(folder)):p for p in folder.rglob('*') if p.is_file()}
    assert actual.keys()==expected.keys(),list(actual)
    assert all(f.read_bytes()==payload[k]*262144 for k,f in actual.items())
    info['sha256']={k:sha256(f.read_bytes()).hexdigest() for k,f in actual.items()}
    history=json.loads((browser/'downloads.json').read_text())
    assert len(history)==len({v['id'] for v in history})==total
    info['history']={str(Path(v['path']).relative_to(folder)):v['profile'] for v in history}
    assert info['history']==expected,info['history']

results={}
for suffix in sys.argv[2:]:
    name='pi9-transfer-'+suffix
    record=results[name]={}
    try:
        verify(suffix,record)
        record['status']='PASS'
        record['message']=('Profile manager independently paused, resumed and cancelled the second download during an ID collision. The first file and owner survived relaunch.'
                           if suffix.startswith('manager') else
                           'Distinct rows and profile manager. Ambiguous controls blocked. The remaining transfer responded to pause and resume. Files and owners verified after relaunch.')
    except (AssertionError,ValueError,KeyError,IndexError,OSError) as exc:
        record.update(status='FAIL',message=str(exc))
    print(record['status'],'B10',name,record['message'])
(base/'transfers.json').write_text(json.dumps(results,indent=2)+'\n')
sys.exit(0 if results and all(v['status']=='PASS' for v in results.values()) else 1)
