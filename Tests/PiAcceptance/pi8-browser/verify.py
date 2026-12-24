"""Check the package's own logs, persisted history, destinations, and exact file bytes."""
from hashlib import sha256
import json,re,sys
from pathlib import Path
if not __debug__:
    raise RuntimeError("Run with assertions enabled")
base=Path(sys.argv[1]).resolve()
out={}
def verify(case,result):
    name='pi-transfer-'+case
    kind=case.removesuffix('-direct')
    folder=base/'files'/name
    state=base/'build/scenarios'/name
    assert ('PASS '+name) in (base/('case-'+case+'.log')).read_text().splitlines(),'scenario harness failure'
    assert not (state/'default-folder.txt').read_text().strip(),'unexpected files in fallback destination'
    server=(state/'server.log').read_text()
    live=(state/'cra.log').read_text()
    before=(state/'cra.previous.log').read_text() if (state/'cra.previous.log').exists() else ''
    result['requests']=re.findall('^B10 start ([A-Z])$',server,re.M)
    def line(prefix,log=before):
        lines=[s.split(prefix,1)[1] for s in log.splitlines() if prefix in s]
        assert len(lines)==1, (prefix,len(lines))
        return lines[0]
    def status(label,running,finished,rows,log=before,hosts=None):
        data=line('download state '+label+': ',log)
        expected='running=true progress=0.250' if running else 'running=false progress=none'
        assert data.startswith(expected+' '), (label,data)
        assert f' finished={finished} ' in data,(label,data)
        actual=json.loads(data.split(' rows=')[1].split(' bin=')[0])
        assert len(actual)==len(rows) and all(t.startswith(key) for t,key in zip(actual,rows)),(label,actual)
        if hosts is None:
            hosts=['127.0.0.1']*len(rows)
        assert json.loads(data.split(' hosts=')[1])==hosts,(label,data)
    def library(label,rows,log=before):
        actual=line('library downloads '+label+': ',log)
        names=[row.split(': ',1)[0] for row in actual.split(' | ') if row]
        assert names==rows,(label,names)
    if kind=='handler':
        asks=[m.start() for m in re.finditer(r'page 127\.0\.0\.1 asks to open Scenario App for pitransfertest:',live)]
        assert len(asks)==2 and live.count('macOS opens pitransfertest: in Scenario App')==1,'handler count'
        assert asks[0]<live.index('dialog Open Scenario App? answered Cancel')<live.index('back cancelled:')<asks[1]<live.index('macOS opens pitransfertest: in Scenario App')<live.index('dialog Open Scenario App? answered Open Scenario App')<live.index('back confirmed:'),'handler order'
        for step in ('cancelled','confirmed'):
            assert '/page.html?n=transfers back=0 today=1' in line('back '+step+': ',live)
        return 'Cancel left the page in place. A second request reached the test handler once after Open.'
    files={str(p.relative_to(folder)):p for p in folder.rglob('*') if p.is_file()}
    result['sha256']={name:sha256(p.read_bytes()).hexdigest() for name,p in sorted(files.items())}
    result['panel']=[Path(item).name for item in re.findall(r'download save panel held: opens in (.*)$',before+'\n'+live,re.M)]
    entries=json.loads((state/'downloads.json').read_text())
    actual={str(Path(item['path']).relative_to(folder)):item['profile'] for item in entries}
    result['history']=actual
    assert len(entries)==len(actual)==len({item['id'] for item in entries}),'duplicate history records'
    assert before,'no relaunch'
    if kind=='concurrent':
        progress='65.5/262.1 KB'
        status('one',True,0,[progress])
        status('both',True,0,[progress,progress])
        status('paused',True,0,[progress,'Paused'])
        status('resumed',True,0,[progress,progress])
        status('interrupted',True,0,[progress,'Cancelled'])
        status('done',False,1,['Cancelled'])
        status('duplicate',False,2,['Cancelled'])
        assert re.findall('download control: (.*)$',before,re.M)==['pause','resume','cancel'],'controls'
        library('survivor',['report.bin'])
        library('duplicate',['report (1).bin','report.bin'])
        expected={'chosen/report.bin':'A','chosen/report (1).bin':'C'}
        expected_requests=list('ABC')
        message='Two concurrent transfers at 25%, pause, resume, cancel, then same-name retry. Two unique files survived restart with matching bytes.'
    elif kind=='ask':
        library('awaiting',[])
        status('saved',False,1,[])
        status('declined',False,1,[])
        for label in ('saved','declined'):
            library(label,['approved.bin'])
        library('final',['approved.bin'],live)
        expected={'shifted/approved.bin':'D'}
        expected_requests=list('DEG')
        settings=json.loads((state/'settings.json').read_text())['downloadLocations']['Default']
        assert settings['askWhereToSave'] and Path(settings['lastSaveFolder'])==folder/'shifted','last save location'
        message='The save prompt switched folders, remembered the choice across restart and saved only the approved transfer.'
    elif kind=='move':
        status('before',False,1,[])
        library('before',['report.bin'])
        status('restarted',False,0,[],live)
        library('restarted',[],live)
        status('fallback',False,1,[],live)
        library('fallback',['report.bin'],live)
        assert not (folder/'chosen').exists(),'failed to relocate the original directory'
        expected={'retired/report.bin':'H','shifted/report.bin':'J'}
        expected_requests=list('HJ')
        message='Moving the configured directory preserved the first file. After restart the missing path fell back to the disposable Downloads directory.'
    elif kind in ('profiles','reverse'):
        expected={'chosen/report.bin':'H','profile/report.bin':'I'}
        expected_requests=list('HI' if kind=='profiles' else 'IH')
        message='Two profiles preserved identical filenames in different destinations with separate history ownership and distinct payloads.'
    elif kind=='failure':
        for label in ('broken','later'):
            status(label,False,0,['Failed to Download'])
            library(label,[])
        assert 'B10 cut F' in server
        status('recovery',False,1,['Failed to Download'])
        library('recovery',['report.bin'])
        expected={'chosen/report.bin':'J'}
        expected_requests=['F']*result['requests'].count('F')+['J']
        message='An interrupted HTTP response failed without a completed row. Recovery saved only the intact file.'
    else:
        raise ValueError(case)
    if case in ('concurrent','ask','failure'):
        assert re.search(r'permission card: .*download multiple files.*pressed Allow',before),'multiple-download question'
    for filename,letter in expected.items():
        assert filename in files, ('missing',filename)
        payload=files[filename].read_bytes()
        assert payload==bytes([ord(letter)])*262144, ('wrong content',filename)
    result['verified_payloads']=expected
    assert result['requests']==expected_requests,('unexpected HTTP requests after relaunch',result['requests'])
    assert sorted(files)==sorted(expected),('unexpected file list',sorted(files))
    if kind=='move':
        assert actual.get('shifted/report.bin')=='Default',('fallback history',actual)
        return message
    assert actual=={key:('Profile B0000000-0000-0000-0000-000000000001' if key.startswith('profile/') else 'Default') for key in expected},('history ownership',actual)
    assert result['panel']==(['chosen','shifted','shifted'] if kind=='ask' else []),('save prompts',result['panel'])
    status('restarted',False,0,[],live)
    library('restarted',list(reversed([Path(path).name for path in expected])),live)
    return message
for label in sys.argv[2:]:
    result=out['pi-transfer-'+label]={}
    try:
        result['message']=verify(label,result)
        result['status']='PASS'
    except (AssertionError,ValueError,KeyError,IndexError,OSError) as exc:
        result['message']=str(exc)
        result['status']='FAIL'
    print(result['status'],'B10','pi-transfer-'+label,result['message'])
(base/'transfers.json').write_text(json.dumps(out,indent=2)+'\n')
sys.exit(0 if out and all(value['status']=='PASS' for value in out.values()) else 1)
