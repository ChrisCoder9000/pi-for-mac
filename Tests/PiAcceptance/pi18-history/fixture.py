"""Populate Pi's import spool. Inspect Chromium only after the test browser exits."""
import json
from pathlib import Path
import sqlite3
import sys
import uuid

root = Path('profile')
queue = root / 'History Import'
work = 'B0000000-0000-0000-0000-000000000001'
original = 'https://shared.example/'

def add(destination, rows):
    path = queue / f'{destination}.{str(uuid.uuid4()).upper()}.sqlite'
    with sqlite3.connect(path) as db:
        db.execute('CREATE TABLE pages (url TEXT, title TEXT, visit_count INTEGER, typed_count INTEGER, last_visit_time INTEGER)')
        db.executemany('INSERT INTO pages VALUES (?,?,?,?,?)', rows)

def read(folder):
    path = (root / 'Chromium' / folder / 'History').resolve()
    assert path.is_relative_to(root.resolve()) and path.exists(), folder
    with sqlite3.connect(path.as_uri() + '?mode=ro', uri=True) as db:
        return db.execute('''SELECT url, title, visit_count, typed_count, last_visit_time,
             (SELECT count(*) FROM visits WHERE visits.url = urls.id)
             FROM urls WHERE url LIKE 'https://%.example/%' ORDER BY url''').fetchall()

default = (original, 'Keep default', 9, 3, 13420000000200000)
other = (original, 'Keep work', 7, 2, 13420000000300000)
new = ('https://work.example/', 'New work', 4, 1, 13420000000400000)
phase = sys.argv[1]
if phase == 'setup':
    sidebar = json.loads(Path('Tests/Fixtures/TwoProfiles/sidebar.json').read_text())
    assert sidebar['profiles'][0]['id'] == work
    sidebar['profiles'][0]['name'] = 'Other'
    (root/'sidebar.json').write_text(json.dumps(sidebar))
    (root/'settings.json').write_text(json.dumps(dict(hasSeenImportPrompt=True, toolbarDefaultMigrated=True,
        showToolbar=False, autoArchiveEnabled=False, searchSuggestions=False)))
    queue.mkdir(mode=0o700)
    add('Default', [default])
    add(work, [other])
    (queue / f'Default.{str(uuid.uuid4()).upper()}.sqlite').write_bytes(b'damaged synthetic history')
else:
    assert len(list(queue.glob('*.sqlite'))) == (2 if phase == 'interrupted' else 0), phase
    actual = [read('Default'), read('Profile ' + work)]
    expected = [[(*default, 1)], [(*other, 1)]]
    if phase in ('retry', 'again'):
        expected[1].append((*new, 1))
    assert actual == expected, (phase, actual, expected)
    print(f'PASS {phase} — exact Chromium URL totals, typed counts, titles, timestamps and one aggregate visit per URL')
    if phase == 'initial':
        collision = (original, 'Do not replace', 600, 500, 13420000000600000)
        add('Default', [collision, ('https://stopped.example/', 'Stopped', 8, 4, 13420000000500000)])
        add(work, [collision, new])
