from pathlib import Path
import os,json,sys
home=Path(os.environ["HOME"])
assert home==Path.cwd()/"data/home", "Run from run.sh in a disposable profile"
sidebar=json.loads(Path("Tests/Fixtures/TwoProfiles/sidebar.json").read_text())
profile=sidebar["profiles"][0]["id"]
trial="A0000000-0000-0000-0000-000000000003"
fixture=json.loads(Path("play.json").read_text())
sidebar["spaces"].append(fixture["spaces"][2])
sidebar["spaces"][-1].pop("profileID",None)
sidebar["spaceOrder"].append(trial)
sidebar["items"] += [i for i in fixture["items"] if i["id"] in [v for k,v in sidebar["spaces"][-1].items() if k.endswith("ContainerID")]]
settings={"hasSeenImportPrompt":True,"toolbarDefaultMigrated":True,"searchSuggestions":False,"downloadLocations":{"Default":{"folder":str(home/"default-dir")},profile:{"folder":str(home/"work-dir")}},"autoArchiveEnabled":True,"autoArchive":"sevenDays","profileAutoArchive":{profile:"thirtyDays"}}
if len(sys.argv)==1:
 print("budget rss=1200 stalls50=100\npace 0.25\nhome")
 print("arg --disable-gpu")
 print("arg --disable-renderer-backgrounding")
 print("arg --disable-backgrounding-occluded-windows")
 print("arg --disable-background-timer-throttling")
 print("arg --disable-background-networking")
 print("arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost")
 print("seed sidebar.json",json.dumps(sidebar))
 print("seed settings.json",json.dumps(settings))
files={}
def test(index,tag,who,create=False):
 sid=sidebar["spaceOrder"][index]
 title=sidebar["spaces"][index]["title"]
 interval="sevenDays" if who=="default" else "thirtyDays"
 print("cra://open?url=$"+"{PAGE}?n="+tag+"&space="+sid)
 print("expect-log GET /page[.]html[?]n="+tag+" HTTP")
 print("cra://debug?oldTabsCard="+tag)
 print("expect-log old tabs card "+tag+": .* in "+title+"; .*archive "+interval+"$")
 expr="document.cookie='u10="+who+";max-age=86400;path=/';" if create else ""
 expr+="const{elt}={elt:document.createElement('a')};elt.href='data:text/plain,'+encodeURIComponent(document.cookie);elt.download='"+tag+".txt';document.body.appendChild(elt);elt.click();elt.remove();document.cookie"
 ready="if(location.search!=='?n="+tag+"'||document.readyState!=='complete'||window.sent)return;window.sent=true;"
 expr="(()=>{"+ready+expr+";fetch('/u10/"+tag+"',{method:'POST'})})()"
 params=json.dumps({"expression":expr,"userGesture":True},separators=(',',':'))
 print("until-log cra://debug?cdp=Runtime.evaluate&params="+params+" POST /u10/"+tag+" ")
 print("wait 1")
 files[home/(who+"-dir")/(tag+".txt")]="u10="+who
def scenario():
 print("wait 2")
 test(0,"primary","default",True)
 test(1,"office","work",True)
 test(2,"before","default")
 print("cra://debug?spaceProfile=Work&space=Play")
 print("expect-log space profile Play: Work$")
 print("wait 3")
 test(2,"swapped","work")
 print("wait 2")
 print("relaunch")
 print("wait 1")
 test(2,"reopened","work")
 test(0,"personal","default")
 test(1,"colleague","work")
 print("wait 1")
if len(sys.argv)>1:
 import contextlib,io
 with contextlib.redirect_stdout(io.StringIO()): scenario()
 actual={f:f.read_text() for d in ["work-dir","default-dir"] for f in (home/d).glob("*.txt")}
 for path,text in actual.items():print(path.relative_to(home),text)
 assert files==actual,(files,actual)
 print("PASS 7 exact downloads, cookie contents, timer readbacks and live reassignment with restart.")
else: scenario()
