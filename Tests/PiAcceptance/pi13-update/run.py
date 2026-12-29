#!/usr/bin/env python3
"""Exercise Pi's real Sparkle user driver and install using temporary signed apps."""

import argparse
from contextlib import contextmanager
import ctypes
import datetime
import http.server
import json
import os
from pathlib import Path
import plistlib
import re
import runpy
import shutil
import signal
import subprocess
import tempfile
import threading
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[3]
SIGN = ROOT / 'vendor/sparkle/bin/sign_update'
DOMAIN = 'local.pi.desktop.updatetest'
CHANGE = 'Pi test changelog\nAn update from the loopback server.'
PLIST = 'Contents/Info.plist'
NOTES = 'Contents/Resources/PiChangelog.txt'
NETWORK_CASES = ('feed-unavailable', 'archive-interrupted')
CASES = ('auto', 'quit', 'notify', 'disabled', 'reject-feed', 'reject-archive') + NETWORK_CASES
CHANNEL_CASES = ('channel-default', 'channel-opt-in')


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def preview_number(version):
    match = re.fullmatch(r'0\.1\.0-pi\.([1-9][0-9]*)', version)
    require(match and int(match[1]) >= 13, 'Expected a Pi preview with the updater (13 or newer)')
    return int(match[1])


def matches_release(app, version, build):
    try:
        info = plistlib.loads((app / PLIST).read_bytes())
    except FileNotFoundError:
        # Sparkle may be swapping the staged bundle into place.
        return False
    return (info.get('CFBundleIdentifier') == DOMAIN and info.get('CFBundleShortVersionString') == version
            and info.get('CFBundleVersion') == str(build))


def until(test, reason, timeout=25):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        value = test()
        if value:
            return value
        time.sleep(0.25)
    raise RuntimeError(f'Timed out waiting for {reason}')


def disposable_key(path):
    # Sparkle accepts a base64-encoded 32-byte seed. No Keychain operations.
    return run('xcrun', 'swift', '-e', '''
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
''', path)


def build_fixture(base, app, env, version, build, url, public, notes):
    app.parent.mkdir()
    run('/bin/cp', '-cR', base, app)
    info = plistlib.loads((app / PLIST).read_bytes())
    # No registration as a URL handler, document editor or activity target.
    for field in ('CFBundleURLTypes', 'CFBundleDocumentTypes', 'NSUserActivityTypes', 'UTExportedTypeDeclarations'):
        info.pop(field, None)
    info.update(CFBundleIdentifier=DOMAIN, CFBundleShortVersionString=version,
                CFBundleVersion=str(build), CFBundleDisplayName='Pi Update Test',
                LSEnvironment=env, SUFeedURL=f'{url}/arm64.xml', SUPublicEDKey=public,
                SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=True,
                SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True,
                SUAllowsKeyRotationBeforeExtraction=False, SUSendProfileInfo=False,
                SUScheduledCheckInterval=28800)
    (app / PLIST).write_bytes(plistlib.dumps(info))
    (app / NOTES).write_text(notes)
    # Sparkle's two XPC peers must share the temporary host's test identity.
    # A release candidate's helpers still have a Developer ID signature.
    # Work only in this test's private copy. Never sign the input or use a
    # publisher key for a fixture that points at a disposable loopback feed.
    framework = app / 'Contents/Frameworks/Sparkle.framework'
    helpers = [framework / 'Versions/B/Autoupdate', framework / 'Versions/B/Updater.app']
    for target in [*helpers, framework]:
        require(target.resolve(strict=True).is_relative_to(app.resolve()), 'Unexpected Sparkle fixture path')
        run('/usr/bin/codesign', '--force', '--sign', '-', target)
    run('/usr/bin/codesign', '--force', '--sign', '-', '--entitlements', ROOT / 'resources/Cra.entitlements', app)
    run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)


def make_feed(root, url, candidate, case, key):
    other = root / 'other.key'
    if case.startswith('reject-'):
        disposable_key(other)
    archive_key = other if case == 'reject-archive' else key
    feed_key = other if case == 'reject-feed' else key
    archive = root / 'Pi.zip'
    feed = root / 'arm64.xml'
    run('/usr/bin/ditto', '-c', '-k', '--keepParent', '--zlibCompressionLevel', '0', candidate, archive)
    signature = run(SIGN, '--ed-key-file', archive_key, '-p', archive)
    run(SIGN, '--verify', '--ed-key-file', archive_key, archive, signature)
    # Exercise the release generator's actual serialization, changing only
    # the delivery URL to our local server and using disposable keys.
    generator = runpy.run_path(str(ROOT / 'scripts/pi-appcast.py'))
    info = plistlib.loads((candidate / PLIST).read_bytes())
    xml = generator['xml_bytes'](info, (candidate / NOTES).read_text(), url + '/Pi.zip',
                                 archive.stat().st_size, signature, experimental=case in CHANNEL_CASES)
    items = ET.fromstring(xml).findall('./channel/item')
    expected = 'experimental' if case in CHANNEL_CASES else None
    require(len(items) == 1 and items[0].findtext('{' + generator['SPARKLE'] + '}channel') == expected,
            'Expected one release in the requested Sparkle channel')
    feed.write_bytes(xml)
    run(SIGN, '--ed-key-file', feed_key, '--disable-signing-warning', feed)
    run(SIGN, '--verify', '--ed-key-file', feed_key, feed)
    return {'/arm64.xml': feed, '/Pi.zip': archive}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split('?', 1)[0]
        file = self.server.files.get(path)
        if file is None:
            self.send_error(404)
            return
        self.server.requests.append(path)
        if self.server.case == 'feed-unavailable' and path == '/arm64.xml':
            self.send_error(503, 'Temporary feed outage')
            return
        self.send_response(200)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Type', 'application/rss+xml' if path.endswith('.xml') else 'application/zip')
        self.send_header('Content-Length', str(file.stat().st_size))
        self.end_headers()
        with file.open('rb') as source:
            if self.server.case == 'archive-interrupted' and path == '/Pi.zip':
                # Preserve the signed size and advertised Content-Length. Closing
                # early must fail even though all bytes sent were genuine.
                chunk = source.read(min(1024 * 1024, file.stat().st_size // 2))
                self.wfile.write(chunk)
                self.wfile.flush()
                self.log_message('Transfer interrupted after %d of %d bytes', len(chunk), file.stat().st_size)
                self.close_connection = True
                return
            shutil.copyfileobj(source, self.wfile, length=1024 * 1024)


def fixture_env(root):
    home, data = root / 'home', root / 'data'
    for folder in ('Library/Preferences', 'Library/Logs/DiagnosticReports', 'Downloads', 'MarkerArc', 'MarkerDia'):
        (home / folder).mkdir(parents=True)
    data.mkdir()
    shutil.copyfile(ROOT / 'Tests/Fixtures/TwoProfiles/sidebar.json', data / 'sidebar.json')
    (data / 'settings.json').write_text(json.dumps(dict(hasSeenImportPrompt=True, toolbarDefaultMigrated=True,
                                                       restoreWindows=True, searchSuggestions=False,
                                                       autoArchiveEnabled=False)))
    (root / 'commands').touch()
    return dict(HOME=str(home), CFFIXED_USER_HOME=str(home), CRA_TEST_BACKGROUND='1',
                CRA_TEST_IGNORE_POINTER='1', CRA_COMMAND_FILE=str(root / 'commands'),
                CRA_TEST_DOWNLOADS_DIR=str(home / 'Downloads'), CRA_SYNC_ICLOUD_DIR=str(root / 'cloud'),
                CRA_ARC_DIR=str(home / 'MarkerArc'), CRA_DIA_DIR=str(home / 'MarkerDia'),
                CRA_WEBKIT_HOSTS='localhost', PI_DATA_DIR=str(data), CRA_DATA_DIR=str(data),
                CRA_TEST_PASTEBOARD='local.pi.fixture.' + root.name)


@contextmanager
def preferences(root, case):
    # macOS can use cfprefsd even with CFFIXED_USER_HOME. This is a dedicated,
    # test-only bundle ID. Never edit an existing domain or restore unrelated data.
    defaults = '/usr/bin/defaults'
    current = plistlib.loads(subprocess.check_output([defaults, 'export', DOMAIN, '-']))
    require(not current, f'Expected an unused {DOMAIN} test preferences domain')
    prefs = dict(SUHasLaunchedBefore=True, SULastCheckTime=datetime.datetime(2000, 1, 1),
                 PiUpdateTestRoot=root.name)
    if case == 'notify' or case in CHANNEL_CASES:
        prefs['SUAutomaticallyUpdate'] = False
    if case in NETWORK_CASES:
        prefs.update(SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=False)
    if case == 'channel-opt-in':
        prefs['pi.update.experimental'] = True
    if case == 'disabled':
        prefs['SUEnableAutomaticChecks'] = False
    # Cover either macOS behavior with the same configuration.
    (root / 'home/Library/Preferences' / (DOMAIN + '.plist')).write_bytes(plistlib.dumps(prefs))
    subprocess.run([defaults, 'import', DOMAIN, '-'], input=plistlib.dumps(prefs), check=True)
    try:
        yield
    finally:
        require(run(defaults, 'read', DOMAIN, 'PiUpdateTestRoot') == root.name,
                'Test preference domain changed, refusing to delete')
        run(defaults, 'delete', DOMAIN)


def check_recovery(root, app, old, build):
    require(matches_release(app, old, build) and (app / NOTES).read_text() == 'Previous release.',
            'Failed transfer changed the installed release')
    run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)
    prefs = plistlib.loads(subprocess.check_output(['/usr/bin/defaults', 'export', DOMAIN, '-']))
    require(prefs.get('SUEnableAutomaticChecks') is True and prefs.get('SUAutomaticallyUpdate') is False
            and prefs.get('PiUpdateTestRoot') == root.name, 'Update preferences changed')
    require('pi.update.pendingBuild' not in prefs and 'pi.update.seenBuild' not in prefs,
            'Failed transfer recorded a staged or installed update')
    settings = json.loads((root / 'data/settings.json').read_text())
    require(settings.get('restoreWindows') is True and settings.get('searchSuggestions') is False
            and settings.get('autoArchiveEnabled') is False, 'Browser preferences changed')
    seed = json.loads((ROOT / 'Tests/Fixtures/TwoProfiles/sidebar.json').read_text())
    actual = json.loads((root / 'data/sidebar.json').read_text())
    for key in ('spaces', 'profiles'):
        require({item['id'] for item in seed[key]} == {item['id'] for item in actual[key]},
                f'Failed transfer changed {key}')


def logged(file):
    try:
        return file.read_text(errors='replace')
    except FileNotFoundError:
        return ''


def running(pid, exe):
    # After Sparkle relaunches, the new process is not our child. Never signal
    # a PID unless it is still executing this test's own unique temporary path.
    buf = ctypes.create_string_buffer(4096)
    return (ctypes.CDLL('/usr/lib/libproc.dylib').proc_pidpath(pid, buf, len(buf)) > 0
            and Path(os.fsdecode(buf.value)).resolve() == exe.resolve())


def exercise(root, app, env, requests, case, old, new, build):
    command = root / 'commands'
    log = root / 'data/cra.log'
    exe = app / 'Contents/MacOS/Pi'
    tab = 'data:text/html,pi-updated-session'
    updated_launch = f'Cra {new} ({build + 1}) starts,'

    def send(query):
        with command.open('a') as f:
            print(query if query.startswith('cra://') else 'cra://debug?' + query, file=f)

    def saved_tab():
        sidebar = json.loads(logged(root / 'data/sidebar.json'))
        selection = logged(root / 'data/windows.json')
        return next((item['id'] for item in sidebar['items']
                     if tab in json.dumps(item) and item['id'] in selection), None)

    def tab_visible():
        start = len(logged(log))
        send('browserWindows=piTab')
        time.sleep(0.35)
        return re.search(r'browser windows piTab: kind=normal listed=1 tabs=1 open=1 ', logged(log)[start:])

    def state(phase, timeout=20):
        def read():
            start = len(logged(log))
            send('piUpdate=state')
            time.sleep(0.35)
            return re.search(r'pi update state phase=' + phase + r'\b.*', logged(log)[start:])
        line = until(read, 'updater phase ' + phase, timeout).group()
        print(line, flush=True)
        return line

    def popup(phase):
        line = state(phase)
        for field in ['visible=true', f'version={new} ', 'notes=true']:
            require(field in line, f'Expected {field} in {line}')

    def relaunch():
        return re.search(r'pid (\d+) reads commands from CRA_COMMAND_FILE', logged(log))

    process_env = {k: v for k, v in os.environ.items() if not k.startswith(('CRA_', 'PI_', 'SPARKLE_'))}
    process_env.update(env)

    def launch():
        with (root / 'browser.log').open('a') as out:
            return subprocess.Popen([exe, '--disable-background-networking',
                                     '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost'],
                                    env=process_env, stdout=out, stderr=out)

    def later():
        send('piUpdate=later')
        time.sleep(0.7)
        start = len(logged(log))
        send('piUpdate=state')
        until(lambda: re.search(r'pi update state .*visible=false', logged(log)[start:]), 'Later hiding the popup')

    def notice():
        start = len(logged(log))
        send('updateNotice=await')
        time.sleep(0.35)
        return re.search(r'update notice await: .*\(' + re.escape(new) + r'\)', logged(log)[start:])

    browser = launch()
    try:
        until(relaunch, 'the first command watcher')
        if case == 'disabled':
            time.sleep(5)
            require(not requests, 'Automatic request despite disabled checks')
            require('visible=false' in state('idle'), 'Unexpected popup despite disabled checks')
            send('cra://action/checkForUpdates')
            popup('found')
            later()
            require(requests == ['/arm64.xml'], 'Unexpected request during manual check')
            print('PASS disabled scheduled checks stayed quiet and manual check worked')
            return
        until(lambda: '/arm64.xml' in requests, 'an automatic feed request')
        if case in CHANNEL_CASES:
            if case == 'channel-default':
                time.sleep(1)
                require('visible=false' in state('idle'), 'Unexpected experimental release popup')
                send('cra://action/checkForUpdates')
                require('visible=true' in state('upToDate'), 'Default channel offered an experimental release')
                require(requests.count('/arm64.xml') >= 2, 'Expected both scheduled and manual feed requests')
                send('piUpdate=close')
                state('idle')
                print('PASS default channel ignored the signed experimental release')
            else:
                until(notice, 'experimental update notification')
                send('updateNotice=click')
                popup('found')
                later()
                print('PASS explicit opt-in offered the signed experimental release with notes')
            require('/Pi.zip' not in requests, 'Downloaded an experimental release without approval')
            require(matches_release(app, old, build), 'Unexpected experimental installation')
            return
        if case == 'reject-feed':
            time.sleep(1)
            send('cra://action/checkForUpdates')
            require('visible=true' in state('failed'), 'Rejected feed did not report failure')
            require(requests.count('/arm64.xml') >= 2, 'Expected explicit check after schedule')
            require('/Pi.zip' not in requests, 'Untrusted feed triggered an archive download')
            require(matches_release(app, old, build),
                    'An untrusted feed replaced the app')
            print('PASS rejected a feed signed with a different key before any archive request')
            return
        if case in ('auto', 'notify', 'quit') + NETWORK_CASES:
            send('cra://open?url=' + tab)
            until(tab_visible, 'selected tab before the update')
            old_tab_id = until(saved_tab, 'selected tab persisted before updating')
        if case in NETWORK_CASES:
            if case == 'feed-unavailable':
                require('visible=false' in state('idle'), 'Background outage interrupted browsing')
                send('cra://action/checkForUpdates')
                require('visible=true' in state('failed'), 'No error for HTTP 503')
                require(requests.count('/arm64.xml') >= 2 and '/Pi.zip' not in requests,
                        'Unexpected requests during feed outage')
            else:
                until(notice, 'notification before interrupted download')
                send('updateNotice=click')
                popup('found')
                require('/Pi.zip' not in requests, 'Downloaded without approval')
                send('piUpdate=install')
                until(lambda: '/Pi.zip' in requests, 'interrupted archive request')
                require('visible=true' in state('failed', 45), 'Partial download did not report failure')
            send('piUpdate=close')
            state('idle')
            send('quit=1')
            require(browser.wait(timeout=30) == 0, 'Could not quit after failed update')
            check_recovery(root, app, old, build)
            browser = launch()
            until(lambda: relaunch() and int(relaunch().group(1)) == browser.pid, 'restart after failed update')
            until(tab_visible, 'selected tab after failed update')
            require(saved_tab() == old_tab_id, 'Tab ID changed after failed update')
            require('visible=false' in state('idle'), 'Unexpected popup after failed update')
            require(matches_release(app, old, build), 'Unexpected install after failed update')
            print(f'PASS {case} left Pi signed and unchanged, retained profiles, settings and the open tab on restart')
            return
        if case == 'notify':
            until(notice, 'notification-only banner')
            send('updateNotice=click')
            popup('found')
            later()
            send('cra://action/checkForUpdates')
            popup('found')
            require('/Pi.zip' not in requests, 'Downloaded without approval')
            send('piUpdate=install')
            until(lambda: '/Pi.zip' in requests, 'the requested download')
            require('visible=true' in state('ready', timeout=90), 'Missing install button')
            print('PASS notification-only banner, Later, check again, user-approved download', flush=True)
        else:
            until(lambda: '/Pi.zip' in requests, 'an automatic archive download', 40)
        if case == 'reject-archive':
            time.sleep(4)
            send('cra://action/checkForUpdates')
            state('found')
            send('piUpdate=install')
            state('failed', 45)
            require(matches_release(app, old, build),
                    'An untrusted archive replaced the app')
            print('PASS rejected an archive signed with a different key')
            return
        if case in ('auto', 'quit'):
            until(notice, 'the ready banner', 90)
            send('updateNotice=click')
            popup('ready')
            later()
            if case == 'auto':
                send('cra://action/checkForUpdates')
                popup('ready')
            print('PASS scheduled check, background download, ready banner, notes and Later', flush=True)
        original = browser.pid
        send('quit=1' if case == 'quit' else 'piUpdate=install')
        require(browser.wait(timeout=45) == 0, 'Previous browser did not quit normally')
        if case == 'quit':
            until(lambda: matches_release(app, new, build + 1),
                  'installation on quit', 60)
            time.sleep(1)
            require(updated_launch not in logged(log), 'Pi restarted despite the user choosing quit')
            browser = launch()
            print('PASS staged update installed when the user quit Pi')
        until(lambda: relaunch() and updated_launch in logged(log), 'updated launch', 60)
        pid = int(relaunch().group(1))
        require(pid != original and running(pid, exe), 'Unexpected relaunch executable')
        require(matches_release(app, new, build + 1), 'Unexpected installed version, build or bundle ID')
        require((app / NOTES).read_text() == CHANGE, 'Missing bundled changelog after install')
        run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)
        popup('updated')
        send('piUpdate=close')
        state('idle')
        until(tab_visible, 'selected tab restored')
        require(saved_tab() == old_tab_id, 'Selected tab did not survive update')
        print('PASS restored the selected tab with the same ID')
        send('cra://action/releaseNotes')
        popup('updated')
        send('piUpdate=close')
        state('idle')
        send('cra://action/checkForUpdates')
        require('visible=true' in state('upToDate'), 'Missing up-to-date window')
        send('piUpdate=close')
        state('idle')
        print('PASS in-place signed install, real relaunch, changelog, reopen, up-to-date check')
        send('quit=1')
        until(lambda: not running(pid, exe), 'the updated browser exiting')
        browser = launch()
        until(lambda: relaunch() and int(relaunch().group(1)) == browser.pid, 'another clean launch')
        time.sleep(1)
        require('visible=false' in state('idle'), 'Unexpected changelog on repeated launch')
        print('PASS no repeated popup after restarting the updated app')
    finally:
        send('quit=1')
        try:
            browser.wait(timeout=7)
        except subprocess.TimeoutExpired:
            browser.terminate()
            browser.wait(timeout=5)
        watcher = relaunch()
        if watcher:
            pid = int(watcher.group(1))
            for _ in range(35):
                if not running(pid, exe):
                    break
                time.sleep(0.2)
            if running(pid, exe):
                os.kill(pid, signal.SIGTERM)
                until(lambda: not running(pid, exe), 'test process cleanup', 8)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--case', choices=[*CASES, *CHANNEL_CASES, 'all'], default='auto')
    parser.add_argument('--prepare-only', action='store_true', help='build and verify temporary bundles without launching')
    args = parser.parse_args()
    base = Path(os.environ.get('CRA_APP', ROOT / 'build/Pi.app'))
    require(not base.is_symlink() and base.resolve().is_relative_to(ROOT), 'Expected a local build')
    base_info = plistlib.loads((base / PLIST).read_bytes())
    require(base_info['CFBundleIdentifier'] == 'local.pi.desktop' and base_info['CFBundleExecutable'] == 'Pi',
            'Expected the Pi build')
    old = base_info['CFBundleShortVersionString']
    number = preview_number(old)
    new = f'0.1.0-pi.{number + 1}'
    cases = CASES + CHANNEL_CASES if number >= 14 else CASES
    if args.case in CHANNEL_CASES and number < 14 and not args.prepare_only:
        parser.error('Experimental channels require Pi Preview 14 or newer')
    os.umask(0o077)
    build = int(base_info['CFBundleVersion'])
    print(f'Source Pi {old} ({build}), synthetic update {new} ({build + 1})', flush=True)
    for case in (cases if args.case == 'all' else [args.case]):
        print(f'Pi update test {case}', flush=True)
        run_case(base, old, new, build, case, args.prepare_only)


def run_case(base, old, new, build, case, prepare_only):
    with tempfile.TemporaryDirectory(prefix='pi13-update.', dir=os.environ['TMPDIR']) as path, \
            http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
        root = Path(path).resolve()
        app, candidate = root / 'run/Pi.app', root / 'candidate/Pi.app'
        key = root / 'test.key'
        public = disposable_key(key)
        env = fixture_env(root)
        url = f'http://127.0.0.1:{server.server_port}'
        build_fixture(base, app, env, old, build, url, public, 'Previous release.')
        build_fixture(base, candidate, env, new, build + 1, url, public, CHANGE)
        require(matches_release(app, old, build) and matches_release(candidate, new, build + 1),
                'Unexpected test bundle metadata')
        server.files = make_feed(root, url, candidate, case, key)
        server.case = case
        server.requests = []
        print('PASS isolated signed fixture preparation', flush=True)
        if prepare_only:
            return
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with preferences(root, case):
                exercise(root, app, env, server.requests, case, old, new, build)
        except Exception:
            for log in ('data/cra.previous.log', 'data/cra.log', 'browser.log'):
                print(log, logged(root / log)[-3000:])
            raise
        finally:
            server.shutdown()


if __name__ == '__main__':
    main()
