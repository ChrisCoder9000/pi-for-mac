"""Stop only a disposable ad hoc Pi after proving partial Chromium ingestion."""
import json
import os
from pathlib import Path
import runpy
import shutil
import sqlite3
import subprocess
import tempfile
import time
import uuid

HERE = Path(__file__).resolve().parent
WORK = 'B0000000-0000-0000-0000-000000000001'
TOTAL = 70000
EARLY = 'piwakefirst'
LATE = 'piwakelast'
STAMP = int(time.time() * 1_000_000) + 11644473600000000 - 10_000_000
SHARED = 'https://shared.example/'
PREVIOUS = (SHARED, 'Unchanged', 7, 2, STAMP + 1)
OTHER = (SHARED, 'Work only', 18, 8, STAMP + 2)
MARKER = ('https://retry.example/', 'New after retry', 3, 1, STAMP + 3)

def add(queue, profile, order, rows):
    path = queue / f'{profile}.{str(uuid.UUID(int=order)).upper()}.sqlite'
    assert not path.exists()
    with sqlite3.connect(path) as db:
        db.execute('CREATE TABLE pages (url TEXT, title TEXT, visit_count INTEGER, typed_count INTEGER, last_visit_time INTEGER)')
        db.executemany('INSERT INTO pages VALUES (?,?,?,?,?)', rows)
    return path

def batch():
    yield (SHARED, 'Must not replace', 99, 89, STAMP + 5)
    yield (f'https://{EARLY}.example/', 'Begin', 11, 5, STAMP)
    for i in range(TOTAL):
        yield (f'https://bulk.example/row/{i}', f'Entry {i}', 13, 7, STAMP-i-1)
    yield (f'https://{LATE}.example/', 'End', 12, 4, STAMP-TOTAL-1)

def check_file(folder, work, retry):
    path = folder / 'History'
    assert path.is_file() and not path.is_symlink()
    with sqlite3.connect(path.as_uri() + '?mode=ro', uri=True) as db:
        assert db.execute('PRAGMA quick_check').fetchone() == ('ok',)
        actual = db.execute("""SELECT u.url, u.title, u.visit_count, u.typed_count, u.last_visit_time, COUNT(v.id), MAX(v.visit_time)
                               FROM urls u LEFT JOIN visits v ON v.url=u.id
                               WHERE u.url LIKE 'https://%.example/%' GROUP BY u.id""")
        expected = [OTHER] if work else [PREVIOUS]
        if not work:
            rows = iter(batch())
            next(rows)
            expected.extend(rows)
        if work and retry:
            expected.append(MARKER)
        todo = {row[0]: (*row, 1, row[4]) for row in expected}
        for row in actual:
            assert todo.pop(row[0], None) == row, f"Unexpected or duplicate entry in {folder.name}"
        assert not todo, f"Missing {len(todo)} entries in {folder.name}"

def test(root, session):
    store = root / 'profile'
    shutil.copytree(session['seed'], store)
    (store / 'settings.json').write_text(json.dumps(dict(hasSeenImportPrompt=True, toolbarDefaultMigrated=True,
        showToolbar=False, autoArchiveEnabled=False, searchSuggestions=False)))
    env = session['environment'](root, store, False)
    assert env['CRA_TEST_BACKGROUND'] == '1' and Path(env['PI_DATA_DIR']) == store
    tmp = root / 'tmp'
    tmp.mkdir()
    env['TMPDIR'] = str(tmp) + '/'
    queue = store / 'History Import'
    queue.mkdir(mode=0o700)
    add(queue, WORK, 1, [OTHER])
    add(queue, 'Default', 2, [PREVIOUS])
    (queue / f'Default.{str(uuid.UUID(int=3)).upper()}.sqlite').write_bytes(b'damaged synthetic file')
    bulk = add(queue, 'Default', 4, batch())
    for phase in ('interrupt', 'resume', 'again', 'final'):
        if phase == 'again':
            add(queue, WORK, 5, [(SHARED, 'Ignore', 900, 888, STAMP+10), MARKER])
            add(queue, 'Default', 6, batch())
        commands = root / f'{phase}.commands'
        commands.touch()
        log = root / f'{phase}.log'
        env.update(CRA_COMMAND_FILE=str(commands), CRA_HITCH_LOG=str(root / f'{phase}.hitches'))
        with log.open('wb') as stdout:
            child = subprocess.Popen([str(session['exe']), '--disable-background-networking',
                                      '--host-resolver-rules=MAP * ~NOTFOUND'],
                                     cwd=root, env=env, stdout=stdout, stderr=subprocess.STDOUT)
        def wait(token, start=0, seconds=25):
            until = time.monotonic() + seconds
            while child.poll() is None and time.monotonic() < until:
                text = log.read_bytes()[start:].decode(errors='replace')
                if token in text:
                    return text.split(token, 1)[1].split('\n')[0]
                time.sleep(.025)
            raise AssertionError(f'{phase} missing {token}')
        def send(command):
            start = log.stat().st_size
            with commands.open('a') as out:
                print('cra://' + command, file=out)
            return start
        def search(word):
            start = send('debug?chromiumHistory=' + word)
            return wait('chromium history ' + word + ': ', start, 8)
        try:
            wait(f'pid {child.pid} reads commands from CRA_COMMAND_FILE')
            send('open?url=data:text/html,workspace')
            time.sleep(1)
            send('action/nextSpace')
            time.sleep(1)
            send('open?url=data:text/html,other')
            time.sleep(1)
            send('action/nextSpace')
            if phase == 'interrupt':
                wait("import: a whole history the engine couldn't read")
                until = time.monotonic() + 25
                seen = False
                while bulk.exists() and time.monotonic() < until:
                    if f'https://{EARLY}.example/' in search(EARLY):
                        seen = True
                        break
                assert seen, 'Did not observe early record during delivery'
                assert search(LATE) == 'none' and bulk.exists(), 'Last record already arrived'
                # Positive observation of the early record, negative observation of
                # the final one and the unacknowledged queue file are all required.
                child.kill()
                assert child.wait(timeout=12) < 0 and bulk.exists()
                assert list(queue.glob('*.sqlite')) == [bulk]
                accepted = list(queue.glob('*.sqlite.uncommitted'))
                assert len(accepted) == 2 and all(path.stat().st_mode & 0o777 == 0o600 for path in accepted), "Acknowledgements were not retained privately"
                print('PASS Chromium reported the first URL and not the last during live handoff, then the disposable child exited with its original job intact')
                time.sleep(1)
                continue
            if phase == 'final':
                time.sleep(11)
                assert 'pages into the profile' not in log.read_text(errors='replace')
            deadline = time.monotonic() + 80
            while list(queue.glob('*.sqlite')) and time.monotonic() < deadline and child.poll() is None:
                time.sleep(.15)
            assert not list(queue.glob('*.sqlite')), f'{phase} pending history'
            assert f'https://{LATE}.example/' in search(LATE)
            send('debug?checkStore=1')
            time.sleep(1)
            send('debug?quit=1')
            assert child.wait(timeout=25) == 0
            assert not list(queue.glob('*.uncommitted')), "Acknowledgement file survived a clean shutdown"
            text = log.read_text(errors='replace')
            assert "fault:" not in text and "a whole history the engine couldn't read" not in text
            if phase == 'again':
                assert "import: 1 pages into the profile" in text and "import: 0 pages into the profile" in text
            check_file(store / 'Chromium' / 'Default', False, phase != 'resume')
            check_file(store / 'Chromium' / ('Profile ' + WORK), True, phase != 'resume')
            print(f'PASS {phase} — exact timestamps, counts, one aggregate visit per URL, profile isolation, empty queue')
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()

if __name__ == '__main__':
    if not __debug__ or 'CRA_APP' not in os.environ:
        raise SystemExit('Explicit disposable CRA_APP and enabled assertions required')
    session = runpy.run_path(str(HERE.parent / 'pi16-windows/session.py'))
    app = session['app']
    assert app.name == 'Pi.app' and 'Applications' not in app.parts and 'System' not in app.parts
    assert (app / 'Contents/MacOS/Pi').resolve() == session['exe']
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix='pi20-history-', dir='/tmp') as tmp:
        test(Path(tmp).resolve(), session)
