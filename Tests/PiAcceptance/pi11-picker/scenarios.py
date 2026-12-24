"""Generate variants in the disposable test root. Leave the repository scenarios intact."""
from pathlib import Path
import json
import re

# test-local.sh normally reports performance overruns. Enforce all original budgets
# in this disposable copy without changing the project's test runner or any reference.
driver = Path('test-local.sh')
text = driver.read_text()
assert text.count('CRA_BUDGETS=report') == 1
driver.write_text(text.replace('CRA_BUDGETS=report', 'CRA_BUDGETS=strict CRA_SNAPSHOTS=strict'))
base = Path('Tests/Fixtures')
for directory in re.findall(r'cat "\$FIXTURES/([A-Za-z0-9]+)/ID"', Path('scripts/scenario.sh').read_text()):
    (base / directory).mkdir(exist_ok=True)
    file = base / directory / 'ID'
    if not file.exists():
        file.write_text('a' * 32 + '\n')

cases = Path('Tests/Scenarios')
source = (cases / 'extensions-hidden-sidebar.scenario').read_text()
assert 'cra://debug?key=e,14,1048576' in source
key = 'cra://debug?key=e,14,1048576'
page = source.replace(key, key + '&page=1')


def binding(priority, key='e', modifiers=1048576):
    chord = dict(key=key, modifiers=modifiers, priority=priority)
    return 'seed keybindings.json ' + json.dumps({'openExtensions': [chord]}, separators=(',', ':')) + '\n'


def save(name, value):
    (cases / (name + '.scenario')).write_text(value)


save('pi9-hidden-default', page)
save('pi9-hidden-priority', binding('overrideWebView') + page)
save('pi10-picker-remapped', binding('overrideWebView', 'y', 1179648)
     + page.replace('key=e,14,1048576', 'key=y,16,1179648'))

# The page has focus, but the normal local event monitors see the press first.
queue = page.replace('&page=1', '&page=1&queue=1&source=keyboard')
save('pi10-picker-queue', queue)
save('pi10-picker-queue-override', binding('overrideWebView') + queue)
save('pi10-picker-queue-remap', binding('overrideWebView', 'y', 1179648)
     + queue.replace('key=e,14,1048576', 'key=Y,16,1179648'))

hidden = source.split('# ⌘E,')[0]
original = (cases / 'extension-picker.scenario').read_text()
assert '# ⌘E: the first extension' in original
held = original[original.index('# ⌘E: the first extension'):]
save('pi10-picker-held', hidden.replace('relaunch\n', 'cra://debug?installExtension=${FIXTURES}/SidePanelExtension\nrelaunch\n') + held)
quick = hidden + 'pace 0.06\n' + key + '\n'
save('pi10-picker-release', quick + '''cra://debug?flags=0
expect-log floating sidebar out: Open Extensions
expect-log extension picker: runs Cra Scenario Fixture$
expect-log extension popup shown
wait 1
cra://debug?siteControlsRead=after
expect-log site controls: closed
reject-log fault:
''')
save('pi10-picker-escape', quick + '''cra://debug?key=%1B,53,0
cra://debug?flags=0
wait 2
cra://debug?siteControlsRead=cancelled
expect-log floating sidebar out: Open Extensions
expect-log site controls: closed
reject-log extension picker: runs
reject-log extension popup shown
reject-log fault:
''')
consume = hidden + '''cra://debug?cdp=Runtime.evaluate&params={"expression":"(()=>{window.piKeys=0;addEventListener('keydown',e=>{if(e.metaKey)if(e.code==='KeyE'){e.preventDefault();piKeys++}},true);return 'piPickerReady'})()"}
expect-log piPickerReady
cra://debug?key=e,14,1048576&page=1
wait 1
cra://debug?cdp=Runtime.evaluate&params={"expression":"'piKeys-'+piKeys"}
expect-log "piKeys-1"
cra://debug?siteControlsRead=consumed
expect-log site controls: closed
'''
save('pi10-picker-priority-web', binding('low') + consume + '''reject-log floating sidebar out: Open Extensions
reject-log extension picker: runs
''')
save('pi10-picker-priority-both', binding('promptAfterConsumedByWebView') + consume + '''expect-log shortcut openExtensions: the page kept it, Use Both offers the next press
cra://debug?key=e,14,1048576&page=1
expect-log floating sidebar out: Open Extensions
wait 1.5
cra://debug?siteControlsRead=second
expect-log site controls picked second: Cra Scenario Fixture$
cra://debug?key=%1B,53,0
wait 1
reject-log extension popup shown
''')

seed = next(row for row in (cases / 'extension-shared-popup-profile.scenario').read_text().splitlines() if row.startswith('seed sidebar.json '))
access = Path(__file__).with_name('pi10-picker-access.scenario.in').read_text()
access = access.replace('@sidebar@', seed)
save('pi10-picker-access', access)
marker = 'expect-log extension pinned returned: 0$\n'
assert access.count(marker) == 1

# Close each popup via its own keyboard target before changing tabs or profiles.
# A generic window dismissal may leave the separate Chromium popup alive.
def close_popups(flow):
    for stage in ['split', 'visiting', 'reopened']:
        end = f'extension popup {stage}: shown, hangs from page\n'
        assert (end + 'cra://dismiss\n') in flow
        flow = flow.replace(end + 'cra://dismiss\n', end + f'''cra://debug?key=w,13,1048576&target=popup
wait 1
cra://debug?extensionPopup=closed-{stage}
expect-log extension popup closed-{stage}: closed$
''')
    return flow


save('pi10-picker-explicit', close_popups(access))


# Compare with the same profile changes, tabs and badge while the extension
# already has permission for the returning page. Expect a single action to work.
def stage(label):
    token = 'cra://debug?extensionMenu=${POPUP_CONTEXT_EXTENSION_ID}&label=' + label + '&'
    assert access.count(token) == 1
    return access.index(token)


allowed = (access[:stage('change')] + access[stage('unpin'):stage('afterReturn')]
           + access[stage('approved'):])
save('pi10-picker-allowed', close_popups(allowed))

# Distinguish an action granting a withheld content script from an action that
# silently disappeared. The attributed DOM element belongs to a loopback fixture.
def injected(stage, expected):
    return ('cra://debug?cdp=Runtime.evaluate&params={"expression":"\'pi-' + stage
            + '-\'+(document.documentElement.dataset.piFixtureInjected||\'absent\')"}\n'
            + 'expect-log "pi-' + stage + '-' + expected + '"\n')


# The upstream case names Cra. Keep its file unchanged and require the complete
# expected Pi row order, including separators, both before and after pinning.
historical = (cases / 'site-controls-extension-menu.scenario').read_text()
pi = Path(__file__).with_name('site-controls-extension-menu.scenario').read_text()
assert historical.count('Remove from Cra') == 3
assert pi == historical.replace('Remove from Cra', 'Remove from Pi')
save('pi10-historical-menu', historical)
save('site-controls-extension-menu', pi)

# Both the grant and the requested popup must be observable after one press.
witness = close_popups(access)
witness = witness.replace('cra://debug?pinExtension=${POPUP_CONTEXT_EXTENSION_ID}\n',
                          injected('owner', 'present') + 'cra://debug?pinExtension=${POPUP_CONTEXT_EXTENSION_ID}\n', 1)
witness = witness.replace(marker, marker + injected('before', 'absent'))
reopened = 'expect-log extension popup closed-reopened: closed$\n'
assert witness.count(reopened) == 1
witness = witness.replace(reopened, reopened + injected('after', 'present'))
save('pi11-picker-withheld', witness)

# Open the popup again on the same document. A press on an already-open popup
# closes it. Each opening must execute popup.js exactly once, checked separately.
again = '''cra://debug?extensionAction=${POPUP_CONTEXT_EXTENSION_ID}
wait 2
until-log cra://debug?extensionPopup=repeated extension popup repeated: shown, hangs from page
cra://debug?extensionAction=${POPUP_CONTEXT_EXTENSION_ID}
wait 1
cra://debug?extensionPopup=repeat-end
expect-log extension popup repeat-end: closed$
'''
save('pi11-picker-repeat', witness.replace(reopened, reopened + again))

# A short independent case for the withheld host and a new document.
head = (access.split('cra://action/addRightSplit')[0]
        + access[stage('change'):stage('unpin')])
fresh = '''cra://open?url=${PAGE}?n=returning
wait 3
''' + injected('before', 'absent') + '''cra://debug?extensionAction=${POPUP_CONTEXT_EXTENSION_ID}
wait 2
'''
save('pi11-picker-smoke', head + fresh + injected('after', 'present') + r'''expect-log GET /page\.html\?n=popup-context-current-returning-last-returning HTTP
expect-log GET /page\.html\?n=picker-context-returning-none-none-false-true HTTP
until-log cra://debug?extensionPopup=first extension popup first: shown, hangs from page
cra://debug?key=w,13,1048576&target=popup
wait 1
cra://debug?extensionPopup=closed
expect-log extension popup closed: closed$
reject-log fault:
''')

# The same host and permissions, but no popup in the manifest. The grant
# releases only the content script. A separate press dispatches exactly once.
def counter(stage, count):
    return ('cra://debug?cdp=Runtime.evaluate&params={"expression":"\'pi-' + stage
            + '-\'+document.documentElement.dataset.piActionCount"}\n'
            + 'expect-log "pi-' + stage + '-' + str(count) + '"\n')


save('pi11-picker-no-popup', head + fresh + injected('after', 'present')
     + counter('granted', 0) + '''cra://debug?extensionAction=${POPUP_CONTEXT_EXTENSION_ID}
wait 2
''' + counter('explicit', 1) + '''reject-log extension action: completing popup
reject-log extension popup shown
reject-log fault:
''')
