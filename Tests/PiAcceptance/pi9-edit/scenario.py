"""Generate background-only scenarios. Only Chromium receives editor commands."""
import json
import sys
import uuid

mode = sys.argv[1]
print('env CRA_TEST_PASTEBOARD=local.pi.synthetic.edit.' + uuid.uuid4().hex)
print(r"""home
budget rss=1100 stalls50=100
pace 0.18
env CRA_TEST_BACKGROUND=1
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
arg --disable-backgrounding-occluded-windows
arg --disable-renderer-backgrounding
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false}
cra://open?url=${PAGE}?n=edit
expect-log loaded 127\.0\.0\.1 \(HTTP 200\)
wait 1
cra://debug?setPasteboard=PiSyntheticStart
cra://debug?pasteboard=before
expect-log pasteboard before: PiSyntheticStart$""")

def cdp(method, **params):
    print("cra://debug?cdp=" + method + "&params=" + json.dumps(params,separators=(',',':')))

def js(expression, result):
    cdp("Runtime.evaluate", expression=expression.replace("\n",""), returnByValue=True, userGesture=True)
    print(f'expect-log Cra cdp Runtime.evaluate .*"value":"{result}"')

def command(name):
    key = dict(Undo='z',Redo='z',Copy='c',Cut='x',Paste='v',PasteAndMatchStyle='v',SelectAll='a')[name]
    p = dict(key=key,code='Key'+key.upper(),windowsVirtualKeyCode=ord(key.upper()),
             modifiers=12 if name in ['Redo','PasteAndMatchStyle'] else 4)
    cdp("Input.dispatchKeyEvent",type="rawKeyDown",commands=[name],**p)
    cdp("Input.dispatchKeyEvent",type="keyUp",commands=[],**p)
    print("wait 0.25")

def board(label, text):
    print("cra://debug?pasteboard="+label)
    print("expect-log pasteboard "+label+": "+text+"$")

js("""window.presses=[];window.events=[];
document.addEventListener('keydown',e=>presses.push(e.code+':'+e.metaKey+':'+e.shiftKey));
for(const type of ['copy','cut','paste','input'])document.addEventListener(type,e=>events.push(type+':'+(e.inputType||'')));
'listeners'""", "listeners")

def styled():
    js("""document.body.innerHTML='<div id="origin" contenteditable><b>PiBold</b></div><div id="destination" contenteditable>replace</div>';
    window.src=document.getElementById('origin');window.target=document.getElementById('destination');
    window.selectElement=e=>{e.focus();getSelection().selectAllChildren(e)};
    window.state=()=>target.innerText+':'+!!target.querySelector('b,strong,[style*=bold],[style*="700"]');
    selectElement(src);'source:'+getSelection()""", "source:PiBold")
    command('Copy')
    board('copied', 'PiBold')
    js("selectElement(target);'destination:'+getSelection()", "destination:replace")
    command('Paste')
    js("'rich:'+state()", "rich:PiBold:true")
    command('Undo')
    js("'undo-rich:'+state()", "undo-rich:replace:false")
    command('Redo')
    js("'redo-rich:'+state()", "redo-rich:PiBold:true")
    command('Undo')
    js("selectElement(target);'reset:'+getSelection()", "reset:replace")
    command('PasteAndMatchStyle')
    js("'plain:'+state()", "plain:PiBold:false")
    command('Undo')
    js("'undo-plain:'+state()", "undo-plain:replace:false")
    command('Redo')
    js("'redo-plain:'+state()", "redo-plain:PiBold:false")
    board('end', 'PiBold')
    js("'events:'+events.join(',')", "events:copy:,paste:,input:insertFromPaste,input:historyUndo,input:historyRedo,input:historyUndo,paste:,input:insertFromPaste,input:historyUndo,input:historyRedo")
    js("'keys:'+presses.join(',')", "keys:KeyC:true:false,KeyV:true:false,KeyZ:true:false,KeyZ:true:true,KeyZ:true:false,KeyV:true:true,KeyZ:true:false,KeyZ:true:true")

def fields():
    js("""document.body.innerHTML='<input value="left PiInput right"><textarea>left PiText right</textarea><div contenteditable>left PiEditor right</div><input readonly value="left PiLocked right"><div tabindex="0">left PiStatic right</div>';
    window.field=i=>document.body.children[i];
    window.current=i=>field(i).value||field(i).innerText;
    window.selectWord=i=>{const el=field(i);el.focus();const start=5,end=current(i).length-6;if(el.setSelectionRange)el.setSelectionRange(start,end);else getSelection().setBaseAndExtent(el.firstChild,start,el.firstChild,end);};
    'fields:'+document.body.children.length""","fields:5")
    for i, word in enumerate(["PiInput","PiText","PiEditor","PiLocked","PiStatic"]):
        def read(label, expected):
            js(f"'{label}-{word}:'+current({i}).replaceAll(String.fromCharCode(160),' ').replaceAll(' ','_')",f"{label}-{word}:left_{expected}_right")
        js(f"presses=[];events=[];selectWord({i});'start:'+getSelection()", "start:"+word)
        command("Copy")
        board("copy"+word,word)
        read("copy",word)
        print("cra://debug?setPasteboard=PiSyntheticBeforeCut")
        command("Cut")
        if i >= 3:
            read("locked-cut",word)
            board("locked"+word,"PiSyntheticBeforeCut")
            command("Paste")
            read("locked-paste",word)
            command("PasteAndMatchStyle")
            read("locked-plain",word)
            js(f"'changes-{word}:'+events.filter(e=>e.startsWith('input:')).length","changes-"+word+":0")
            continue
        read("cut","")
        board("cut"+word,word)
        command("Undo")
        read("undo-cut",word)
        command("Redo")
        read("redo-cut","")
        command("Paste")
        read("paste",word)
        command("Undo")
        read("undo-paste","")
        command("Redo")
        read("redo-paste",word)
        command("SelectAll")
        js(f"'all-{word}:'+String(getSelection()).replaceAll(String.fromCharCode(160),' ')",f"all-{word}:left {word} right")
        js(f"'events-{word}:'+events.join(',')","events-"+word+":copy:,cut:,input:deleteByCut,input:historyUndo,input:historyRedo,paste:,input:insertFromPaste,input:historyUndo,input:historyRedo")
        js(f"'keys-{word}:'+presses.join(',')","keys-"+word+":KeyC:true:false,KeyX:true:false,KeyZ:true:false,KeyZ:true:true,KeyV:true:false,KeyZ:true:false,KeyZ:true:true,KeyA:true:false")

if mode == "styled":
    styled()
elif mode == "fields":
    fields()
else:
    raise ValueError(mode)
print('reject-log fault:')
