from pathlib import Path
import json, sys, zipfile

home = Path(sys.argv[1])
for mode in ['hidden', 'visible']:
    reviewed = {str(f.relative_to(home / mode)): f.read_bytes() for f in (home / mode).rglob('*') if f.is_file()}
    with zipfile.ZipFile(home / (mode + '.zip')) as archive:
        members = {n.split('/', 1)[1]: archive.read(n) for n in archive.namelist() if not n.endswith('/')}
    assert len(reviewed) == 13 and reviewed == members, (reviewed.keys(), members.keys())
    assert all("SECRET" not in name and b"SECRET" not in body for name, body in members.items())
    assert not any('escape' in name for name in members)
    assert ("fixture.invalid" in members['pages.txt'].decode()) == (mode == 'visible')
    for file in ('pages.txt', 'cra.log', 'chromium.log'):
        body = members[file].decode()
        assert 'pi://history/… chrome://history/…' in body
        assert 'task manager end (redacted)' in body
        if mode == 'hidden':
            assert '2001:db8' not in body and 'cher.invalid' not in body
        else:
            assert '[2001:db8:0:1::a]:8080' in body and 'bücher.invalid' in body
    assert all(b"CONTROL" in body for name, body in members.items() if name not in {'summary.txt','gpu.json'})
    for file, site in [('perf.json', b'trace.invalid'), ('perf/hang-1.json', b'past.invalid')]:
        assert (site in members[file]) == (mode == 'visible')
        json.loads(members[file])
    gpu = json.loads(members['gpu.json'])
    assert gpu['ok'] and gpu['note'] == 'token=(redacted)' and gpu['row'] == 'task manager end (redacted)'
    summary = members['summary.txt'].decode()
    for control in ['Chromium 154.0.0','Secure DNS: secure','Fixture Mac','Proxy:', '1 proxy extensions',
                    'webRequestBlocking','off in 1 profiles','1 answered','"memberName" : true']:
        assert control in summary, control
    print(f'PASS R06 {mode} ZIP matched all 13 previewed files byte for byte, retained safe summary data, and excluded private content and filenames.')

for mode in ['exclude-en', 'exclude-tr']:
    reviewed = {str(f.relative_to(home / mode)): f.read_bytes() for f in (home / mode).rglob('*') if f.is_file()}
    with zipfile.ZipFile(home / (mode + '.zip')) as archive:
        members = {n.split('/', 1)[1]: archive.read(n) for n in archive.namelist() if not n.endswith('/')}
    assert members == reviewed and set(members) == {'summary.txt', 'perf/hang-1.json'}
    assert b'min (Pi)' in members['summary.txt'] and b'min (Cra)' not in members['summary.txt']
    assert all(b"SECRET" not in body for body in members.values())
    print(f'PASS F12 {mode} excluded 11 files including both crash reports, kept only the two selected files byte for byte.')
