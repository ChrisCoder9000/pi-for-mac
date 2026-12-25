#!/usr/bin/env python3
"""Prepare or notarize a signed Pi candidate. Never install, publish or update a feed."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import time
from uuid import UUID

SCRIPTS = Path(__file__).resolve().parent
RELEASES = SCRIPTS.parent / "build/pi-developer-id"
pi = runpy.run_path(str(SCRIPTS / "pi-appcast.py"))
require = pi["require"]
NAME = "Pi-for-Mac-arm64"


def sha256(path):
    with path.open("rb") as stream:
        return pi["digest"](stream).hex()


def write_json(path, data):
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n")
    tmp.replace(path)


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def notary(profile, action, *args):
    cmd = ["xcrun", "notarytool", action, *args, "--keychain-profile", profile]
    if action != "log":
        cmd += ["--output-format", "json"]
    return json.loads(run(*cmd, stdout=subprocess.PIPE).stdout)


def notarize(archive, profile):
    """Resume using the original submission bytes, even after stapling changes the output."""
    receipt = archive.with_name(archive.name + ".submission.json")
    digest = sha256(archive)
    if receipt.exists():
        saved = json.loads(receipt.read_text())
        require(saved["sha256"] == digest, f"{archive.name} changed after submission. Use a new build.")
        job = str(UUID(saved["id"]))
        print(f"Resuming {archive.name} ({job})", flush=True)
    else:
        print(f"Submitting {archive.name} to Apple", flush=True)
        result = notary(profile, "submit", archive, "--no-wait")
        job = str(UUID(result["id"]))
        write_json(receipt, {"id": job, "sha256": digest})
        print(f"Saved submission {job}", flush=True)

    info = notary(profile, "info", job)
    if info["status"] == "In Progress":
        print("Waiting for Apple. Re-run the same command after an interruption.", flush=True)
        try:
            info = notary(profile, "wait", job, "--timeout", "2h")
        except subprocess.CalledProcessError:
            # A terminal rejection can also make the wait command fail.
            info = notary(profile, "info", job)
            if info["status"] == "In Progress":
                raise
    require(info["status"] != "In Progress", f"{job} is still in progress")
    log = notary(profile, "log", job)
    log_path = archive.with_name(archive.name + ".log.json")
    write_json(log_path, log)
    require(info["status"] == log["status"] == "Accepted",
            f"Apple returned {info['status']} for {job}. Review {log_path}")
    require(str(UUID(log["jobId"])) == job and log["sha256"].lower() == digest == sha256(archive),
            f"Apple's receipt does not match {archive.name}")
    print(f"Accepted {archive.name} ({len(log.get('issues') or [])} issues). See {log_path}", flush=True)
    return job


def check_app(app):
    run(SCRIPTS / "verify-pi-developer-id.sh", app)
    return pi["app_metadata"](app)[0]


def check_ticket(target):
    run("xcrun", "stapler", "validate", target)
    if target.suffix == ".app":
        run("spctl", "--assess", "--type", "execute", "--verbose=4", target)
        if shutil.which("syspolicy_check"):
            run("syspolicy_check", "distribution", target)
    else:
        run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature",
            "--verbose=4", target)


def staple_copy(source, target):
    # Keep the submitted originals immutable. Only promote fully verified copies.
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
            copy = Path(tmp) / target.name
            run("ditto", source, copy)
            for attempt in range(4):
                try:
                    run("xcrun", "stapler", "staple", copy)
                    break
                except subprocess.CalledProcessError:
                    if attempt == 3:
                        raise
                    time.sleep(10 * (attempt + 1))
            check_ticket(copy)
            copy.rename(target)
    else:
        check_ticket(target)


def pack_zip(app, archive):
    if not archive.exists():
        with tempfile.TemporaryDirectory(dir=archive.parent) as tmp:
            temp_zip = Path(tmp) / archive.name
            run("ditto", "-c", "-k", "--keepParent", app, temp_zip)
            pi["verify_archive"](temp_zip, app)
            temp_zip.rename(archive)
    else:
        pi["verify_archive"](archive, app)


def check_dmg(dmg, app, fingerprint):
    run("codesign", "--verify", "--strict", "-R=certificate leaf = H\"" + fingerprint + "\"", dmg)
    run("hdiutil", "verify", "-quiet", dmg)
    pi["verify_archive"](dmg, app)


def process(build, profile):
    folder = RELEASES / build
    source = folder / "Pi.app"
    work = folder / "notary"
    output = folder / "dist"
    fingerprint = os.environ.get("PI_DEVELOPER_ID_SHA1", "")
    require(re.fullmatch(r"[a-fA-F0-9]{40}", fingerprint), "Set PI_DEVELOPER_ID_SHA1 first.")
    require(source.is_dir() and not source.is_symlink(), f"Missing signed candidate {source}")
    work.mkdir(exist_ok=True)
    with (work / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        metadata = check_app(source)
        require(metadata["CFBundleVersion"] == build, "Incorrect Pi build folder")
        upload = work / "Pi-submission.zip"
        pack_zip(source, upload)
        print(f"Verified {upload} (SHA-256 {sha256(upload)})", flush=True)
        if not profile:
            print("Local checks complete. Supply --keychain-profile to submit to Apple.")
            return

        app_job = notarize(upload, profile)
        app = work / "Pi.app"
        staple_copy(source, app)
        require(check_app(app) == metadata, "Stapled app metadata changed")
        # Only the stapled ticket may differ, including on a resumed run.
        submitted, stapled = pi["manifest"](source), pi["manifest"](app)
        ticket = "Pi.app/Contents/CodeResources"
        if ticket not in submitted:
            stapled.pop(ticket, None)
        require(stapled == submitted, "Stapled app does not match the submission")
        signed_dmg = work / (NAME + ".dmg")
        if not signed_dmg.exists():
            run("bash", SCRIPTS / "package-pi.sh", app, work)
        check_dmg(signed_dmg, app, fingerprint)
        dmg_job = notarize(signed_dmg, profile)
        output.mkdir(exist_ok=True)
        dmg = output / signed_dmg.name
        staple_copy(signed_dmg, dmg)
        check_dmg(dmg, app, fingerprint)
        archive = output / (NAME + ".zip")
        pack_zip(app, archive)
        # Verify the ticket survives the same ZIP extraction users get.
        with tempfile.TemporaryDirectory(dir=work) as tmp:
            run("ditto", "-x", "-k", archive, tmp)
            extracted = Path(tmp) / "Pi.app"
            check_ticket(extracted)
            run("codesign", "--verify", "--deep", "--strict", extracted)
        shutil.copytree(work / "Licenses", output / "Licenses", dirs_exist_ok=True)
        shutil.copy2(work / "Read Me.txt", output)
        sums = {p.name: sha256(p) for p in (dmg, archive)}
        for name, digest in sums.items():
            (output / (name + ".sha256")).write_text(f"{digest}  {name}\n")
        (output / "SHA256SUMS.txt").write_text("".join(f"{h}  {n}\n" for n, h in sums.items()))
        run("shasum", "-a", "256", "-c", "SHA256SUMS.txt", cwd=output)
        write_json(work / "verified.json", {"build": build, "app": app_job, "dmg": dmg_job, "sha256": sums})
        print(f"Verified notarized Pi packages in {output}. Nothing was published.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", help="Numeric CRA_BUILD passed to build-local.sh --developer-id")
    parser.add_argument("--keychain-profile", help="Submit to Apple with this notarytool profile")
    args = parser.parse_args()
    if not re.fullmatch(r"[1-9][0-9]*", args.build):
        parser.error("Expected a numeric build")
    process(args.build, args.keychain_profile)


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Pi notarization stopped. {error}")
