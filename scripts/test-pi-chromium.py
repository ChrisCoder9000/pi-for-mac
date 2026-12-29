#!/usr/bin/env python3
"""Offline tests of the Pi engine build gates. No Chromium build or network access."""
from pathlib import Path
import contextlib
import importlib.util
import io
import os
import shutil
import signal
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('pi_chromium', Path(__file__).with_name('pi-chromium.py'))
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
layer = builder.REPO / 'engine/chromium/cra'


class BuildGate(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='pi-engine-test.')
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()

    def test_preflight_has_no_side_effects(self):
        target = self.root / 'absent'
        with patch.object(shutil, 'disk_usage', return_value=shutil.disk_usage(self.root)._replace(free=0)), \
                contextlib.redirect_stdout(io.StringIO()), self.assertRaises(SystemExit) as result:
            builder.preflight(target, self.root / 'missing')
        for message in ('Insufficient space', 'gclient', 'gn', 'autoninja'):
            self.assertIn(message, str(result.exception))
        self.assertFalse(target.exists())

    def test_refuses_unrelated_directory(self):
        keep = self.root / 'keep'
        keep.write_text('unchanged')
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(SystemExit, 'empty directory'):
            builder.preflight(self.root, self.root / 'missing')
        self.assertEqual(keep.read_text(), 'unchanged')

    def make_partial_source(self):
        depot = self.root / 'tools'
        depot.mkdir()
        for name in ('gclient', 'gn', 'autoninja'):
            tool = depot / name
            tool.touch()
            tool.chmod(0o700)
        root = self.root / 'checkout'
        src = root / 'src'
        src.mkdir(parents=True)
        (root / builder.MARKER).write_text(builder.PIN)
        # A local repository with a real tag. No remote command runs.
        def git(*args):
            subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false',
                            '-c', 'tag.gpgsign=false', '-c', 'user.name=Pi', '-c',
                            'user.email=pi@example.test', *args], cwd=src, check=True)
        git('init', '-q')
        git('config', 'remote.origin.url', builder.ORIGIN)
        main = src / 'chrome/app/chrome_main.cc'
        main.parent.mkdir(parents=True)
        main.write_text('// Chromium test fixture')
        git('add', 'chrome/app/chrome_main.cc')
        git('commit', '-qm', 'fixture')
        return root, depot, git

    def free_space(self, amount):
        return shutil.disk_usage(self.root)._replace(free=amount)

    def test_updating_the_pin_preserves_the_previous_checkout(self):
        root, depot, git = self.make_partial_source()
        git('tag', builder.PIN)
        (root / '.cra-tag').write_text(builder.PIN)
        # A second local commit represents a candidate tag, not a network build.
        candidate = '999.0.0.1'
        git('commit', '--allow-empty', '-qm', 'candidate')
        git('tag', candidate)
        git('checkout', '-q', '--detach', builder.PIN)
        with patch.object(shutil, 'disk_usage', return_value=self.free_space(65 * 10**9)), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertTrue(builder.preflight(root, depot))
            second = self.root / 'candidate'
            shutil.copytree(root, second)
            with patch.object(builder, 'PIN', candidate):
                with self.assertRaisesRegex(SystemExit, 'for this tag'):
                    builder.preflight(root, depot)
                (second / builder.MARKER).write_text(candidate)
                self.assertFalse(builder.preflight(second, depot))
                with self.assertRaisesRegex(SystemExit, 'HEAD'):
                    builder.require_pinned_source(second / 'src')
                subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', 'checkout', '-q', '--detach', candidate],
                               cwd=second / 'src', check=True)
                (second / '.cra-tag').write_text(candidate)
                self.assertTrue(builder.preflight(second, depot))
                builder.require_pinned_source(second / 'src')
            self.assertTrue(builder.preflight(root, depot))
            builder.require_pinned_source(root / 'src')

    def test_partial_source_resumes_only_after_completed_git_fetch(self):
        root, depot, git = self.make_partial_source()
        incoming = root / 'src/.git/objects/pack/tmp_pack_example'
        incoming.write_text('partial')
        with patch.object(shutil, 'disk_usage', return_value=self.free_space(12 * 1024**3)), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(SystemExit, 'fresh checkout'):
                builder.preflight(root, depot)
            git('tag', builder.PIN)
            # False means the checkout is reusable but gclient must still run.
            self.assertFalse(builder.preflight(root, depot))
            (root / '.cra-tag').write_text(builder.PIN)
            self.assertTrue(builder.preflight(root, depot))
            self.assertEqual(incoming.read_text(), 'partial')
            git('config', 'remote.origin.url', 'https://example.test/other')
            with self.assertRaisesRegex(SystemExit, 'source remote'):
                builder.preflight(root, depot)

    def test_resume_requires_workspace_ownership_and_reserve(self):
        root, depot, git = self.make_partial_source()
        git('tag', builder.PIN)
        with patch.object(shutil, 'disk_usage', return_value=self.free_space(builder.RESERVE - 1)), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(SystemExit, 'reserve'):
                builder.preflight(root, depot)
            (root / builder.MARKER).write_text('wrong tag')
            with self.assertRaisesRegex(SystemExit, 'empty directory'):
                builder.preflight(root, depot)

    def test_space_guard_blocks_launch(self):
        with patch.object(shutil, 'disk_usage', return_value=self.free_space(builder.RESERVE - 1)), \
                patch.object(subprocess, 'Popen') as launch, contextlib.redirect_stderr(io.StringIO()), \
                self.assertRaises(SystemExit) as result:
            builder.build_stage(['fixture'], root=self.root, env={})
        self.assertEqual(result.exception.code, 71)
        launch.assert_not_called()

    def test_space_guard_targets_only_its_own_stage(self):
        usage = [self.free_space(builder.RESERVE + 1), self.free_space(builder.RESERVE - 1)]
        with patch.object(shutil, 'disk_usage', side_effect=usage), patch.object(os, 'killpg') as stop, \
                patch.object(subprocess, 'Popen') as launch, contextlib.redirect_stderr(io.StringIO()), \
                self.assertRaises(SystemExit) as result:
            child = launch.return_value
            child.pid = 99999999
            child.poll.return_value = None
            child.wait.side_effect = [subprocess.TimeoutExpired('fixture', 3), 0]
            builder.build_stage(['fixture'], root=self.root, env={})
        launch.assert_called_once_with(['fixture'], env={}, start_new_session=True)
        stop.assert_called_once_with(child.pid, signal.SIGTERM)
        self.assertEqual(result.exception.code, 71)

    def test_refuses_stale_layer(self):
        mirror = self.root / 'cra'
        mirror.mkdir()
        for name in builder.BRIDGE:
            shutil.copyfile(layer / name, mirror / name)
        builder.require_bridge(self.root)
        (mirror / 'fetch.mm').write_text('old')
        with self.assertRaisesRegex(SystemExit, 'fetch.mm'):
            builder.require_bridge(self.root)

    def test_outdated_binary(self):
        old = self.root / 'unpatched'
        old.write_bytes(b'other selector\0')
        with self.assertRaisesRegex(SystemExit, 'piChecksPluginRedirects'):
            builder.engine_id(old)

    def test_capability_link_and_callback(self):
        # Compile the actual method and callback against tiny local API doubles.
        # This checks Objective-C++ ownership and delivery. A real loader and its
        # wire behavior still require the separate full Chromium loopback test.
        bridge = (layer / 'bridge.mm').read_text()
        method = bridge[bridge.index('+ (BOOL)piChecksPluginRedirects'):].split('\n}', 1)[0] + '\n}'
        source = (layer / 'fetch.mm').read_text()
        helper = source[source.index('std::set<std::unique_ptr'):source.index('void Fetch(')]
        callback = source[source.index('loader->SetOnRedirectCallback('):].split('loader, answer));', 1)[0] + 'loader, answer));'
        test = (builder.REPO / 'Tests/PiAcceptance/pi21-engine/Callback.mm.in').read_text()
        current = test.replace('@METHOD@', method).replace('@HELPER@', helper).replace('@CALLBACK@', callback)
        unit = self.root / 'test.mm'
        binary = self.root / 'test'
        command = ['xcrun', 'clang++', '-std=c++20', '-framework', 'Foundation', '-fobjc-arc',
                   '-I', str(layer), unit, '-o', binary]
        unit.write_text(current.replace('bool ChecksPluginRedirects() {', 'bool OldObject() {'))
        stale = subprocess.run(command, stderr=subprocess.PIPE, text=True)
        self.assertNotEqual(stale.returncode, 0)
        self.assertIn('Undefined symbols', stale.stderr)
        self.assertIn('ChecksPluginRedirects', stale.stderr)
        unit.write_text(current)
        subprocess.run(command, check=True)
        self.assertTrue(builder.engine_id(binary))
        subprocess.run([binary], check=True, timeout=5)

    def test_app_framework_must_match_local_build(self):
        (self.root / 'Pi.app').mkdir()
        with patch.object(builder, 'require_pinned_source'), patch.object(builder, 'require_bridge'), \
                patch.object(builder, 'engine_id', side_effect=['old', 'new']), \
                patch.object(subprocess, 'run') as invoked, self.assertRaisesRegex(SystemExit, 'does not match'):
            builder.verify(self.root, self.root / 'Pi.app')
        invoked.assert_not_called()

    def test_strict_gate_runs_raw_transport(self):
        app = self.root / 'Pi.app'
        app.mkdir()
        with patch.object(builder, 'require_pinned_source'), patch.object(builder, 'require_bridge'), \
                patch.object(builder, 'engine_id', return_value='same'), \
                patch.object(subprocess, 'run') as invoked, contextlib.redirect_stdout(io.StringIO()):
            builder.verify(self.root, app)
        signature, transport, downloads = invoked.call_args_list
        self.assertEqual(signature.args[0], ['codesign', '--verify', '--deep', '--strict', app])
        self.assertEqual(transport.kwargs['env']['CRA_APP'], str(app))
        self.assertEqual(transport.args[0][2:], [builder.REPO / 'Tests/PiAcceptance/pi20-live/transport.py'])
        self.assertTrue(transport.kwargs['check'])
        self.assertEqual(downloads.kwargs['env']['CRA_APP'], str(app))
        self.assertEqual(downloads.args[0][2:], [builder.REPO / 'Tests/PiAcceptance/pi21-download-live/run.py'])
        self.assertTrue(downloads.kwargs['check'])

    def test_invalid_host_parallelism(self):
        with patch.dict(os.environ, CRA_SWIFT_JOBS='-j 20'), self.assertRaises(SystemExit):
            builder.rebuild(self.root, self.root / 'depot', current=False)

    def test_chromium_jobs_and_incremental_bridge_targets(self):
        with patch.dict(os.environ, CRA_CHROMIUM_JOBS='0'), self.assertRaisesRegex(SystemExit, 'CRA_CHROMIUM_JOBS'):
            builder.rebuild(self.root, self.root / 'depot', current=False)
        (self.root / 'src').mkdir()
        depot = self.root / 'depot tools'
        depot.mkdir()
        driver = depot / 'autoninja'
        driver.write_text('#!/bin/bash\necho "$@"\n')
        driver.chmod(0o700)
        env = dict(os.environ, CHROMIUM_ROOT=str(self.root), DEPOT_TOOLS=str(depot),
                   CRA_ARCH='arm64', CRA_CHROMIUM_JOBS='5', CRA_CHECK_PI_BRIDGE='1')
        calls = subprocess.check_output([builder.BUILDER, 'build'], env=env, text=True).splitlines()
        self.assertEqual(calls, [
            '-C out/Cra_arm64 -j5 obj/cra/core/fetch.o obj/cra/core/downloads.o obj/cra/core/bridge.o',
            '-C out/Cra_arm64 -j5 chrome',
        ])

    def test_bootstrap_initializes_missing_or_stale_python_once(self):
        depot = self.root / 'tools with spaces'
        (depot / 'python-bin').mkdir(parents=True)
        (depot / 'python-bin/python3').touch()
        initialize = depot / 'ensure_bootstrap'
        initialize.write_text('''#!/bin/bash
set -eu
test "$DEPOT_TOOLS_UPDATE" = 0
cd "$DEPOT_TOOLS_DIR"
echo initialized >> calls
mkdir -p python/bin
touch python/bin/python3
chmod +x python/bin/python3
echo python/bin > python3_bin_reldir.txt
''')
        initialize.chmod(0o700)
        with patch.object(shutil, 'disk_usage', return_value=self.free_space(builder.RESERVE + 1)), \
                contextlib.redirect_stdout(io.StringIO()):
            for attempt in range(3):
                if attempt == 2:
                    (depot / 'python/bin/python3').unlink()
                builder.ensure_depot_python(self.root, depot, {'PATH': '/usr/bin:/bin'})
        self.assertEqual((depot / 'calls').read_text().splitlines(), ['initialized'] * 2)

    def test_bootstrap_respects_opt_out_and_checks_result(self):
        depot = self.root / 'depot'
        (depot / 'python-bin').mkdir(parents=True)
        (depot / 'python-bin/python3').touch()
        with patch.object(builder, 'build_stage') as stage, contextlib.redirect_stdout(io.StringIO()):
            builder.ensure_depot_python(self.root, depot, {'DEPOT_TOOLS_BOOTSTRAP_PYTHON3': '0'})
            with self.assertRaisesRegex(SystemExit, 'Missing executable'):
                builder.ensure_depot_python(self.root, depot, {})
            stage.assert_not_called()
            bootstrap = depot / 'ensure_bootstrap'
            bootstrap.touch()
            bootstrap.chmod(0o700)
            with self.assertRaisesRegex(SystemExit, 'still unavailable'):
                builder.ensure_depot_python(self.root, depot, {})
            stage.assert_called_once()

    def test_isolated_rebuild_plan(self):
        # Inspect orchestration only. No gclient, compiler or test app is run.
        with patch.dict(os.environ, CRA_INSTALL_DIR='/Applications', CRA_SIGN_IDENTITY='stale',
                        CRA_ENGINE_OUT='vendor/engine', CRA_GOOGLE_API_KEY='fixture', CRA_SWIFT_JOBS='2',
                        CRA_CHROMIUM_JOBS='6'), \
                patch.object(builder, 'require_pinned_source'), patch.object(builder, 'require_bridge'), \
                patch.object(builder, 'engine_id'), patch.object(builder, 'verify') as check, \
                patch.object(shutil, 'copyfile'), patch.object(subprocess, 'check_output', return_value=b''), \
                patch.object(subprocess, 'run'), patch.object(builder, 'build_stage') as invoked, \
                patch.object(subprocess, 'Popen', side_effect=AssertionError('unexpected process')), \
                contextlib.redirect_stdout(io.StringIO()):
            builder.rebuild(self.root, self.root / 'depot', current=False)
        calls = invoked.call_args_list
        self.assertEqual([c.args[0][1] for c in calls if c.args[0][0] == builder.BUILDER],
                         ['sync', 'apply', 'gen', 'build'])
        host = calls[-1]
        env = host.kwargs['env']
        self.assertEqual(env['CRA_SIGN_IDENTITY'], '-')
        self.assertEqual(env['CRA_SWIFT_JOBS'], '2')
        self.assertEqual(env['CRA_CHROMIUM_JOBS'], '6')
        self.assertEqual(env['CRA_CHECK_PI_BRIDGE'], '1')
        self.assertEqual(env['CRA_ENGINE_OUT'], str(self.root / 'src/out' / ('Cra_' + builder.CPU)))
        self.assertNotIn('CRA_INSTALL_DIR', env)
        self.assertNotIn('CRA_GOOGLE_API_KEY', env)
        self.assertTrue(host.args[0][0].is_relative_to(self.root))
        check.assert_called_once_with(self.root, host.args[0][0].parents[1] / 'build/Pi.app')


if __name__ == '__main__':
    unittest.main(verbosity=2)
