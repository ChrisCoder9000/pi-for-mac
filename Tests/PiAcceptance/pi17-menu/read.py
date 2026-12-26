"""Read only menu labels, equivalent keys and masks. Arc never runs."""
from pathlib import Path
import hashlib, json, plistlib, struct, sys

app = Path("/Applications/Arc.app/Contents")
family = plistlib.loads((app / "Info.plist").read_bytes())
path = app / "Resources/Base.lproj/MainMenu.nib"
data = path.read_bytes()
assert data.startswith(b'NIBArchive') and len(data) < 10_000_000
_, _, n_objs, pos, n_keys, key_start, n_values, value_start, n_types, type_start = struct.unpack_from('<10I',data,10)

def read(n):
    global pos
    assert 0 <= n <= len(data) - pos
    pos += n
    return data[pos - n:pos]

def variable():
    value = 0
    for i in range(5):
        byte = read(1)[0]
        value |= (byte & 127) << (7 * i)
        if byte >= 128:
            return value
    raise ValueError('bad NIB integer')

def value():
    key = keys[variable()]
    tag = read(1)[0]
    if tag == 8:
        raw = read(variable())
    elif tag in (4,5,9):
        raw = None
    else:
        raw = int.from_bytes(read({0:1,1:2,2:4,3:8,6:4,7:8,10:4}[tag]), 'little')
    return key, raw

def fields(index):
    kind, start, count = objects[index]
    return classes[kind], dict(values[start:start+count])

def string(row, name):
    return fields(row[name])[1].get("NS.bytes", b"").decode() if name in row else ""

objects = [(variable(), variable(), variable()) for _ in range(n_objs)]
assert pos == key_start
keys = [read(variable()).decode() for _ in range(n_keys)]
assert pos == value_start
values = [value() for _ in range(n_values)]
assert pos == type_start
classes = []
for _ in range(n_types):
    length = variable()
    read(variable()*4)
    classes.append(read(length).rstrip(b'\x00').decode())
assert pos == len(data)

mapping = json.loads(Path(__file__).with_name('actions.json').read_text())
items = {}
count = 0
for index in range(n_objs):
    kind, row = fields(index)
    if kind != 'NSMenuItem':
        continue
    key = string(row, 'NSKeyEquiv')
    if not key:
        continue
    count += 1
    title = string(row, 'NSTitle')
    mask = row.get('NSKeyEquivModMask', 0)
    if key.isupper():
        mask |= 1 << 17
    items[(title, key, mask)] = dict(title=title, key=key, mask=mask, action=mapping[title])

assert set(mapping) == {row[0] for row in items}
print('Arc', family['CFBundleShortVersionString'], family['CFBundleVersion'], 'MainMenu.nib SHA256', hashlib.sha256(data).hexdigest())
print(count, 'menu entries with keys,', len(items), 'distinct action/chord pairs')
assert count == 85 and len(items) == 83
out = Path(sys.argv[1])
(out/'cases.json').write_text(json.dumps(list(items.values())))
# Keep the real AppKit menu constructors and matching declarations in the test.
# Replace each destination with a recorder before dispatching any synthetic event.
src = Path('Sources/Cra/App/AppDelegate.swift').read_text()
std = src[src.index("    private func std("):].split("\n    }", 1)[0] + "\n    }"
lines = []
for target in sorted(set(mapping.values())):
    if not target.startswith('app:'):
        continue
    title = target[4:]
    line, = [s for s in src.splitlines() if 'std(' in s and f'"{title}"' in s]
    expr = line[line.index('std('):]
    if '.addItem(' in line:
        expr = expr[:-1]
    lines.append(f'        native["{target}"] = {expr}')
(out/'Native.swift').write_text("""
import AppKit
@MainActor final class Native {
    private var nativePageShortcuts: [NSMenuItem] = []
    @objc func pasteAsPlainText(_ sender: Any?) { fatalError("Unintercepted action") }
""" + std + """
    func make() -> [String:NSMenuItem] {
        var native: [String:NSMenuItem] = [:]
""" + "\n".join(lines) + """
        return native
    }
}
""")
