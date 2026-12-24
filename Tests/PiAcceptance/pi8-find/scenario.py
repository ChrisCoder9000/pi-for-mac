"""Generate isolated Pi acceptance scenarios for web editing and Find."""
import json
import sys

mode = sys.argv[1]
print(r"""home
budget rss=1100 stalls50=100
pace 0.35
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
arg --disable-backgrounding-occluded-windows
arg --disable-renderer-backgrounding
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false}
cra://open?url=${PAGE}?n=edit
expect-log loaded 127\.0\.0\.1 \(HTTP 200\)
wait 1""")

def evaluate(expression, result):
    params = json.dumps(dict(expression=expression, userGesture=True, returnByValue=True), separators=(',', ':'))
    print('cra://debug?cdp=Runtime.evaluate&params=' + params)
    print(f'expect-log Cra cdp Runtime.evaluate .*"value":"{result}"')

def key(chord, target="page=1", pause=0.6):
    print(f"cra://debug?key={chord}&{target}\nwait {pause}")

def bar(label, state):
    print(f"cra://debug?findBar={label}\nexpect-log findBar {label}: visible={state}")

def escape():
    key("%1B,53,0", "target=find")
    bar("escaped", "0")

def edit_key(command):
    # The background scenario hook bypasses NSMenu undo:. Use Chromium's platform
    # editing command on a synthetic keydown and also assert the event reached focus.
    params = dict(type="rawKeyDown", key="z", code="KeyZ", windowsVirtualKeyCode=90,
                  modifiers=4 if command=="Undo" else 12, commands=[command])
    for event in (params, dict(params,type="keyUp",commands=[])):
        print("cra://debug?cdp=Input.dispatchKeyEvent&params="+json.dumps(event,separators=(',',':')))
    print("wait 0.3")

def fields():
    evaluate("""document.body.innerHTML='<input value="left old right"><textarea>left old right</textarea><div contenteditable>left old right</div><input readonly value="left old right">';
    window.historyKeys=[];document.addEventListener("keydown",e=>historyKeys.push(e.code+":"+e.metaKey+":"+e.shiftKey));window.field=i=>document.body.children[i];
    window.selectWord=i=>{const el=field(i);el.focus();if(el.isContentEditable)getSelection().setBaseAndExtent(el.firstChild,5,el.firstChild,8);else el.setSelectionRange(5,8)};
    window.readWord=i=>field(i).value||field(i).innerText;'ready-'+document.body.children.length""".replace('\n', ''), 'ready-4')
    for i, kind in enumerate(('input','textarea','editor','readonly')):
        editable = kind != 'readonly'
        expected = "true:left new right" if editable else "false:left old right"
        evaluate(f"selectWord({i});'{kind}:'+document.execCommand('insertText',false,'new')+':'+readWord({i})",kind+':'+expected)
        if kind=="editor":
            print("cra://debug?pasteMatchStyle=editor")
            print("expect-log paste match style editor: focus RenderWidgetHostViewCocoa, answered by .*AppDelegate, on$")
        if editable:
            edit_key("Undo")
            evaluate(f"'{kind}-undo:'+readWord({i})", f"{kind}-undo:left old right")
            edit_key("Redo")
            evaluate(f"'{kind}-redo:'+readWord({i})", f"{kind}-redo:left new right")

    evaluate("historyKeys.join(',')",",".join(["KeyZ:true:false","KeyZ:true:true"]*3))

def document():
    evaluate("document.body.innerHTML='<div>PiMarker PiMarker</div><div style=\"margin-top:4000px\">PiMarker</div>';scrollTo(0,0);getSelection().selectAllChildren(document.body.lastChild);'selected:'+getSelection()+':'+scrollY", "selected:PiMarker:0")
    key("j,38,1048576")
    evaluate("'jump:'+(scrollY>1000)", "jump:true")
    print("cra://debug?findStep=log")
    key("f,3,1048576", pause=1)
    bar("last", "1 .*focused=1 selected=1 query=PiMarker$")
    print("expect-log find generation=[0-9A-F-]+ identifier=[0-9]+ count=3 ordinal=3 final=true")
    key("g,5,1048576", "target=find")
    print("expect-log find generation=[0-9A-F-]+ identifier=[0-9]+ count=3 ordinal=1 final=true")
    evaluate("'forward:'+(scrollY<1000)", "forward:true")
    if mode == "reverse-key":
        key("G,5,1179648", "target=find")
    elif mode == "reverse-lowercase":
        key("g,5,1179648", "target=find")
    elif mode == "reverse-page":
        key("G,5,1179648")
    else:
        print("cra://action/findPrevious")
    print("expect-log find generation=[0-9A-F-]+ identifier=2 count=3 ordinal=3 final=true")
    print("wait 0.6")
    evaluate("'reverse:'+(scrollY>1000)", "reverse:true")
    escape()
    evaluate("'plain:'+getSelection().toString().length+':'+document.execCommand('insertText',false,'changed')+':'+document.body.lastChild.textContent", "plain:0:false:PiMarker")

def priority():
    policy = dict(website='low',browser='overrideWebView',both='promptAfterConsumedByWebView')
    print('seed keybindings.json '+json.dumps(dict(find=[dict(key='f',modifiers=1048576,priority=policy[mode])])))
    evaluate("document.body.innerHTML='<div contenteditable>edit PiWord</div>';window.kept=0;const el=document.body.firstChild;el.focus();el.addEventListener('keydown',e=>{if(e.metaKey)if(e.code==='KeyF'){e.preventDefault();kept++}});getSelection().setBaseAndExtent(el.firstChild,5,el.firstChild,11);'ready:'+getSelection()", "ready:PiWord")
    key("f,3,1048576")
    if mode=='both':
        print("expect-log shortcut find: the page kept it, Use Both offers the next press")
        key("f,3,1048576")
    evaluate("'website:'+kept", "website:0" if mode=='browser' else "website:1")
    if mode=='website':
        bar("site", "0")
        evaluate("'retained:'+getSelection()+':'+document.activeElement.isContentEditable","retained:PiWord:true")
        print("reject-log shortcut find: the page kept it, Use Both")
    else:
        bar("browser", "1 .*focused=1 selected=1 query=PiWord$")
        escape()

if mode == "fields": fields()
elif mode == "document" or mode.startswith("reverse-"): document()
else: priority()
print('reject-log fault:')
