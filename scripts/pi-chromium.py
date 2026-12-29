#!/usr/bin/env python3
"""Build a native Pi test app with the patched Chromium engine in a dedicated directory.

Run with no arguments for a read-only preflight. See engine/chromium/Pi.md.
"""
import argparse
import filecmp
import mmap
import os
from pathlib import Path
import platform
import re
import shutil
import signal
import subprocess
import sys
import tempfile

REPO = Path(__file__).resolve().parents[1]
BUILDER = REPO / 'scripts/build-chromium.sh'
PIN = re.search(r'CHROMIUM_TAG:-([0-9.]+)', BUILDER.read_text())[1]
VERSION = re.search(r'CRA_VERSION=([\w.-]+)', (REPO / 'build-local.sh').read_text())[1]
ARCH = platform.machine()
CPU = 'x64' if ARCH == 'x86_64' else ARCH
MARKER = '.pi-engine-tag'
ORIGIN = 'https://chromium.googlesource.com/chromium/src.git'
FRESH_BYTES = 45_000_000_000
RESERVE = 6 * 1024**3
FRAMEWORK = Path('Contents/Frameworks/Cra Framework.framework/Cra Framework')
BRIDGE = ('BUILD.gn', 'fetch.h', 'fetch.mm', 'downloads.h', 'downloads.mm', 'bridge.mm')
CAPABILITY = b'piChecksPluginRedirects\0'


def has_source_objects(src):
    """Only completed Git objects are reusable. A partial incoming pack is not."""
    git_dir = src / '.git'
    if not git_dir.is_dir() or git_dir.is_symlink():
        return False
    # Even a partial clone must not contact a remote during preflight.
    env = dict(os.environ, GIT_OPTIONAL_LOCKS='0', GIT_NO_LAZY_FETCH='1', GIT_ALLOW_PROTOCOL='')

    def git(*args):
        return subprocess.run(['git', '--git-dir', git_dir, *args], env=env,
                              text=True, capture_output=True)

    if git('config', '--local', '--get', 'remote.origin.url').stdout.strip() != ORIGIN:
        raise SystemExit('Expected the Chromium source remote in the dedicated workspace.')
    tag = 'refs/tags/' + PIN
    return all(git('cat-file', '-e', tag + suffix).returncode == 0
               for suffix in ('^{commit}', ':chrome/app/chrome_main.cc'))


def preflight(root, depot):
    """Report all missing inputs before creating a checkout or invoking depot_tools."""
    problems = []
    volume = next(p for p in (root, *root.parents) if p.exists())
    if not volume.is_dir() or not os.access(volume, os.W_OK):
        problems.append('Choose a writable build directory.')
    if platform.system() != 'Darwin' or ARCH not in ('arm64', 'x86_64'):
        problems.append('Build on a Mac using the native CPU architecture.')
    if root.is_relative_to(REPO) or REPO.is_relative_to(root):
        problems.append('Keep the Chromium workspace separate from the Pi checkout.')
    tag = root / MARKER
    owned = not tag.is_symlink() and tag.is_file() and tag.read_text().strip() == PIN
    if root.is_dir() and any(root.iterdir()) and not owned:
        problems.append('Use an empty directory or a workspace created by this command for this tag.')
    src = root / 'src'
    if any(path.is_symlink() for path in (src, src / '.git', src / 'cra')):
        problems.append('The checkout and its cra layer must stay in the dedicated workspace.')
    reusable = owned and not problems and shutil.which('git') and has_source_objects(src)
    tag_file = root / '.cra-tag'
    current = bool(reusable and tag_file.is_file() and tag_file.read_text().strip() == PIN
               and (src / 'chrome/app/chrome_main.cc').is_file())
    free = shutil.disk_usage(volume).free
    print(f'Chromium {PIN} · {CPU} · {root}')
    print(f'{free / 1e9:.1f} GB free. Estimated fresh checkout and build footprint is 45 GB.')
    if reusable:
        print('Pinned source objects are present. ' +
              ('Sync and hooks completed.' if current else 'Resume sync and hooks before applying patches.'))
    elif free < FRESH_BYTES:
        problems.append('Insufficient space for a fresh checkout and build.')
    if free < RESERVE:
        problems.append('The build volume has less than the 6 GiB free-space reserve.')
    for tool in ('gclient', 'gn', 'autoninja'):
        if not (depot / tool).is_file() or not os.access(depot / tool, os.X_OK):
            problems.append(f'Missing executable {depot / tool}')
    for tool in ('git', 'rsync', 'xcrun', 'xcodebuild', 'codesign'):
        if not shutil.which(tool):
            problems.append(f'Missing {tool}')
    patches = REPO / 'engine/chromium/patches'
    for line in (patches / 'series').read_text().splitlines():
        name = line.partition('#')[0].strip()
        if name and not (patches / name).is_file():
            problems.append(f'Missing patch {name}')
    if problems:
        raise SystemExit('\n'.join('BLOCKED ' + problem for problem in problems))
    subprocess.run(['xcrun', '--sdk', 'macosx', '--show-sdk-version'], check=True)
    if current:
        require_pinned_source(src)
    return current


def require_pinned_source(src):
    if not (src / '.git').exists():
        raise SystemExit(f'Missing Chromium checkout at {src}')

    def revision(ref):
        return subprocess.check_output(['git', 'rev-parse', '--verify', ref], cwd=src, text=True).strip()

    if revision('HEAD') != revision('refs/tags/' + PIN + '^{commit}'):
        raise SystemExit('Chromium HEAD does not match the pinned tag.')


def require_bridge(src):
    for name in BRIDGE:
        copy = src / 'cra' / name
        source = REPO / 'engine/chromium/cra' / name
        if not copy.is_file() or not filecmp.cmp(source, copy, shallow=False):
            raise SystemExit(f'Stale or missing Chromium bridge input {name}')


def engine_id(binary):
    """Check the engine itself. Swift also contains the selector and is not proof."""
    if not binary.is_file() or not binary.stat().st_size:
        raise SystemExit(f'Missing engine binary {binary}')
    with binary.open('rb') as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
        if data.find(CAPABILITY) == -1:
            raise SystemExit('The engine has no piChecksPluginRedirects selector. Rebuild before testing.')
    uuids = subprocess.check_output(['xcrun', 'dwarfdump', '--uuid', binary], text=True)
    found = re.findall(r'^UUID: ([\da-fA-F-]+) \(([^)]+)\)', uuids, re.M)
    if len(found) != 1 or found[0][1] != ARCH:
        raise SystemExit(f'Expected a native, single-architecture {ARCH} engine.')
    return found[0][0]


def verify(root, app):
    if app.name != 'Pi.app' or 'Applications' in app.parts or not app.is_dir():
        raise SystemExit('Choose the isolated Pi.app produced by rebuild.')
    src = root / 'src'
    require_pinned_source(src)
    require_bridge(src)
    engine = src / 'out' / ('Cra_' + CPU) / 'Cra.app' / FRAMEWORK
    built = engine_id(engine)
    if engine_id(app / FRAMEWORK) != built:
        raise SystemExit('The bundled framework does not match the local Chromium build.')
    print(f'Linked Chromium framework UUID {built}', flush=True)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
    # This script verifies an ad hoc local Pi identity and launches only a
    # disposable profile. Always run the full redirect case on the raw bridge.
    subprocess.run([sys.executable, '-uIBS', REPO / 'Tests/PiAcceptance/pi20-live/transport.py'],
                   env={**os.environ, 'CRA_APP': str(app)}, check=True)
    # Chromium reuses numeric download IDs across profiles. Verify both
    # bridge targeting and the saved ownership list after an immediate quit.
    subprocess.run([sys.executable, '-uIBS', REPO / 'Tests/PiAcceptance/pi21-download-live/run.py'],
                   env={**os.environ, 'CRA_APP': str(app)}, check=True)
    print(f'PASS linked framework, restricted session redirects and download ownership in {app}')


def check_space(root):
    free = shutil.disk_usage(root).free
    if free < RESERVE:
        print(f'Stopping to protect the 6 GiB reserve. {free} bytes free. '
              'Free space before resuming the same workspace.', file=sys.stderr, flush=True)
        raise SystemExit(71)


def build_stage(command, *, root, env):
    """Watch only this invocation's child group so other builds are untouched."""
    check_space(root)
    child = subprocess.Popen(command, env=env, start_new_session=True)

    def interrupted(signum, frame):
        raise SystemExit(128 + signum)

    previous = signal.signal(signal.SIGTERM, interrupted)
    try:
        while True:
            try:
                status = child.wait(timeout=3)
                break
            except subprocess.TimeoutExpired:
                check_space(root)
        if status:
            raise subprocess.CalledProcessError(status, command)
        check_space(root)
    finally:
        signal.signal(signal.SIGTERM, previous)
        if child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                child.wait()
            except ProcessLookupError:
                child.wait()


def ensure_depot_python(root, depot, env):
    """gn uses depot_tools' Python even if gclient ran with updates disabled."""
    if env.get('DEPOT_TOOLS_BOOTSTRAP_PYTHON3') == '0' or not (depot / 'python-bin/python3').is_file():
        return
    stamp = depot / 'python3_bin_reldir.txt'

    def ready():
        directory = stamp.read_text().strip() if stamp.is_file() else ''
        python = depot / directory / 'python3'
        return directory and python.is_file() and os.access(python, os.X_OK)

    if ready():
        return
    bootstrap = depot / 'ensure_bootstrap'
    if not bootstrap.is_file() or not os.access(bootstrap, os.X_OK):
        raise SystemExit(f'Cannot initialize depot_tools Python. Missing executable {bootstrap}')
    print('Initializing depot_tools before building Chromium.', flush=True)
    build_stage([bootstrap], root=root, env=dict(env, DEPOT_TOOLS_DIR=str(depot), DEPOT_TOOLS_UPDATE='0'))
    if not ready():
        raise SystemExit(f'depot_tools Python is still unavailable. Check {stamp}.')


def rebuild(root, depot, current):
    jobs = os.getenv('CRA_SWIFT_JOBS', '3')
    engine_jobs = os.getenv('CRA_CHROMIUM_JOBS')
    if not re.fullmatch(r'[1-9][0-9]{0,2}', jobs):
        raise SystemExit('CRA_SWIFT_JOBS must be a positive job count up to 999.')
    if engine_jobs is not None and not re.fullmatch(r'[1-9][0-9]{0,2}', engine_jobs):
        raise SystemExit('CRA_CHROMIUM_JOBS must be a positive job count up to 999.')
    root.mkdir(exist_ok=True, parents=True)
    if not (root / MARKER).exists():
        (root / MARKER).write_text(PIN + '\n')
    env = {k: v for k, v in os.environ.items() if not k.startswith(('CRA_', 'PI_', 'ENGINE_'))}
    env.update(CHROMIUM_ROOT=str(root), DEPOT_TOOLS=str(depot), CHROMIUM_TAG=PIN, CRA_ARCH=CPU,
               CRA_CHECK_PI_BRIDGE='1')
    if engine_jobs is not None:
        env['CRA_CHROMIUM_JOBS'] = engine_jobs
    src = root / 'src'
    ensure_depot_python(root, depot, env)
    if not current:
        build_stage([BUILDER, 'sync'], root=root, env=env)
    require_pinned_source(src)
    build_stage([BUILDER, 'apply'], root=root, env=env)
    require_bridge(src)
    for step in ('gen', 'build'):
        build_stage([BUILDER, step], root=root, env=env)
    output = src / 'out' / ('Cra_' + CPU)
    engine_id(output / 'Cra.app' / FRAMEWORK)

    # Keep both the previous local Pi.app and the pinned vendor engine intact.
    host = Path(tempfile.mkdtemp(prefix='host-', dir=root))
    print(f'Isolated Pi checkout {host}', flush=True)
    files = subprocess.check_output(['git', 'ls-files', '-z'], cwd=REPO)
    files += subprocess.check_output(['git', 'ls-files', '-z', '--others', '--exclude-standard',
                                      '--', 'Sources', 'Packages', 'resources', 'scripts'], cwd=REPO)
    subprocess.run(['rsync', '-a', '--from0', '--files-from=-', './', host], cwd=REPO,
                   input=files, check=True)
    sparkle = REPO / 'LocalDependencies/Sparkle-2.10.0.tar.xz'
    if sparkle.is_file():
        (host / 'LocalDependencies').mkdir(exist_ok=True)
        shutil.copyfile(sparkle, host / 'LocalDependencies' / sparkle.name)
    # build-local.sh deliberately unsets CRA_ENGINE_OUT. Invoke the lower-level
    # builder directly and check that its signed output retained our engine.
    env.update(CRA_ENGINE_OUT=str(output), CRA_ARCH=ARCH, CRA_BUNDLE_ID='local.pi.desktop',
               CRA_VERSION=VERSION, CRA_SIGN_IDENTITY='-', CRA_SWIFT_JOBS=jobs)
    build_stage([host / 'scripts/build.sh', 'debug'], root=root, env=env)
    verify(root, host / 'build/Pi.app')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', nargs='?', choices=['preflight', 'rebuild', 'verify'], default='preflight')
    parser.add_argument('--root', type=Path, default=Path.home() / 'pi-chromium.noindex')
    parser.add_argument('--depot', type=Path,
                        default=os.getenv('DEPOT_TOOLS', str(Path.home() / 'cef-build.noindex/depot_tools')))
    parser.add_argument('--app', type=Path, help='Pi.app built by this command, for verify only')
    args = parser.parse_args()
    root, depot = args.root.expanduser().resolve(), args.depot.expanduser().resolve()
    if args.action == 'verify':
        if not args.app:
            parser.error('verify requires --app')
        verify(root, args.app.expanduser().resolve())
        return
    if args.app:
        parser.error('--app is only valid for verify')
    current = preflight(root, depot)
    if args.action == 'rebuild':
        rebuild(root, depot, current)
    else:
        print('PASS preflight. No checkout or build was started.')


if __name__ == '__main__':
    main()
