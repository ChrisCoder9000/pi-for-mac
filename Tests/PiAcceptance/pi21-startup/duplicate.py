"""Start two real Pi bundles on one disposable profile. Never use a default home."""
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time


def run(app, root):
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    assert info['CFBundleIdentifier'] == 'local.pi.desktop' and info['CFBundleExecutable'] == 'Pi'
    exe = Path('Contents/MacOS/Pi')
    copy = root / 'second/Pi.app'
    copy.parent.mkdir()
    subprocess.run(['cp', '-cRp', app, copy], check=True)
    env = {k: v for k, v in os.environ.items() if not k.startswith(('PI_', 'CRA_'))}
    home, profile, commands = root/'home', root/'profile', root/'commands'
    for folder in (home/'Downloads', profile, root/'tmp'):
        folder.mkdir(parents=True)
    commands.touch()
    (profile/'settings.json').write_text('{"hasSeenImportPrompt":true}')
    env.update(HOME=str(home), CFFIXED_USER_HOME=str(home), TMPDIR=str(root/'tmp')+'/',
               CRA_DATA_DIR=str(profile), PI_DATA_DIR=str(profile), CRA_TEST_BACKGROUND='1',
               CRA_ARC_DIR=str(root/'arc'), CRA_DIA_DIR=str(root/'dia'),
               CRA_SYNC_ICLOUD_DIR=str(root/'cloud'), CRA_COMMAND_FILE=str(commands),
               CRA_TEST_PASTEBOARD='local.pi.synthetic.duplicate.' + str(os.getpid()))
    log = root/'owner.log'
    with log.open('wb') as stream:
        owner = subprocess.Popen([app/exe, '--host-resolver-rules=MAP * ~NOTFOUND'],
                                 cwd=root, env=env, stdout=stream, stderr=subprocess.STDOUT)

    def send(command):
        with commands.open('a') as f:
            print('cra://debug?' + command, file=f)

    def wait_for(message):
        deadline = time.monotonic() + 35
        while message not in log.read_text(errors='replace'):
            if owner.poll() is not None or time.monotonic() > deadline:
                raise RuntimeError('Owner did not reach ' + message)
            time.sleep(.1)
    try:
        wait_for(f'pid {owner.pid} reads commands')
        send('checkStore=1')
        wait_for('secure dns: automatic')
        lock = profile/'Chromium/SingletonLock'
        target = os.readlink(lock)
        assert target.endswith('-' + str(owner.pid))
        before = (profile/'chromium.log').stat().st_ino
        for launch in range(2):
            session = subprocess.run([copy/exe], env=env, cwd=root, capture_output=True, timeout=15)
            assert session.returncode == 0, session.returncode
            assert f'Pi handed launch to profile owner (pid {owner.pid})'.encode() in session.stderr
            assert owner.poll() is None and os.readlink(lock) == target
            assert (profile/'chromium.log').stat().st_ino == before
            assert 'another Cra owns' not in (profile/'cra.log').read_text(errors='replace')
            print('PASS duplicate launch', launch + 1, 'kept original profile owner and log intact')
        send('quit=1')
        assert owner.wait(timeout=20) == 0
        print('PASS original owner still responds and exits normally')
    finally:
        if owner.poll() is None:
            owner.terminate()
            owner.wait(timeout=10)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='pi-duplicate-') as path:
        run(Path(sys.argv[1]).resolve(strict=True), Path(path))
