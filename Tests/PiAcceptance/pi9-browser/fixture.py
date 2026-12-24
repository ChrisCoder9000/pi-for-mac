"""Generate two independent, held HTTP responses in the temporary scenario driver."""
from pathlib import Path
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
for suffix in ['overlap', 'overlap-reverse', 'overlap-cancel']:
    name = 'pi9-transfer-' + suffix
    folder = root / 'files' / name
    for target in ['chosen', 'profile']:
        (folder / target).mkdir(parents=True)
    order = urls[::-1] if suffix.endswith('reverse') else urls
    plan = [seed.replace('@folder@', str(folder))]
    for url, code in zip(order, 'AB'):
        plan += [url,'wait 1.5',click.replace('/b10/H', '/b10/'+code), 'expect-log B10 start '+code, 'wait 1.25']
    plan.append("""cra://debug?downloadState=both&hosts=1
cra://debug?download=pause
cra://debug?download=resume
cra://debug?download=cancel
wait 0.6
cra://debug?downloadState=retained&hosts=1
cra://debug?download=manage
wait 1.7
cra://debug?browserWindows=manager
send-A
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
