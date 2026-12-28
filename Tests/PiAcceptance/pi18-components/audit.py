#!/usr/bin/env python3
"""Read-only inventory of a Pi macOS bundle. No target code is launched."""
import argparse
import csv
import hashlib
import html
import io
import json
from pathlib import Path
import plistlib
import re
import subprocess as sp
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("--source-ref", help="Source tag or commit for a historical build")
args = parser.parse_args()
app, out = args.app.resolve(), args.output.resolve()
if not (app / "Contents/MacOS/Pi").is_file() or out == app or app in out.parents:
    parser.error("Provide a built Pi.app and a separate output directory")
out.mkdir(parents=True, exist_ok=True)
issues, reviews = [], []


def write(name, columns, rows):
    with (out / (name+".csv")).open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(columns.split("|"))
        writer.writerows(rows)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inspect(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        magic = stream.read(4)
        h.update(magic)
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return magic.hex(), h.hexdigest()


def run(*cmd):
    return sp.check_output(cmd, cwd=ROOT, text=True).strip()


inputs = ["resources", "scripts/fetch-engine.sh", "scripts/fetch-sparkle.sh", "scripts/build.sh",
          "LICENSE", "brand/arc-icons/LICENSE", "engine/chromium/patches/ungoogled/LICENSE", "Sources"]
if args.source_ref:
    ref = run("git", "rev-parse", "--verify", args.source_ref+"^{commit}")
    data = sp.check_output(["git", "archive", ref, "--", *inputs], cwd=ROOT)
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        source = {f.name: archive.extractfile(f).read() for f in archive if f.isfile()}
else:
    ref = "working tree at " + run("git", "rev-parse", "HEAD")
    source = {}
    for item in inputs:
        path = ROOT / item
        for f in path.rglob("*") if path.is_dir() else [path]:
            if f.is_file() and not f.is_symlink() and f.name != ".DS_Store":
                source[str(f.relative_to(ROOT))] = f.read_bytes()

# The selected build inputs are copies, render inputs or source references, never
# an assertion that the compiler embedded all their code or data.
write("Build inputs", "Source|Bytes|SHA256",
      [(name, len(data), sha(data)) for name, data in sorted(source.items())])
expected = {}
for path in source:
    if re.match(r"resources/(fonts|browsers|licenses|l10n|live-folder-plugins|web|blocklist)/", path):
        if path not in {"resources/blocklist/domains.txt", "resources/blocklist/filters.txt"}:
            expected[path[10:]] = path
    if path in ("resources/Cra.sdef", "resources/Pi-Space-Reader.html", "resources/PiChangelog.txt",
                "resources/PiModels.json"):
        expected[path[10:]] = path
    if re.fullmatch(r"resources/app-icons/(arcade|landscape|canary|candy|colorful|early-birds|fluted-glass|hologram|neon|schoolbook)\.png", path):
        expected[path[10:]] = path
expected.update({
    "licenses/Pi-and-Cra.txt": "LICENSE",
    "licenses/Sparkle.txt": "resources/dmg/pi/Sparkle.txt",
    "licenses/Upstream-icons-MIT.txt": "brand/arc-icons/LICENSE",
    "licenses/ungoogled-Chromium.txt": "engine/chromium/patches/ungoogled/LICENSE",
})
for notice in ("Inconsolata", "Ionicons", "Feather", "browser-logos"):
    expected.setdefault("licenses/"+notice+".txt", "resources/licenses/"+notice+".txt")
expected.setdefault("blocklist/NOTICE.txt", "resources/blocklist/NOTICE.txt")
references = []
for path, data in sorted(source.items()):
    if not path.endswith((".swift", ".js", ".html", ".sdef", ".mm", ".m")):
        continue
    for line, text in enumerate(data.decode(errors="replace").splitlines(), start=1):
        for phrase in re.findall(r"(?i)\b(?:Arc\.app|company\.thebrowser\.[\w.]+|(?:[\w.-]+\.)?(?:arc\.net|thebrowser\.company|thebrowsercompany\.com))\b", text):
            references.append((path, line, phrase, text.strip()[:190]))
            if re.search(r"https?://(?:[\w.-]+\.)?(?:arc\.net|thebrowser\.company|thebrowsercompany\.com)\b", text, re.I):
                reviews.append(f"Check possible service URL in {path} line {line}")
write("Arc references", "Input|Line|Term|Context", references)

R = "Contents/Resources/"
F = "Contents/Frameworks/"
engine = source["scripts/fetch-engine.sh"].decode()
sparkle = source["scripts/fetch-sparkle.sh"].decode()
version = re.search(r"ENGINE_VERSION:-([0-9.]+)", engine)[1]
release = re.search(r"if \[ .* = (engine-[\d.-]+) \]", engine)[1]
sv = re.search(r'SPARKLE_VERSION="([\d.]+)"', sparkle)[1]
cpu = {"arm64":"arm64", "x86_64":"x64"}[run("lipo", "-archs", app / "Contents/MacOS/Pi")]
pins = [
    (f"cra_framework_{cpu}.tar.xz", release, re.search(cpu+r"\) expected=(\w{64})", engine)[1]),
    (f"Sparkle-{sv}.tar.xz", sv, re.search(r"SPARKLE_SHA256:-([a-f0-9]{64})", sparkle)[1])
]
archives = []
for filename, revision, pin in pins:
    path = ROOT / "LocalDependencies" / filename
    actual = inspect(path)[1] if path.exists() else ""
    if not actual:
        reviews.append("Missing local source archive for "+filename)
    elif actual != pin:
        issues.append("Digest mismatch in "+filename)
    archives.append((filename, revision, pin, actual))
write("Pinned archives", "Local input|Revision|Pin|Local SHA256", archives)
files, digests, bundles, links, privacy, natives, dependencies = [], {}, [], [], [], [], []
arc = re.compile(r"(?i)(?:^|/)(?:Arc|The Browser Company)(?:$|[ ./])|company\.thebrowser\.")
frameworks = {"Cra Framework.framework":"engine", "Sparkle.framework":"sparkle"}
for path in sorted(app.rglob("*")):
    name = str(path.relative_to(app))
    if path.is_symlink():
        target = path.resolve()
        ok = app in target.parents and target.exists()
        links.append((name, str(path.readlink()), ok))
        if not ok or arc.search(str(target.relative_to(app)) if ok else ""):
            issues.append("Inspect broken, external or Arc link "+name)
        continue
    if not path.is_file():
        continue
    magic, digest = inspect(path)
    digests[name] = digest
    native = magic in {"cffaedfe", "cefaedfe", "feedface", "feedfacf", "cafebabe", "cafebabf"}
    component = "Pi / Cra"
    if name.startswith(F):
        component = name[len(F):].split("/")[0]
        if component not in frameworks:
            issues.append("Unknown framework "+component)
    if path.name == "Info.plist" or path.suffix == ".xcprivacy":
        plist = plistlib.loads(path.read_bytes())
        if path.name == "Info.plist":
            fields = [plist.get(key, "") for key in ("CFBundleIdentifier", "CFBundleExecutable", "CFBundleShortVersionString", "CFBundleVersion")]
            bundles.append((name, *fields))
            if any(arc.search(str(value)) for value in fields[:2]):
                issues.append("Arc identity in "+name)
        for key, value in plist.items():
            if path.suffix == ".xcprivacy" or key.endswith("UsageDescription") or key in ("SUFeedURL", "NSAppTransportSecurity"):
                privacy.append((name, key, json.dumps(value, ensure_ascii=False)))
    if native:
        natives.append(name)
        if arc.search(name):
            issues.append("Arc native file "+name)
        if component == "Pi / Cra" and path.name not in {"Pi", "CraPluginHost", "CraPinchHelper", "CraDockTile"}:
            issues.append("Unexpected local executable "+name)
        # cctools treats trailing parentheses as an archive member name.
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "executable"
            binary.symlink_to(path)
            loads = run("otool", "-L", binary)
        for line in loads.splitlines():
            if "(compatibility version" not in line:
                continue
            lib = line.strip().split(" (compatibility version")[0]
            category = "system" if lib.startswith(("/System/", "/usr/lib/")) else "relative" if lib.startswith("@") or lib == "./" + path.name else "external"
            dependencies.append((name, lib, category))
            if arc.search(lib) or category == "external":
                issues.append("Review dependency "+lib+" in "+name)
    files.append((name, component, "Mach-O" if native else path.suffix or "data", path.stat().st_size, digest))
write("Package files", "Bundle path|Component|Type|Bytes|SHA256", files)
write("Bundle identities", "Plist|Identifier|Executable|Version|Build", bundles)
write("Links", "Link|Target|Exists in app", links)
write("Native libraries", "Binary|Load name|Location", dependencies)
write("Privacy declarations", "Plist|Key|Value", privacy)

# Universal Sparkle is thinned and the engine is re-signed. Compare the
# architecture-specific LC_UUIDs, not the whole signed binaries.
def uuids(binary):
    return set(re.findall(r"UUID: ([0-9A-Fa-f-]+ \(\w+\))", run("dwarfdump", "-u", binary)))


native_rows = []
for name in natives:
    ids = uuids(app / name)
    check = "compiled locally"
    original = ""
    if name.startswith(F):
        short = name[len(F):]
        original = ROOT / "vendor" / frameworks.get(short.split("/")[0], "unknown") / short
        if original.is_file():
            check = "UUID match" if ids and ids.issubset(uuids(original)) else "different"
            if check == "different":
                issues.append("Unexpected native UUID: "+name)
        else:
            reviews.append("Missing vendor binary: "+name)
            check = "vendor unavailable"
        original = str(original.relative_to(ROOT))
    native_rows.append((name, "; ".join(sorted(ids)), original, check))
write("Native identities", "Binary|UUIDs|Upstream cache|Check", native_rows)

for component, revision in zip(frameworks, [version, sv]):
    if not any(path.startswith(F+component+"/") and path.endswith("/Resources/Info.plist") and ver == revision
               for path, _, _, ver, _ in bundles):
        issues.append("Version mismatch or missing framework: "+component)
manifest = []
for item, path in sorted(expected.items()):
    origin = sha(source[path]) if path in source else "no source"
    actual = digests.get(R+item, "")
    result = "match" if origin == actual else "different" if actual else "missing"
    manifest.append((R+item, path, result, origin, actual))
    if result != "match":
        issues.append(f"{item} {result}")
    if item.startswith("fonts/") and item not in ("fonts/Inconsolata-Medium.ttf", "fonts/Ionicons.ttf"):
        reviews.append("Check font source and terms for "+item)

for path, owner, kind, _, digest in files:
    if path.startswith(R):
        relative = path[len(R):]
        if relative in expected:
            continue
        label = "scripts/build.sh"
        origin, result = "", "generated"
        if relative in ("AppIcon.icns", "Assets.car", "app-icons/segments-glass.png"):
            label = "scripts/compile-app-icon.sh"
        elif relative.startswith("brand/"):
            renamed = {"brand/cra-mark@2x.png":"segments", "brand/cra-mark-mono.png":"mono"}
            label = R+"app-icons/"+renamed.get(relative, "unexpected")+".png"
            origin = digests.get(label, "missing")
        elif re.fullmatch(r"app-icons/(segments|original|midnight|violet|mono)\.png", relative):
            label = path[:-4]+"-glass.png"
            origin = digests.get(label, "missing")
        elif re.fullmatch(r"app-icons/(?:segments|original|midnight|violet|mono)(?:-(?:glass|sand|midnight|violet|silver|forest|coral|amber|blue))?(?:\.png|\.prefPane/Contents/(?:Info\.plist|Resources/Assets\.car|_CodeSignature/CodeResources))", relative):
            label = "scripts/layered-app-icons.sh"
        elif relative.endswith(".lproj/InfoPlist.strings"):
            label = "scripts/l10n.py"
            # Regenerate the literal permission strings from the packaged
            # language table and the selected source's usage descriptions.
            strings = app / R / "l10n" / Path(relative).parent / "Localizable.strings"
            translated = plistlib.loads(sp.check_output(["plutil", "-convert", "xml1", "-o", "-", strings]))
            prompts = plistlib.loads(source["resources/Info.plist"])
            lines = ['"'+k+'" = '+json.dumps(translated[v], ensure_ascii=False)+';\n'
                     for k, v in prompts.items() if k.endswith("UsageDescription") and translated.get(v)]
            origin = sha("".join(lines).replace("Cra ", "Pi ").encode())
        elif relative in (".engine-source", ".sparkle-version"):
            label = "development copy marker"
        else:
            issues.append("Unexpected top-level resource "+relative)
            result = "unexpected"
    elif path.startswith(F) and owner in frameworks and kind != "Mach-O":
        result = "vendor"
        if path.endswith(("Info.plist", "CodeResources")):
            continue
        label = "vendor/"+frameworks[owner]+"/"+path[len(F):]
        original = ROOT / label
        if path.endswith("/Resources/app.icns") and frameworks[owner] == "engine":
            label = R+"AppIcon.icns"
            origin = digests.get(label, "missing")
        elif original.is_file():
            origin = inspect(original)[1]
        else:
            origin = ""
            result = "vendor unavailable"
            reviews.append("Check vendored file "+label)
    else:
        continue
    if not args.source_ref and result == "generated" and not origin:
        candidates = []
        if label == "scripts/compile-app-icon.sh":
            candidates = [ROOT / "build/app-icon" / Path(relative).name]
        elif label == "scripts/layered-app-icons.sh":
            candidates = sorted((ROOT / "build/layered-app-icons").glob("*/"+relative[len("app-icons/"):]))
        elif label == "development copy marker":
            candidates = [ROOT / ("vendor/engine/.cra-source" if relative == ".engine-source" else "vendor/sparkle/VERSION")]
        for candidate in candidates:
            if candidate.is_file():
                label = str(candidate.relative_to(ROOT))
                origin = inspect(candidate)[1]
                if digest == origin:
                    break
    if origin:
        result = "match" if origin == digest else "different"
        if result == "different":
            issues.append(f"{path} differs from {label}")
    manifest.append((path, label, result, origin, digest))
write("Resource checks", "Bundle path|Expected source|Check|Expected SHA256|Packaged SHA256", manifest)

notices = []
for resource, path in sorted(expected.items()):
    if resource.startswith("licenses/") or resource.endswith("NOTICE.txt"):
        side = app.parent/"Licenses"/resource.replace("Pi-and-Cra.txt","Pi-and-Cra-MIT.txt").split("/")[-1]
        sibling = inspect(side)[1] if side.is_file() else ""
        original = sha(source[path]) if path in source else "no source"
        notices.append((path, resource, original, digests.get(R+resource, ""), sibling))
        if sibling and sibling != original:
            issues.append("Adjacent notice differs from source "+resource)
write("Notices", "Source|App resource|Source SHA256|Packaged SHA256|Adjacent Licenses folder SHA256 if present", notices)

pak = app / F / "Cra Framework.framework" / "Versions" / version / "Resources/resources.pak"
credits = json.loads(run("node", HERE/"credits.cjs", pak))
rows = []
for product in credits["html"].split('<div class="product">')[1:]:
    title = re.search(r'<span class="title">(.*?)</span>', product, re.S)
    url = re.search(r'<span class="homepage"><a href="(.*?)"', product)
    pre = re.search(r'<pre>(.*?)</pre>', product, re.S)
    if not (title and pre and pre[1].strip()):
        issues.append("Incomplete Chromium credit")
        continue
    text = html.unescape(pre[1]).encode()
    rows.append((credits["id"], html.unescape(title[1]), html.unescape(url[1]) if url else "", len(text), sha(text)))
if not rows:
    issues.append("No Chromium credits found")
write("Chromium credits", "Resource ID|Project|URL|Notice bytes|Decoded notice SHA256", rows)

reviews += [
    "Browser marks: verify separate artwork terms, especially Ardia and Yab. The upstream snapshot does not give revisions for every logo.",
    "Live Folder plug-in SVGs: source copies match the project when reported, but independent artwork provenance is unrecorded.",
    "Cra.sdef is a compatibility dictionary. Review provenance of its definitions separately from the absence of an Arc executable.",
    "Inspect compiled assets and third-party credits for completeness. Matching files and notices do not establish redistribution terms."
]
summary = {
    "source": ref, "build": next(b[3:] for b in bundles if b[0] == "Contents/Info.plist"),
    "files":len(files), "native_files":len(natives), "uuid_matches":sum(row[-1]=="UUID match" for row in native_rows), "bundle_plists":len(bundles), "links":len(links),
    "resource_checks":len(manifest), "matches":sum(r[2]=="match" for r in manifest),
    "generated":sum(r[2]=="generated" for r in manifest), "arc_reference_lines":len(references),
    "notices_expected":len(notices), "notices_matched":sum(r[2]==r[3] for r in notices),
    "chromium_credits":len(rows), "privacy_entries":len(privacy),
    "privacy_manifests":sum(f[0].endswith(".xcprivacy") for f in files),
    "discrepancies":issues, "review":reviews
}
report = json.dumps(summary, indent=2)
(out/"summary.json").write_text(report+"\n")
print(report)
raise SystemExit(1 if issues else 0)
