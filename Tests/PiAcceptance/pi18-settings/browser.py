"""Measure Settings with Pi's native background runner. No keyboard or mouse events."""
from pathlib import Path
import tempfile, os, plistlib, subprocess, time, sys, json, re, uuid

app, out = [Path(p).resolve() for p in sys.argv[1:3]]
lang=sys.argv[3] if len(sys.argv)>3 else "tr"
assert lang in ("tr","en")
out.mkdir(parents=True, exist_ok=True)
info=plistlib.loads((app/"Contents/Info.plist").read_bytes())
print("Build", info["CFBundleShortVersionString"], info["CFBundleVersion"], lang, flush=True)
assert 'Applications' not in app.parts and plistlib.loads((app/'Contents/Info.plist').read_bytes())['CFBundleIdentifier']=='local.pi.desktop'
panes = 'sync general profiles design/addressBar design/sidebar design/pages design/appIcon design/commandBar tabs/previews tabs/behavior tabs/newTabs tabs/views tabs/containers ai/max ai/agents shortcuts system/about system/environment system/reports privacy extensions'.split()
with tempfile.TemporaryDirectory(prefix='pi18-preferences-',dir=out) as tmp:
    root = Path(tmp)
    home = root/'home'
    (home/'Library/Logs/DiagnosticReports').mkdir(parents=True)
    (root/'Arc').mkdir()
    (root/'settings.json').write_text(json.dumps({key:True for key in ('hasSeenImportPrompt','toolbarDefaultMigrated','showToolbar','folderCards','edgeToEdgeContent','darkenWebsites','peekLinksToOtherSites','sidebarPlayer','autoPictureInPicture')}))
    commands=root/'commands'
    commands.touch()
    log=out/('settings-runtime-'+lang+'.log')
    env={k:v for k,v in os.environ.items() if not k.startswith(('PI_','CRA_'))}
    env.update(HOME=str(home),CFFIXED_USER_HOME=str(home),PI_DATA_DIR=tmp,CRA_DATA_DIR=tmp,CRA_TEST_BACKGROUND='1',CRA_L10N_LANGUAGE=lang,CRA_COMMAND_FILE=str(commands),CRA_ARC_DIR=str(root/'Arc'),CRA_STANDARD_POPUP_LISTS='',CRA_SYNC_ICLOUD_DIR=str(root/'cloud'),CRA_TEST_DOWNLOADS_DIR=str(root/'Downloads'),CRA_TEST_PASTEBOARD='pi.fixture.'+uuid.uuid4().hex)
    exe=app/'Contents/MacOS/Pi'
    def send(action):
        with commands.open('a') as f:print('cra://'+action,file=f)
    def wait(marker):
        limit=time.monotonic()+25
        while time.monotonic()<limit:
            for line in log.read_text(errors='replace').splitlines():
                if marker in line:return line[line.index(marker):]
            assert p.poll() is None,'Pi exited prematurely'
            time.sleep(.15)
        raise TimeoutError(marker)
    with log.open('w') as f:
        p=subprocess.Popen([exe,'-ApplePersistenceIgnoreState','YES','-PiClassicSettings','YES','--disable-background-networking','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'],env=env,stdout=f,stderr=subprocess.STDOUT)
        try:
            wait("launch shimmer: main0 done")
            send("debug?menuRows=Pi&label=locale")
            rows=wait("menu rows locale: ")
            assert ("Pi Hakkında" if lang=="tr" else "About Pi") in rows, rows
            send('action/settings')
            time.sleep(1)
            send("debug?windowState=initial")
            initial=wait("window state initial: settings ")
            print(initial, flush=True)
            assert "visible=1 front=1 tab=sync size=684x650" in initial
            errors=[]
            measurements=0
            for index, pane in enumerate(panes):
                label='probe'+str(index)
                send('debug?settingsPane='+pane)
                time.sleep(.65)
                send('debug?windowState='+label)
                send('debug?settingsLayout='+label)
                state=wait('window state '+label+': settings ')
                layout=wait('settings layout '+label+': ')
                print(pane,state,layout,flush=True)
                match=re.search(r': ok, (\d+) rows$', layout)
                if f'visible=1 front=1 tab={pane} size=684x650' not in state or not match:
                    errors.append(pane)
                else:
                    count=int(match.group(1))
                    if count < {'design/appIcon': 3, 'tabs/previews': 11, 'shortcuts': 100}.get(pane, 1):
                        errors.append(pane)
                    measurements+=count
            print('Observed',len(panes),'panes,', measurements, 'row measurements, exceptions',errors,flush=True)
            send("action/closeTab")
            time.sleep(1)
            send("debug?windowState=closed")
            closed=wait("window state closed: settings ")
            print(closed,flush=True)
            assert "visible=0" in closed
            send("action/settings")
            time.sleep(1)
            send("debug?windowState=reopened")
            opened=wait("window state reopened: settings ")
            print(opened,flush=True)
            assert "tab=sync size=684x650" in opened
            assert not errors,errors
            assert "fault:" not in log.read_text(errors="replace")
            print("PASS", lang, "Classic Settings, layout, close and reopen", flush=True)
        finally:
            send('debug?quit=1')
            try:p.wait(timeout=12)
            except subprocess.TimeoutExpired:p.terminate();p.wait(timeout=8)
