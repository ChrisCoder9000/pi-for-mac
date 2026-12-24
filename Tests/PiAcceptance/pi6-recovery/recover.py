"""Run with python3 -I -S recover.py /path/to/QA/Pi.app. Only Pi's own test commands control the application."""
from pathlib import Path
import http.server, json, os, plistlib, re, secrets, sqlite3, subprocess, sys, tempfile, threading, time, uuid
app=Path(sys.argv[1]).resolve()
info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
assert info['CFBundleIdentifier']=='local.pi.desktop' and info['CFBundleExecutable']=='Pi'
assert info['CFBundleShortVersionString']=='0.1.0-pi.11'
d=Path(tempfile.mkdtemp(prefix='r10.',dir=Path(__file__).parent.resolve()))
print('Synthetic directory',d.name,flush=True)
profile=d/'data';home=d/'home'
for p in (profile,home,home/'Downloads',d/'empty',home/'Library/Logs/DiagnosticReports'):p.mkdir(parents=True,exist_ok=True)
(profile/'settings.json').write_text(json.dumps(dict(hasSeenImportPrompt=True,toolbarDefaultMigrated=True,restoreWindows=True,searchSuggestions=False,autoArchiveEnabled=False)))
nonce=secrets.token_hex(5)
victim='PiFixture'+nonce
private='piPrivate'+nonce
hits=[]
class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        names={'/a':'PiWriter','/b':victim,'/'+private:'PiTemporary'}
        if self.path not in names:return self.send_error(404)
        b=('<!doctype html><meta charset=utf-8><title>'+names[self.path]+'</title><textarea id="draft"></textarea>').encode()
        self.send_response(200);self.send_header('Content-Type','text/html');self.send_header('Cache-Control','no-store');self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
        hits.append(self.path);print("Local request",self.path,flush=True)
    def log_message(self,*args):pass
class Server(http.server.ThreadingHTTPServer):
    def server_bind(self):
        import socketserver
        socketserver.TCPServer.server_bind(self)
        self.server_name,self.server_port=self.server_address
server=Server(('127.0.0.1',0),Fixture)
threading.Thread(target=server.serve_forever,daemon=True).start()
a='http://127.0.0.1:%s/a'%server.server_port
b='http://localhost:%s/b'%server.server_port
c='http://127.0.0.1:%s/%s'%(server.server_port,private)
def send(cmd):
    pos=out.stat().st_size
    with commands.open('a') as stream:stream.write('cra://'+cmd+'\n')
    time.sleep(.28)
    return pos
def wait(pattern,pos=0,limit=32):
    for _ in range(limit*10):
        log=out.read_bytes()[pos:].decode(errors='replace')
        if match:=re.search(pattern,log):
            print(match.group(0)[:170],flush=True);return
        if proc.poll() is not None:break
        time.sleep(.1)
    raise RuntimeError('No '+pattern+' in '+out.name+' (last activity '+log[-320:]+')')
def check(cmd,pattern,delay=0):
    time.sleep(delay);wait(pattern,send(cmd))
def evaluate(window,js,result):
    cmd='debug?window='+str(window)+'&cdp=Runtime.evaluate&params='+json.dumps(dict(expression=js),separators=(',',':'))
    check(cmd,re.escape('"value":"'+result+'"'))
def state(label,count):
    check('debug?browserWindows='+label,'browser windows '+label+': count='+str(count))
def audit():
    saved=(profile/'sidebar.json').read_text()
    tabs=[i['data']['tab']['_0']['url'] for i in json.loads(saved)['items'] if 'tab' in i['data']]
    assert sorted(tabs)==sorted([a,b]),tabs
    assert private not in saved and 'partial-write' not in saved
    for p in list(profile.glob('*.json'))+list(profile.glob('*.bak')):
        if p.is_file():assert private.encode() not in p.read_bytes(),p.name
    assert hits.count('/'+private)==1
for n in range(3):
    commands=d/f'commands{n}';commands.touch()
    out=d/f'log{n}.txt'
    env=dict(PATH='/usr/bin:/bin:/usr/sbin:/sbin',HOME=str(home),CFFIXED_USER_HOME=str(home),CRA_DATA_DIR=str(profile),CRA_COMMAND_FILE=str(commands),
            CRA_STANDARD_POPUP_LISTS='',CRA_TEST_BACKGROUND='1',CRA_ARC_DIR=str(d/'empty'),CRA_DIA_DIR=str(d/'empty'),
            CRA_TEST_DOWNLOADS_DIR=str(home/'Downloads'),CRA_WEBKIT_HOSTS='no-override.invalid',CRA_TEST_IGNORE_POINTER='1',CRA_HITCH_LOG=str(d/'hitch.log'))
    for key in ('TMPDIR','LANG','USER','LOGNAME','SHELL','__CF_USER_TEXT_ENCODING'):
        if key in os.environ:env[key]=os.environ[key]
    with out.open('wb') as stream:
        proc=subprocess.Popen([str(app/'Contents/MacOS/Pi')],env=env,cwd=Path(__file__).parent.resolve(),stdout=stream,stderr=subprocess.STDOUT)
    try:
        wait('reads commands from CRA_COMMAND_FILE',limit=26)
        time.sleep(2)
        if n==0:
            check('open?url='+a,'loaded 127[.]0[.]0[.]1')
            send('action/newWindow')
            time.sleep(1.5)
            check('open?url='+b,'loaded localhost')
            time.sleep(1)
            state('two',2)
            evaluate(0,"[document.title,document.querySelector('textarea').value='unfinished'].join(':')",'PiWriter:unfinished')
            evaluate(1,'document.title',victim)
            check('debug?crashedPage=first','crashed page first: none')
            check('action/taskManager','task manager: opened')
            check('debug?taskManagerEnd='+victim,'page process ended',delay=3)
            wait('task manager end '+victim+': pressed for Tab: '+victim)
            check('debug?crashedPage=failed','crashed page failed: "Tab crashed.*covers=1 face=1',delay=1)
            evaluate(0,"document.querySelector('textarea').value",'unfinished')
            check('debug?crashedPage=press&reload=1','crashed page press:')
            check('debug?crashedPage=back','crashed page back: none',delay=2)
            evaluate(1,'document.title',victim)
            evaluate(0,"document.querySelector('textarea').value",'unfinished')
            assert hits.count('/b')==2,hits
            send('action/newIncognitoWindow')
            time.sleep(2)
            state('temporary',3)
            send('dismiss')
            send('commandbar?query='+c)
            check('debug?commandBarReturn=private','loaded .incognito. .HTTP 200.',delay=1)
            send('action/closeWindow')
            time.sleep(1.5)
            state('normal',2)
        else:
            time.sleep(2)
            state('restore'+str(n),2)
            send('debug?pagesElsewhere=restored')
            check('debug?crashedPage=returned','crashed page returned: none')
            audit()
        assert 'fault:' not in out.read_text(errors='replace')
    finally:
        if proc.poll() is None:send('debug?quit=1')
        assert proc.wait(timeout=25)==0
    audit()
    if n==0:
        tmp=profile/('.sidebar.json.tmp-'+str(uuid.uuid4()).upper())
        tmp.write_bytes(b'{"partial-write":')
    print('Stage complete',n,hits,flush=True)
server.shutdown();server.server_close()
print('PASS renderer crash and two restarts')
