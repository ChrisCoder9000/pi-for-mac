"""Use the unmodified snapshot comparator on Pi and upstream controls."""
import hashlib
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys

suite = Path(__file__).resolve().parent
reference = suite.parents[1] / 'Snapshots'
prior = json.loads((suite.parent / 'pi10-visual/Preview9.json').read_text())
provenance = json.loads((suite / 'Provenance.json').read_text())
phase, run, *requested = sys.argv[1:]
work = Path(run).resolve()
groups = {
    'library-media-welcome': ['library-media-welcome'],
    'toolbar-pinned-extensions': ['toolbar-pinned-extensions', 'toolbar-pinned-developer', 'toolbar-pinned-split-pane'],
}
negatives = {
    'library-media-welcome': 'library-media-welcome',
    'toolbar-pinned-extensions': 'toolbar',
    'toolbar-pinned-developer': 'toolbar-developer',
    'toolbar-pinned-split-pane': 'toolbar-split-pane',
}

def require(ok, message):
    if not ok:
        raise SystemExit('FAIL ' + message)

def dimensions(path):
    with path.open('rb') as stream:
        header = stream.read(24)
    require(header[:8] == bytes.fromhex('89504e470d0a1a0a'), path.name + ' is not PNG')
    return list(struct.unpack('>II', header[16:24]))

def inspect(path, name):
    metadata = prior[name]
    centers = [str(glyph['center']) for glyph in metadata['ink']]
    return json.loads(subprocess.check_output([work/'inspect', path, *centers]))

def semantics(name, data, expected):
    reasons = []
    labels = (['Search Media', 'Your Media in the Library', 'the Pi Library!', 'Show Media',
               'Media never leaves your computer'] if name == 'library-media-welcome'
              else ['http://127.0.0.1:47125/page.html?n=pins'] if name == 'toolbar-pinned-developer'
              else ['127.0.0.1'])
    if any(label not in data['text'] for label in labels):
        reasons.append('Missing product label or URL')
    if [data['width'], data['height']] != [expected['width'], expected['height']]:
        reasons.append('Unexpected size')
    if data['bounds'] != [item['bounds'] for item in expected['ink']]:
        reasons.append('Unexpected control bounds or ink counts')
    return reasons

def compare(left, right, diff=None):
    command = [work/'compare-png', left, right]
    if diff is not None:
        command.append(diff)
    result = subprocess.run(command, capture_output=True, text=True)
    label = result.stdout.strip()
    match = re.fullmatch(r'(\d+) pixels differ \((\d+\.\d+) %\)', label)
    require(result.returncode in (0,1) and match, 'Invalid comparison ' + label + result.stderr[:100])
    return dict(passed=result.returncode == 0, pixels=int(match[1]), percent=match[2], result=label)

def write(name, data):
    (work/name).write_text(json.dumps(data, ensure_ascii=False, indent=2)+'\n')

def main():
    require(phase in ('prepare','report'), 'Unknown phase')
    require(requested and set(requested).issubset(groups) and len(requested)==len(set(requested)), 'Invalid scenario set')
    require(set(prior)==set(negatives)==set(provenance['fixtures']), 'Unexpected reference set')
    records = {}
    failures = []
    for case in requested:
        for name in groups[case]:
            pi = suite/('Pi9-'+name+'.png')
            staged = work/'Tests/Snapshots'/(name+'.png')
            original = reference/(name+'.png')
            source = provenance['fixtures'][name]
            measured = prior[name]
            size = [measured['width'], measured['height']]
            require(hashlib.sha256(pi.read_bytes()).hexdigest()==source['pngSHA256'], name+' changed the archived PNG')
            require(source['priorRGBA']==measured['pi9Digest'] and source['sourceRGBA']==measured['sourceDigest']
                    and source['sourceDifference']==measured['changed'], name+' inconsistent prior measurements')
            if phase == 'prepare':
                require(not staged.exists(), 'Refusing to overwrite an existing test reference')
                prior_pi = inspect(pi, name)
                prior_cra = inspect(original, name)
                require(prior_pi['digest']==measured['pi9Digest'], name+' did not match the independent Pi 9 fingerprint')
                require(prior_cra['digest']==measured['sourceDigest'], name+' original reference changed')
                require(not semantics(name, prior_pi, measured), name+' archived geometry or text changed')
                if name == 'library-media-welcome':
                    require(prior_cra['text'].replace('the Cra Library!', 'the Pi Library!')==prior_pi['text'],
                            'Library copy differs beyond the documented name')
                bad = reference/(negatives[name]+'.png')
                require(dimensions(bad)==dimensions(pi)==dimensions(original)==size, name+' wrong negative-control size')
                shutil.copyfile(pi, staged)
                positive = compare(pi, staged)
                negative = compare(staged, bad)
                require(positive['passed'] and positive['pixels']==0, name+' positive control failed')
                require(not negative['passed'], name+' negative control was accepted')
                records[name] = dict(positive=positive, negative=negative, wrongImage=bad.name,
                                     rgba=prior_pi['digest'], ink=prior_pi['bounds'], labels=prior_pi['text'])
                print('CONTROL', name, 'exact copy passed and', bad.name, 'rejected at', negative['pixels'], 'pixels')
                continue
            require(staged.read_bytes()==pi.read_bytes(), name+' staged reference changed during capture')
            image = work/'build/scenarios'/case/'snapshots'/(name+'.png')
            require(image.is_file(), name+' missing live image')
            data = inspect(image, name)
            pi_result = compare(staged, image)
            upstream = work/'Cra'
            upstream.mkdir(exist_ok=True)
            cra_result = compare(original, image, upstream/(name+'.diff.png'))
            errors = semantics(name, data, measured)
            if not pi_result['passed']:
                errors.append('Strict Pi pixel mismatch')
            if errors:
                failures.append(name+' '+', '.join(errors))
            exact = data['digest']==measured['pi9Digest']
            records[name] = dict(case=case, pi=pi_result, cra=cra_result, image=data,
                                 exactHistoricalRGBA=exact, issues=errors)
            print('PI', 'PASS' if not errors else 'FAIL', name, pi_result['result'], 'exact RGBA', exact)
            print('CRA', 'MATCH' if cra_result['passed'] else 'DIFFERENCE', name, cra_result['result'])
    if phase == 'prepare':
        write('controls.json', records)
        return
    write('results.json', records)
    changed = {k:v['cra'] for k,v in records.items() if not v['cra']['passed']}
    write('Cra/results.json', {k:v['cra'] for k,v in records.items()})
    (work/'Cra/status').write_text(('1' if changed else '0')+'\n')
    print('RAW CRA REPORT',len(changed),'of',len(records),'images outside the source threshold')
    require(not failures, ' | '.join(failures))

if __name__ == '__main__':
    main()
