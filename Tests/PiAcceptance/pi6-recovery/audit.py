"""After recover.py succeeds, pass the synthetic directory printed by it."""
import json,re,sqlite3,sys
from pathlib import Path
d=Path(sys.argv[1]).resolve();root=Path(__file__).parent.resolve()
assert d.parent==root and d.name.startswith('r10.')
data=d/'data'
logs=[(d/f'log{i}.txt').read_text(errors='replace') for i in range(3)]
assert all('Cra quits' in log for log in logs)
assert sum(log.count('page process ended (') for log in logs)==1
assert all('task manager end ' not in log and 'page process ended (' not in log for log in logs[1:])
assert sum(log.count('pressed for Tab: PiFixture') for log in logs)==1
assert logs[0].count('"value":"unfinished"')==2
for i in [1,2]:
    rows=re.findall(f'browser windows restore{i}: kind=normal listed=1 tabs=2 open=1 ',logs[i])
    assert len(rows)==2,rows
    opened=re.findall(f'browser windows restore{i}: kind=normal space=.*? open=(\\S+) page=1',logs[i])
    assert len(opened)==2 and len(set(opened))==2,opened
    assert not any('piPrivate' in u for u in opened)
    for host in ('localhost','127.0.0.1'):
        assert logs[i].count('loaded '+host+' (HTTP 200)')==1,(i,host)
    assert 'loaded (incognito)' not in logs[i]
wins=json.loads((data/'windows.json').read_text())['windows']
tabs={i['id']:i['data']['tab']['_0']['url'] for i in json.loads((data/'sidebar.json').read_text())['items'] if 'tab' in i['data']}
assert len(wins)==len(tabs)==2
assert not any(w.get('isIncognito') for w in wins)
assert {w['selectedTabPerSpace'][1] for w in wins}==set(tabs)
assert len(list(data.glob('.sidebar.json.tmp-*')))==1
assert not list(data.glob('*.corrupt*'))
total=0
for hist in (data/'Chromium').glob('*/History'):
    if not hist.is_file() or data not in hist.resolve().parents:continue
    with sqlite3.connect(hist.as_uri()+'?mode=ro&immutable=1',uri=True) as db:
        urls={row[0] for row in db.execute('select url from urls')}
        assert all('piPrivate' not in url for url in urls)
        total+=len(set(tabs.values())&urls)
assert total>=2,total
print('PASS Exactly one renderer ended. Two normal windows restored twice with distinct original selections. No crash replay, duplicate tab or private marker in browser history.')
