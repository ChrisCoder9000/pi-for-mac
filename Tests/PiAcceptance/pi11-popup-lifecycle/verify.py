"""Verify lifecycle events after each isolated process has exited."""
from pathlib import Path
import re
import sys

name = sys.argv[1]
folder = Path('build/scenarios') / name
log = (folder / 'cra.log').read_text()
output = (folder / 'stdout.log').read_text()
server = (folder / 'server.log').read_text()
replaced = 'extension popup detached: profile replacement'
quit_event = 'extension popup detached: confirmed termination'
granted = 'extension action: completing popup after withheld script ran'
ending = re.findall(r'extension popup end: (shown|closed)', log)
want_quit = int(bool(ending) and ending[-1] == 'shown')
want_replacement = int(name == 'pi11-popup-replace' and 'extension popup prior: shown' in log)
counts = (log.count(replaced), log.count(quit_event))
print(f'{name} replacement={counts[0]} termination={counts[1]}')


def check(valid, reason):
    if not valid:
        raise SystemExit(f'FAIL {name} {reason}')


check(counts == (want_replacement, want_quit), 'unexpected popup detach counts')
check('Teardown watchdog expired' not in output, 'engine teardown watchdog fired')
check('Cra quits' in log and log.rfind('Cra quits') > log.rfind('store checked'),
      'missing normal engine shutdown after final store verification')
if want_quit:
    check(log.index('extension popup end: shown') < log.index(quit_event) < log.rindex('Cra quits'),
          'popup was not detached between the final state read and shutdown')
if name == 'pi11-popup-replace':
    check('extension popup prior:' in log and bool(ending), 'missing popup state')
    check(log.count(granted) == 1, 'expected exactly one completion after a grant')
    check(server.count('GET /page.html?n=popup-context-current-returning-last-returning HTTP') == 1,
          'expected a single returning-profile popup load')
    check(server.count('GET /page.html?n=picker-context-returning-7-7-false-true HTTP') == 1,
          'wrong badge, window or duplicate page load')
    if want_replacement:
        check(log.index('extension popup prior: shown') < log.index(replaced) < log.index(granted),
              'expected prior popup to close before completing the action')
    else:
        print('The system closed the previous popup before the cross-profile action.')
if name == 'quit-leave-site':
    check('quit: cancelled by a page' in log, 'no cancelled page quit')
print(f'PASS {name} lifecycle')
