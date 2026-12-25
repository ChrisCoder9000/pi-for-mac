"""Exercise the storage checker on inert temporary bundles with framework symlinks."""
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest


CHECKER = Path(__file__).with_name("verify-pi-storage.py")
CRA = b"Cra Safe Storage\0"
PI = b"Pi Safe Storage\0"


class StorageCheck(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name) / "Pi.app"
        contents = self.app / "Contents"
        self.host = contents / "MacOS/Pi"
        self.host.parent.mkdir(parents=True)
        self.info = contents / "Info.plist"
        self.info.write_bytes(plistlib.dumps({"CFBundleExecutable": "Pi"}))
        framework = contents / "Frameworks/Cra Framework.framework"
        self.engine = framework / "Versions/159/Cra Framework"
        self.engine.parent.mkdir(parents=True)
        (framework / "Versions/Current").symlink_to("159")
        (framework / "Cra Framework").symlink_to("Versions/Current/Cra Framework")
        self.host.write_bytes(b"Dia Safe Storage\0Arc Safe Storage\0" + CRA + CRA)
        self.engine.write_bytes(b"Endpoint Verification Safe Storage\0" + CRA)

    def check_policy(self, policy, expected_error=None):
        result = subprocess.run([sys.executable, CHECKER, "--policy", policy, self.app],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1 if expected_error else 0, result.stderr)
        if expected_error:
            self.assertIn(expected_error, result.stderr)
        return result

    def test_preview_warns_and_production_rejects_shared_name(self):
        result = self.check_policy("preview")
        self.assertIn("shares the Cra service name", result.stderr)
        self.check_policy("production", "production requires Pi Safe Storage")

    def test_production_name_requires_both_binaries(self):
        self.engine.write_bytes(PI)
        self.check_policy("production", "host: Cra Safe Storage, engine: Pi Safe Storage")
        self.host.write_bytes(PI)
        self.check_policy("production")
        self.check_policy("preview", "preview requires Cra Safe Storage")

    def test_ambiguous_names_fail_closed(self):
        for path, role in [(self.host, "host"), (self.engine, "engine")]:
            with self.subTest(role=role):
                path.write_bytes(PI + CRA)
                self.check_policy("preview", f"expected one known service in {role}")
                path.write_bytes(CRA)

    def test_unknown_partial_and_stock_names_are_rejected(self):
        self.host.write_bytes(b"Other Safe Storage\0FakeCra Safe Storage\0Cra Safe Storage")
        self.check_policy("preview", "expected one known service in host, found []")
        for name in ("Chrome Safe Storage", "Chromium Safe Storage"):
            with self.subTest(name=name):
                self.host.write_bytes(name.encode() + b"\0")
                self.engine.write_bytes(self.host.read_bytes())
                self.check_policy("preview", f"found {name}")

    def test_missing_and_external_frameworks_are_rejected(self):
        self.engine.unlink()
        self.check_policy("preview", "Pi storage check failed")
        external = self.app.parent / "External"
        external.write_bytes(CRA)
        self.engine.symlink_to(external)
        self.check_policy("preview", "inside the app")

    def test_host_must_be_the_app_executable(self):
        self.info.write_bytes(plistlib.dumps({"CFBundleExecutable": "Other"}))
        self.check_policy("preview", "CFBundleExecutable")


if __name__ == "__main__":
    unittest.main()
