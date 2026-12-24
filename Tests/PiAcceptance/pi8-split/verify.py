"""Cross-check split order, focus, history, state and mute using the engine and sidebar logs."""
from pathlib import Path
import json
import re
import sys
from urllib.parse import urlsplit

base = Path(sys.argv[1])
counts = []


def read(name, earlier=False):
    file = base / ('pi8-split-' + name) / ('cra.previous.log' if earlier else 'cra.log')
    return file.read_text().splitlines()


def value(log, tag):
    hits = [line.partition(tag)[2] for line in log if tag in line]
    assert len(hits) == 1, (tag, hits)
    counts.append(tag)
    return hits[0]


def check(log, tag, wanted):
    got = re.sub(r'http://127\.0\.0\.1:\d+/page\.html\?n=', '', value(log, tag + ': '))
    assert got == wanted, (tag, wanted, got)


def pane(log, tag, index, state, *, reloaded=False):
    raw = value(log, f'split pane {tag} {index}: ')
    address, _, payload = raw.partition(' → ')
    actual = json.loads(payload)['result']['value']
    assert urlsplit(address).query == state.split(':')[0][1:], (tag, address, state)
    if reloaded:
        # A re-created page must recover both history entries and their state,
        # without requiring its old JavaScript heap to survive a relaunch.
        assert actual.split(':')[:3] == state.split(':'), (tag, state, actual)
    else:
        assert actual == state, (tag, state, actual)


def live(log, tag, index, key, *, back=False, suffix='2'):
    where, key_state = (key, 'one') if back else (key + suffix, 'two')
    pane(log, tag, index, f'?n={where}:2:{key_state}:{key}:{key}')


dual = read('dual')
for name in ['left', 'right']:
    assert any(f'"value":"{name}:playing"' in line for line in dual)
check(dual, 'split menu first ran Mute', 'pinned:  today: n=left+n=right open: n=right')
check(dual, 'split menu second ran Unmute', 'pinned:  today: n=left+n=right open: n=right')
for stage, left, right in [
    ('initial', 'unmuted', 'unmuted'),
    ('one', 'muted', 'unmuted'),
    ('restored', 'unmuted', 'unmuted'),
    ('focused', 'unmuted', 'muted'),
    ('all', 'unmuted', 'unmuted'),
    ('end', 'unmuted', 'unmuted'),
]:
    check(dual, 'tab mute ' + stage, f'left saved={left} page={left}, right saved={right} page={right}')
check(dual, 'split focus', 'panes=left | right selected=right downloads=0')
for i in range(2):
    assert '"value":"false"' in value(dual, f'split pane live {i}: ')
check(dual, 'split menu separate ran Separate All Tabs', 'pinned:  today: n=left n=right open: n=right')
check(dual, 'split after', 'panes=none selected=right downloads=0')
print('PASS U33 • The menu muted the first pane while the second retained focus. Muting the focused pane then left the first alone. Both players stayed live. The stored and Chromium mute states agreed at every step.')

history = read('history')
assert any('hands its page to its split copy' in line for line in history)
for stage, names in [
    ('maderight', ['pin', 'right']),
    ('madethird', ['pin', 'right', 'third']),
    ('swapped', ['third', 'right', 'pin'])
]:
    check(history, 'today order ' + stage, '[' + ' + '.join(key+'2' for key in names) + ']')
    for index, key in enumerate(names):
        live(history, stage, index, key)
check(history, 'pane order swapped', 'n=third2,n=right2,n=pin2 focused=n=third2')
assert value(history, 'pane lengths vertical: ').endswith('focused=0 vertical')
assert value(history, 'pane lengths expanded: ').endswith('factors=1.00,0.00,0.00 focused=0 vertical')
check(history, 'split menu first ran Separate from Split View', 'pinned: n=pin2 today: n=right2+n=pinLive n=third2 open: n=third2')
check(history, 'today order first', '[right2 + pinLive] | third2')
check(history, 'split menu others ran Separate All Tabs', 'pinned: n=pin2 today: n=right2 n=pinLive n=third2 open: n=third2')
check(history, 'today order others', 'right2 | pinLive | third2')
for key in ['third','right','pin']:
    suffix = 'Live' if key == 'pin' else '2'
    for tag in ['selected', 'back', 'forward']:
        live(history, tag + key, 0, key, suffix=suffix, back=tag == 'back')
check(history, 'today order closed', 'pinLive | third2')
check(history, 'today order restored', 'right2 | pinLive | third2')
pane(history, 'restored', 0, '?n=right2:2:two', reloaded=True)
engine = json.loads(value(history, 'Cra cdp Page.getNavigationHistory → '))
assert engine['currentIndex'] == 1
assert [urlsplit(entry['url']).query for entry in engine['entries']] == ['n=right', 'n=right2']
pane(history, 'reopenBack', 0, '?n=right:2:one')
pane(history, 'reopenForward', 0, '?n=right2:2:two')
print('PASS U33 • A pinned tab handed its live page to a three-pane split. Reordering and separating one then all preserved each page’s two history entries, session value and in-memory marker. The original pin remained in place. A closed tab returned in order with both navigation entries.')

group = read('group', earlier=True)
restart = read('group')
for stage in ['before','grouped','undone']:
    row = '[left2 + right2]'
    if stage == 'grouped':
        row = 'Group 1{' + row + '}'
    check(group, 'today order ' + stage, 'other | ' + row)
for index, key in enumerate(['left','right']):
    for stage in ['marked','before','grouped','undone','back','forward']:
        live(group, stage, index, key, back=stage == 'back')
    pane(restart, 'afterRestart', index, f'?n={key}2:2:two', reloaded=True)
    pane(restart, 'restoreBack', index, f'?n={key}:2:one')
    pane(restart, 'restoreForward', index, f'?n={key}2:2:two')
check(restart, 'today order restarted', 'other | [left2 + right2]')
check(restart, 'split afterRestart', 'panes=left2 | right2 selected=right2 downloads=0')
print('PASS U33 • Grouping and Command-Z kept the split together. A fresh process restored row order, active pane and both independent Back and Forward lists.')
print('Verified', len(counts), 'labeled log events.')
