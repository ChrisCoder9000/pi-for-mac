"""Generate background-only scenarios next to copies of the repository cases."""
from pathlib import Path

cases = Path('Tests/Scenarios')
fixtures = Path('Tests/Fixtures/PopupContextExtension')
here = Path(__file__).parent
for src, dst in [('content.js', 'origin.js'), ('telemetry.js', 'popup.js')]:
    with (fixtures / dst).open('a') as f:
        f.write('\n' + (here.parent / 'pi11-picker' / src).read_text())


def save(name, value):
    (cases / f'{name}.scenario').write_text(value)


base = r'''home
budget rss=1100 stalls50=35
pace 0.4
seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"showToolbar":true,"searchSuggestions":false}
extension ${FIXTURES}/PopupContextExtension
cra://open?url=${PAGE}?n=owner
wait 3
cra://debug?extensionAction=${POPUP_CONTEXT_EXTENSION_ID}
wait 2
expect-log GET /page\.html\?n=popup-context-current-owner-last-owner HTTP
until-log cra://debug?extensionPopup=shown extension popup shown: shown, hangs from page
'''
private = r'''cra://debug?incognitoWindow=${PAGE}?n=private
wait 3
cra://debug?extensionList=private&window=incognito
expect-log extension list private: incognito=1 \[\]$
reject-log popup-context-current-private
'''
shown = '''cra://debug?extensionPopup=end
expect-log extension popup end: shown, hangs from page
reject-log extension popup detached: confirmed termination
reject-log fault:
'''
closed = '''cra://debug?key=w,13,1048576&target=popup
wait 1
cra://debug?extensionPopup=end
expect-log extension popup end: closed$
reject-log fault:
'''
save('pi11-popup-quit', base + shown)
save('pi11-popup-private-quit', base + private + shown)
save('pi11-popup-private-closed', base + private + closed)

# Leave the other profile's popup alone. The replacement is driven only by the
# next explicit extension action. No synthetic close targets a missing popup.
access = (cases / 'pi10-picker-access.scenario').read_text()
visiting = 'until-log cra://debug?extensionPopup=visiting extension popup visiting: shown, hangs from page\n'
assert access.count(visiting + 'cra://dismiss\n') == 1
access = access.replace(visiting + 'cra://dismiss\n', visiting)
marker = 'expect-log extension pinned returned: 0$\n'
assert access.count(marker) == 1
access = access.replace(marker, marker + '''cra://debug?extensionPopup=prior
cra://debug?cdp=Runtime.evaluate&params={"expression":"'pi-before-'+(document.documentElement.dataset.piFixtureInjected||'absent')"}
expect-log "pi-before-absent"
''')
access = access.replace('reject-log fault:', 'cra://debug?extensionPopup=end\nreject-log fault:')
save('pi11-popup-replace', access)
