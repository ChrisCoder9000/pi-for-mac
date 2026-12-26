"""Generate two independent, held HTTP responses in the temporary scenario driver."""
from pathlib import Path
import json
import sys
root = Path(sys.argv[1]).resolve()
assert root.name.startswith("pi8-browser.")
script = root / "scripts/scenario.sh"
s = script.read_text()
assert s.count("                    time.sleep(15)") == 1
# Each 256 KiB response stops at 64 KiB until its own gate opens.
s = s.replace("                    time.sleep(15)", """                    gate = os.path.join(os.path.dirname(sys.argv[3]), "send-" + code)
                    deadline = time.monotonic() + 50
                    while not os.path.exists(gate):
                        if time.monotonic() > deadline:
                            print("B10 gate timeout " + code, flush=True)
                            break
                        time.sleep(.05)""")
s = s.replace('    wait) sleep "$2" ;;','''    send-A|send-B) touch "$OUT/$1" ;;
    wait) sleep "$2" ;;''')
script.write_text(s)
old = Path(__file__).resolve().parent.parent / 'pi8-browser/pi-transfer-profiles.scenario'
lines = old.read_text().splitlines()
seed = '\n'.join(lines[:5])
urls = [l for l in lines if l.startswith('cra://open')]
click = next(l for l in lines if l.startswith('cra://debug?cdp='))
assert len(urls) == 2 and '/b10/H' in click
def manager_controls():
    # Only the disposable single-item manager. Click visible controls through
    # Pi's test driver. No direct Chromium download API or system input.
    commands = []
    for label, action in [('paused', 'pause-or-resume'), ('resumed', 'pause-or-resume'), ('cancelled', 'cancel')]:
        for button in ['more-actions', action]:
            expression = """(()=>{
                if(location.href!=='chrome://downloads/') return 'wrong page';
                const rows=document.querySelector('downloads-manager').shadowRoot.querySelectorAll('downloads-item');
                if(rows.length!==1) return 'wrong count';
                const button=rows[0].shadowRoot.getElementById('%s');
                if(!button?.offsetHeight||button.disabled||button.hidden) return 'unavailable';
                button.click();
                return 'clicked '+button.id;
            })()""" % button
            params = json.dumps(dict(expression=' '.join(expression.split()), userGesture=True), separators=(',', ':'))
            commands += ['cra://debug?cdp=Runtime.evaluate&params='+params, 'wait 0.3']
        commands += ['wait 0.5', 'cra://debug?downloadState='+label+'&hosts=1']
    return commands

for suffix in ['overlap', 'overlap-reverse', 'overlap-cancel', 'manager', 'manager-reverse']:
    name = 'pi9-transfer-' + suffix
    folder = root / 'files' / name
    for target in ['chosen', 'profile']:
        (folder / target).mkdir(parents=True)
    order = urls[::-1] if suffix.endswith('reverse') else urls
    plan = [seed.replace('@folder@', str(folder))]
    plan += ['arg --disable-background-networking',
             'arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost']
    for url, code in zip(order, 'AB'):
        query = url.split('?n=')[1].split('&')[0]
        ready = 'until-log cra://debug?cdp=Runtime.evaluate&params={"expression":"document.readyState+location.search"} "value":"complete[?]n='+query+'"'
        plan += [url, ready, click.replace('/b10/H', '/b10/'+code), 'expect-log B10 start '+code, 'wait 1.25']
    plan.append("""cra://debug?downloadState=both&hosts=1
cra://debug?download=pause
cra://debug?download=resume
cra://debug?download=cancel
wait 0.6
cra://debug?downloadState=retained&hosts=1
cra://debug?download=manage
until-log cra://debug?cdp=Runtime.evaluate&params={"expression":"document.readyState+location.href"} "value":"completechrome://downloads/"
cra://debug?browserWindows=manager""")
    if suffix.startswith('manager'):
        plan += manager_controls()
        plan += ['send-A', 'send-B', 'expect-log Download finished from a http: address']
    else:
        plan.append("""send-A
expect-log Download finished from a http: address
wait 0.5
cra://debug?downloadState=remaining&hosts=1
cra://debug?download=pause
wait 0.8
cra://debug?downloadState=paused&hosts=1
cra://debug?download=resume
wait 0.8
cra://debug?downloadState=resumed&hosts=1""")
        if suffix.endswith('cancel'):
            plan += ['cra://debug?download=cancel', 'wait 1', 'send-B']
        else:
            plan += ['send-B', 'until-log cra://debug?downloadState=poll download state poll: running=false .*finished=2']
    plan.append("""wait 1
cra://debug?downloadState=done&hosts=1
cra://debug?libraryDownloads=done
relaunch
wait 3
cra://debug?downloadState=restarted&hosts=1
cra://debug?libraryDownloads=restarted
reject-log fault:""")
    (root/'Tests/Scenarios'/(name+'.scenario')).write_text('\n'.join(plan)+'\n')
