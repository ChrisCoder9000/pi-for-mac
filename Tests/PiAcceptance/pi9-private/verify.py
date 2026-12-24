"""Audit only the isolated Pi profiles created by this suite."""
import json, sqlite3, sys
from pathlib import Path
from zipfile import ZipFile

normal, private = 'piguard-public-62742', 'piguard-private-59371'
work=Path(sys.argv[1]).resolve()
download=Path(sys.argv[2]).resolve() if len(sys.argv)>2 else work
for root in [work,download]:
    assert root.name.startswith('pi9-private.') and (root/'Tests/Scenarios/pi9-private-export.scenario').is_file()
results=work/'build/scenarios'
states=results/'pi9-private-export/checkpoints'
for stage in ['open','closed','restored']:
    checkpoint=states/stage
    for name in ['sidebar.json','data-export.md','spaces.html']:
        content=(checkpoint/name).read_text()
        assert normal in content and private not in content,(stage,name)
    for name in checkpoint.glob('*.json'):
        assert private not in name.read_text(),(stage,name.name)
    print('PASS',stage,'sidebar and both export formats')
profile=work/'build/qa/pi9-private-export-profile'
history=(profile/'Chromium/Default/History').as_uri()
with sqlite3.connect(history+'?mode=ro&immutable=1',uri=True) as db:
    for marker,required in [(normal,True),(private,False)]:
        found=db.execute('SELECT 1 FROM urls WHERE instr(url,?)>0 LIMIT 1',(marker,)).fetchone()
        assert bool(found)==required
for name in ['history.json','sidebar.json']:
    content=(profile/name).read_text()
    assert normal in content and private not in content
print('PASS normal Chromium history and Pi history')
rows=[line for line in (results/'pi9-private-search/stdout.log').read_text().splitlines() if 'Cra command bar rows privacy' in line]
assert rows and all(private not in row for row in rows)
assert any(normal in row for row in rows),'Public result missing'
print('PASS normal command bar contains public match only')
profiles=list((download/'build/qa').glob('download-incognito-stays*/profile'))
profile=profiles[0] if profiles else download/'build/qa/download-incognito-stays-profile'
with ZipFile(profile/'home/Downloads/pack.zip') as archive:
    assert archive.read('sample.txt')==b'Pi private fixture'
files=[Path(entry['path']).name for entry in json.loads((profile/'downloads.json').read_text())]
assert 'pack.zip' not in files and 'pack (1).zip' in files
print('PASS private download bytes remain and normal download history omits them')
