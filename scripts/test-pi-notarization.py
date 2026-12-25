"""Offline checks for Pi's notarization receipts and resuming a submission."""
from contextlib import redirect_stdout
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("notarize_pi", Path(__file__).with_name("notarize-pi.py"))
driver = importlib.util.module_from_spec(spec)
spec.loader.exec_module(driver)

PROFILE = "pi-offline-test"
JOB = "aba593c9-e1b2-4149-b43e-c338b050d20a"


class NotarizationTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.archive = Path(temp.name).resolve() / "Pi for Mac.zip"
        self.archive.write_bytes(b"fixture archive")
        self.digest = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.status = "In Progress"
        self.decision = "Accepted"
        self.timeout = False
        self.actions = []
        mock = patch.object(driver, "notary", side_effect=self.notary)
        mock.start()
        self.addCleanup(mock.stop)

    def submit(self):
        # Keep simulated submission messages out of real build logs.
        with redirect_stdout(io.StringIO()):
            return driver.notarize(self.archive, PROFILE)

    def receipt(self, kind):
        path = self.archive.with_name(f"{self.archive.name}.{kind}.json")
        return json.loads(path.read_text())

    def notary(self, profile, action, *args):
        self.assertEqual(profile, PROFILE)
        self.actions.append(action)
        if action == "submit":
            self.assertIn(str(self.archive), list(map(str, args)))
            return {"id": JOB}
        self.assertIn(JOB, args)
        if action == "wait":
            if self.timeout:
                if self.decision == "Invalid":
                    self.status = self.decision
                raise subprocess.CalledProcessError(1, ["notarytool", "wait", JOB])
            self.status = self.decision
        if action in ("info", "wait"):
            return {"id": JOB, "status": self.status}
        if action == "log":
            return {"jobId": JOB, "sha256": self.digest, "status": self.status, "issues": None}
        self.fail(f"Unexpected notary action {action}")

    def test_accepted_disk_image(self):
        self.archive = self.archive.rename(self.archive.with_suffix(".dmg"))
        self.assertEqual(self.submit(), JOB)
        self.assertEqual(self.actions.count("submit"), 1)
        self.assertIn("log", self.actions)
        self.assertEqual(self.receipt("submission")["sha256"], self.digest)
        self.assertEqual(self.receipt("log")["jobId"], JOB)

    def test_rejection_reported_after_unsuccessful_wait(self):
        self.decision = "Invalid"
        self.timeout = True
        with self.assertRaisesRegex(ValueError, "Invalid"):
            self.submit()
        self.assertEqual(self.actions[-2:], ["info", "log"])

    def test_wait_timeout_resumes_same_job(self):
        self.timeout = True
        with self.assertRaises(subprocess.CalledProcessError):
            self.submit()
        self.assertEqual(self.receipt("submission")["id"], JOB)
        self.timeout = False
        self.assertEqual(self.submit(), JOB)
        self.assertEqual(self.actions.count("submit"), 1)
        self.assertEqual(self.actions.count("wait"), 2)
        self.assertIn("log", self.actions)

    def test_wrong_log_hash(self):
        self.digest = "0" * 64
        with self.assertRaises(ValueError):
            self.submit()
        self.assertIn("log", self.actions)

    def test_rejected_submission(self):
        self.decision = "Invalid"
        with self.assertRaises(ValueError):
            self.submit()
        self.assertEqual(self.receipt("log")["status"], "Invalid")

    def test_receipt_for_changed_archive_blocks_resubmission(self):
        self.assertEqual(self.submit(), JOB)
        self.archive.write_bytes(b"changed archive")
        self.actions.clear()
        with self.assertRaises(ValueError):
            self.submit()
        self.assertEqual(self.actions, [])


if __name__ == "__main__":
    unittest.main()
