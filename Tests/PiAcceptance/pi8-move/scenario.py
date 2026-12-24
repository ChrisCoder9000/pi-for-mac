from pathlib import Path
import sys,json,re
origin=Path(sys.argv[1])/'Tests'/'Scenarios'
kind=sys.argv[2]
def body(name): return (origin/(name+'.scenario')).read_text()
def seed(name):
 return json.loads(next(l for l in body(name).splitlines() if l.startswith('seed sidebar')).split(' ',2)[2])
def debug(command):print('cra://debug?'+command)
def action(name):print('cra://action/'+name)
def check(pattern):print('expect-log '+pattern)
def wait(secs=1):print('wait '+str(secs))
def run(js, key='',little=False):
 command='cra://debug?cdp=Runtime.evaluate'+('&target=little' if little else '')+'&params='+json.dumps(dict(expression=js,userGesture=True,returnByValue=True),separators=(',',':'))
 if key and kind!='little':
  print('until-log '+command.replace(' ','')+' Cra cdp Runtime.evaluate .*"value":"'+re.escape(key)+'"')
 else:
  print(command)
  if key: check('Cra cdp Runtime.evaluate .*"value":"'+re.escape(key)+'"')
def edit(tab,little=False):
 run('''(document.querySelector("input").value="edit-%s",localStorage.move="source", "edit-" + location.search + "-" + document.querySelector("input").value)'''%tab,'edit-?n='+tab+'-edit-'+tab,little)
def read(tab,label,blank=False):
 run('''"%s-" + location.search + "-" + document.querySelector("input").value + "-" + (localStorage.move||"empty")'''%label,label+'-?n='+tab+'-'+('-empty' if blank else 'edit-'+tab+'-source'))
def ask(label,answer,one=False):
 title='tab' if one else 'tabs'
 print('until-log cra://debug?dialogField='+label+' dialog field '+label+': Move '+title+' to Acme\\? input=-')
 debug('answerDialog='+answer)
 wait(1)
def go(tab):
 debug('selectTab=n='+tab)
 wait(1.3)
def parent(tab,space):print('until-log cra://debug?itemParent=n='+tab+' Cra: item parent n='+tab+': '+space)
def verify():
 txt=Path('build/scenarios/pi8-move-'+kind+'/stdout.log').read_text(errors='replace')
 answers=re.findall(r'profile move: asks, (tabs?)',txt)
 expected=[] if kind=='little' else (['tab']*2 if kind=='single' else ['tabs']*2)
 assert expected==answers,(expected,answers)
 if kind in ('folder','batch','single','split'):
  menus=re.findall(r'(?:folder|tab|split) menu (?:ask|confirm|side|go) ran [^:]+: (pinned: .*?) open:',txt)
  assert len(menus)>=2,menus
  if kind=='split': assert all("n=left+n=right" in row for row in menus),menus
  elif kind=='single': assert menus[0]==menus[-1],menus
  else: assert menus[0]==menus[1],menus
 print('PASS prompt count' ,kind,len(answers))
if len(sys.argv)>3:verify();quit()
print('home\nbudget rss=1100 stalls50=100\npace 0.5')
print('arg --disable-background-networking')
print('arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost')
if kind=='little':
 print('arg --disable-backgrounding-occluded-windows\narg --disable-renderer-backgrounding')
 s=body('little-window-open-in-keeps-page')
 s=s[s.index('seed settings.json'):]
 before,after=s.split("cra://debug?key=o,31,1048576")
 print(before)
 run("""(history.pushState(null,'','?n=historyTwo'),'history-'+location.search)""",'history-?n=historyTwo',True)
 print("cra://debug?key=o,31,1048576"+after.split("# The ")[0].replace("?n=keyed","?n=historyTwo"))
 action('goBack');wait()
 run("""'checked-back-'+location.search+'-'+document.querySelector('input').value""",'checked-back-?n=keyed-typed text')
 action('goForward');wait()
 run("""'checked-forward-'+location.search+'-'+document.querySelector('input').value""",'checked-forward-?n=historyTwo-typed text')
 quit()
base=seed('tab-move-other-profile-asks')
if kind in ('folder','batch'):
 other=seed('folder-menu-move-to' if kind=='folder' else 'sidebar-pick-move-to')
 for sp in other['spaces']:
  if sp['title']=='Work':
   sp['title']='Acme'
   sp['profileID']=base['profiles'][0]['id']
 other['profiles']=base['profiles']
 base=other
 # The harness creates its loopback server after reading its seeds. Replace
 # the port in this temporary copy immediately before launching the browser.
 p=Path('scripts/scenario.sh')
 script=p.read_text()
 token='ORIGIN="http://127.0.0.1:$PORT"'
 assert script.count(token)==1
 script=script.replace(token,token+'\n'+"""sed -i '' "s@http://127.0.0.1/page.html@$PAGE@g" "$DATA/sidebar.json" """)
 p.write_text(script)
print('seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false,"autoArchiveEnabled":false}')
print('seed sidebar.json '+json.dumps(base,ensure_ascii=False))
debug('profileMoveAsks=again')
if kind=='single':
 print('cra://open?url=${PAGE}?n=draft')
 wait(1.4)
 edit('draft')
 debug('tabMenu=1&label=ask&run=Acme')
 ask('cancel','Cancel',True)
 parent('draft','Home')
 read('draft','cancelled')
 debug('tabMenu=1&label=side&run=Side')
 parent('draft','Side')
 wait()
 read('draft','side')
 debug('tabMenu=2&label=home&run=Home')
 parent('draft','Home')
 wait()
 debug('tabMenu=1&label=go&run=Acme')
 ask('confirm','Move it',True)
 parent('draft','Acme')
 wait()
 read('draft','acme',True)
elif kind=='split':
 print('cra://open?url=${PAGE}?n=left')
 wait(1.4)
 edit('left')
 action('addRightSplit')
 print('cra://navigate?url=${PAGE}?n=right')
 wait(1.5)
 edit('right')
 debug('splitMenu=1&label=ask&run=Acme')
 ask('cancel','Cancel')
 parent('left','Home')
 parent('right','Home')
 read('right','cancelled')
 action('focusPaneLeft');wait();read('left','cancelled')
 action('focusPaneRight');wait()
 debug('splitMenu=1&label=side&run=Side')
 wait(1)
 parent('right','Side')
 read('right','side')
 action('focusPaneLeft');wait();read('left','side')
 action('focusPaneRight');wait()
 debug('splitMenu=1&label=go&run=Acme')
 ask('confirm','Move them')
 parent('right','Acme')
 parent('left','Acme')
 wait()
 read('right','acme',True)
 action('focusPaneLeft');wait();read('left','acme',True)
elif kind=='folder':
 go('read-2');edit('read-2')
 go('read-1');edit('read-1')
 debug('folderMenu=1&label=ask&run=Acme')
 ask('cancel','Cancel')
 parent('read-1','Home / Reading')
 parent('read-2','Home / Reading / Nested')
 read('read-1','cancelled')
 debug('folderMenu=1&label=confirm&run=Acme')
 ask('go','Move them')
 parent('read-1','Acme / Reading')
 parent('read-2','Acme / Reading / Nested')
 go('read-1');read('read-1','confirmed',True)
 go('read-2');read('read-2','confirmed',True)
elif kind=='batch':
 go('t1');edit('t1')
 go('t2');edit('t2')
 def pick():
  debug('clickRow=B0000000-0000-0000-0000-000000000101')
  wait()
  debug('clickRow=B0000000-0000-0000-0000-000000000102&mods=1048576')
  wait()
 pick()
 debug('tabMenu=3&keep=1&label=ask&run=Acme')
 ask('cancel','Cancel')
 parent('t1','Home')
 parent('t2','Home')
 debug('todayOrder=cancel')
 check(r'today order cancel: Trip\{\S*n=g1\} \| \S*n=t1 \| \S*n=t2 \| \S*n=t3$')
 read('t1','cancelled')
 debug('tabMenu=3&keep=1&label=go&run=Acme')
 ask('confirm','Move them')
 parent('t1','Acme');parent('t2','Acme')
 go('t1');read('t1','confirmed',True)
 go('t2');read('t2','confirmed',True)
