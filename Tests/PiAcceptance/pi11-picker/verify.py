"""Count actual popup page loads independently of the visible window."""
from pathlib import Path
import re
import sys

for name in sys.argv[1:]:
    if name not in {'pi10-picker-explicit', 'pi10-picker-allowed', 'pi10-picker-access',
                    'pi11-picker-repeat', 'pi11-picker-withheld', 'pi11-picker-smoke', 'pi11-picker-no-popup'}:
        continue
    root = Path('build/scenarios') / name
    cra = (root / 'cra.log').read_text()
    server = (root / 'server.log').read_text()
    loads = len(re.findall(r'GET /page\.html\?n=popup-context-current-returning-last-returning HTTP', server))
    visits = len(re.findall(r'GET /page\.html\?n=picker-context-returning-[^ ]+ HTTP', server))
    grants = cra.count('extension action: completing popup after withheld script ran')
    expected = 0 if name == 'pi11-picker-no-popup' else 2 if name == 'pi11-picker-repeat' else 1
    completions = int(name not in {'pi10-picker-allowed', 'pi11-picker-no-popup'})
    print(f'{name} popup loads={loads} badge reads={visits} grant completions={grants}')
    if (loads, visits, grants) != (expected, expected, completions):
        raise SystemExit(f'FAIL {name} wanted {expected} loads and {completions} grant completions')
    print(f'PASS {name} exact counts')
