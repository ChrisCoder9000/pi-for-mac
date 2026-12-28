"""Generate local, script-free documents plus a split-page job using the test driver."""
from pathlib import Path
import json

root = Path.cwd()
assert root.name.startswith("pi-pages.")
pages = root / 'Tests/Fixtures/Pages'
seed = """home
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
budget rss=1200 stalls50=35
pace 0.4
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"searchSuggestions":false}
cra://debug?windowSize=1200x800
"""

def cdp(expression):
    return 'cra://debug?cdp=Runtime.evaluate&params=' + json.dumps(dict(expression=expression),separators=(',',':'))

def menu(x, y):
    commands = ['cra://debug?menuShown=next']
    for event, buttons in [('mousePressed', 2), ('mouseReleased', 0)]:
        params = dict(type=event, x=x, y=y, button='right', buttons=buttons, clickCount=1)
        commands.append('cra://debug?cdp=Input.dispatchMouseEvent&params='+json.dumps(params,separators=(',',':')))
    return commands + ['wait 0.4']

for title, count in [('Left', 2), ('Right', 3)]:
    sections = ''.join(f'<section><h1>{title} sheet {i+1}</h1></section>' for i in range(count))
    html = f"""<!DOCTYPE html>
<title>{title}</title>
<style>@page {{ size: A5; margin: 8mm }} section+section {{break-before:page}} img {{width:60px;height:60px}} a {{display:block}}</style>
<a href="https://example.test/{title}" id="link">Link {title}</a>
<img alt="Picture {title}" src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='40' height='40'%3E%3Crect width='40' height='40' fill='blue'/%3E%3C/svg%3E">
{sections}
"""
    (pages / (title+'.html')).write_text(html)

for operation in ['export', 'cancel', 'contexts', 'drop', 'print']:
    plan = [seed]
    if operation == 'print':
        plan += ['env PI_TEST_CANCEL_PRINT=1']
    if operation in ('export', 'drop'):
        plan += ['env CRA_TEST_SAVE_PAGE_HTML=1']
    for title in ['Left','Right']:
        if title == 'Right':
            plan += ['cra://action/addSplitView']
        if operation == 'drop' and title == 'Left':
            plan += ['cra://open?url=${PAGE}?n=before-drop',
                     r'expect-log loaded 127\.0\.0\.1 \(HTTP 200\)',
                     'cra://debug?dropLink=file://${FIXTURES}/Pages/Left.html',
                     r'expect-log dropLink: opened file://\S+/Left\.html in Today',
                     'cra://action/nextTab']
        else:
            command = 'open' if title == 'Left' else 'navigate'
            plan += ['cra://'+command+'?url=file://${FIXTURES}/Pages/'+title+'.html']
        plan += ['until-log '+cdp('document.readyState+document.title')+' "value":"complete'+title+'"']
    for index,title in enumerate(['Left','Right']):
        plan += ['cra://debug?paneReloadMenu=on'+title+'&pane='+str(index),
                 'expect-log pane reload menu on'+title+': .*focused='+str(index)+' page='+str(index),
                 'until-log '+cdp('document.readyState+document.title')+' "value":"complete'+title+'"']
        if operation in ('export', 'drop'):
            plan += ['cra://action/savePageAs',
                     'expect-file saved-page.html <h1>'+title+' sheet 1</h1>',
                     'expect-file saved-page.html <img alt="Picture '+title+'"',
                     'cra://debug?cdp=Page.printToPDF&params={"preferCSSPageSize":true,"printBackground":true}',
                     'wait 1']
        elif operation == 'print':
            plan += [cdp("document.getElementById('link').focus()"),
                     'cra://debug?cancelNextTestPrint=1',
                     'expect-log Pi test print cancellation armed',
                     'cra://action/print',
                     'expect-log Pi test cancelling native print panel',
                     'until-log '+cdp('document.activeElement.id+document.title')+' "value":"link'+title+'"']
        elif operation=='cancel':
            plan += [cdp("document.getElementById('link').focus()")]
            for attempt in ['first','retry']:
                label=title+attempt
                plan += ['cra://action/savePageAs',
                         'until-log cra://debug?windowState=sheet'+label+' window state sheet'+label+': main0 .* sheet=1',
                         'cra://debug?endSheets=1',
                         'until-log cra://debug?windowState=cancel'+label+' window state cancel'+label+': main0 .* sheet=0',
                         'until-log '+cdp('document.activeElement.id+document.title')+' "value":"link'+title+'"']
        else:
            plan += menu(24,16) + menu(24,45)
            plan += [cdp("getSelection().selectAllChildren(document.querySelector('h1'));getSelection().toString()"),
                     'expect-log "value":"'+title+' sheet 1"']
            plan += menu(27,128)
    plan += ['reject-log fault:']
    (root/'Tests/Scenarios'/('pi17-page-'+operation+'.scenario')).write_text('\n'.join(plan)+'\n')
