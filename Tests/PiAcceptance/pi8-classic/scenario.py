import sys
mode=sys.argv[1]
print(r"""home
budget rss=1100 stalls50=100
pace 0.3
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
arg --disable-backgrounding-occluded-windows
arg --disable-renderer-backgrounding
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":false}
cra://debug?windowSize=1200x800
cra://action/appearanceLight
cra://open?url=${PAGE}?n=first
expect-log loaded 127\.0\.0\.1 \(HTTP 200\)
wait 0.6
cra://open?url=${PAGE}?n=left
expect-log GET /page.html\?n=left
wait 1""")
if mode=='default':
    print('cra://debug?snapshot=PiClassicSplitButton&out=${DATA}/button.png')
else:
    print('arg -piClassicRecentIndicator\narg YES\narg -piClassicEdgeSplit\narg YES')
    print('snapshot PiClassicSplitButton button')
for step in range(3):
    if step: print('cra://action/previousTab\nwait 0.7')
    print(f'cra://debug?split=visit{step}')
    print(f'cra://debug?cdp=Runtime.evaluate&params={{"expression":"location.search+String(document.hasFocus())+{step}"}}')
    for row in range(2):
        print(f'snapshot TabRowView,{row} row{row}-visit{step}')
print('cra://action/appearanceDark\nwait 0.75')
for row in range(2):
    print(f'snapshot TabRowView,{row} row{row}-dark')
if mode=='edge':
    print('cra://debug?clickAt=1182,400')
else:
    print('''cra://debug?plusMenu=shown&open=1&state=1&geometry=1
wait 0.4
cra://debug?key=%EF%9C%80,126,0
cra://debug?key=%0D,36,0
wait 0.5
cra://debug?plusMenu=done&state=1''')
print(r"""wait 0.8
cra://debug?split=before
cra://debug?commandBarRows=blank
cra://debug?zoomLevel=1
cra://debug?keys=before
cra://navigate?url=${PAGE}?n=right
wait 1
cra://dismiss
wait 1
cra://debug?split=after
cra://debug?zoomLevel=1
cra://debug?keys=after
cra://debug?pasteMatchStyle=after
cra://debug?splitPanes=keys&eval=String(document.hasFocus())
wait 0.6
reject-log fault:""")
