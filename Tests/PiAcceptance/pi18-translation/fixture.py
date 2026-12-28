"""Local multilingual pages. The model's exact output can vary between macOS releases."""
from pathlib import Path
import json

root = Path.cwd()
assert root.name.startswith("pi-translate.")
tests = root / 'Tests/Scenarios'
offline = """home
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost
"""
for name in ['translate', 'translate-with-google']:
    path = tests / (name+'.scenario')
    path.write_text(offline + path.read_text())

def evaluate(expr):
    return 'cra://debug?cdp=Runtime.evaluate&params=' + json.dumps(
        dict(expression=expr, returnByValue=True), separators=(',',':'), ensure_ascii=False)

samples = {
    'fr': ("Bonjour le monde", "Voici une page en français. Dans quelques jours, nous irons nous promener près de la rivière. Le soleil brille et les enfants jouent dans le jardin devant la maison."),
    'de': ("Hallo Welt", "Heute ist ein schöner Tag. Wir werden nach dem Frühstück einen langen Spaziergang durch den Wald machen. Am Abend kommen unsere Freunde zu uns zum Essen."),
}
for line in (root / 'models.txt').read_text().splitlines():
    if line.startswith("SKIP"): continue
    code, status = line.split()
    if code in samples and status == 'installed':
        title, text = samples[code]
        filename = 'pi-'+code+'.html'
        (root / 'Tests/Fixtures/Pages' / filename).write_text(
            f'<!doctype html><html lang="{code}"><meta charset="utf-8"><title>{title}</title>'
            f'<h1>{title}</h1><p>{text}</p><p>{text}</p><span translate="no" lang="en">Pi Browser</span></html>')
        provider = 'On this Mac'
    elif code == 'ru' and status == 'missing':
        filename, provider = 'translate.html', 'Language download required'
    else:
        print('SKIP', code, 'model status', status)
        continue
    plan = [offline,
            'seed settings.json {"hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"translateWithGoogle":false}',
            'cra://open?url=${PAGE}/../'+filename, 'expect-log local translate: offer '+code+'→en',
            'wait 1', 'cra://debug?translate=open', 'wait 1', 'cra://debug?translate=menu',
            'expect-log translate menu: .*'+provider]
    if status == 'installed':
        reading = evaluate("document.querySelector('h1').textContent.toLowerCase()+'|'+document.querySelector('span').textContent")
        plan += ['cra://debug?translate=press:Translate',
                 'expect-log translate: translated '+code+'→en on the Mac',
                 'until-log '+reading+r' "value":"hello[ ,]+world[!.]?\|Pi Browser"',
                 'cra://debug?translate=open', 'cra://debug?translate=press:Use Original',
                 'expect-log translate: original on the Mac',
                 'until-log '+reading+' "value":"'+title.lower()+r'\|Pi Browser"']
        plan += ['wait 1', 'cra://debug?translate=open', 'wait 0.8', 'cra://debug?translate=never',
                 'until-log cra://debug?translate=line translate line: none',
                 'cra://action/reload', 'wait 3',
                 'cra://debug?cdp=Cra.getTranslateState&params={}',
                 'expect-log Cra cdp Cra.getTranslateState .*"neverSite":true',
                 'cra://debug?translate=line', 'expect-log translate line: none']
    plan += ['reject-log translate: by Chromium', 'reject-log fault:']
    (tests / ('local-'+code+'.scenario')).write_text('\n'.join(plan)+'\n')
