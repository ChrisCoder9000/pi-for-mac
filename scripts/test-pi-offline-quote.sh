#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-offline-quote.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import html, sys
from html.parser import HTMLParser
d = Path(sys.argv[1])
src = Path("Sources/Cra/UI/Windows/PiQuote.swift").read_text()
body, view = src.split("private struct PiQuoteView: View {")
save = view.split('guard panel.runModal() == .OK, let url = panel.url else { return }')[1].split('do {',1)[1].split('}',1)[0]
assert 'PiReviewedShareButton(title: "Share…", item: .text(quote.plain))' in view and 'Button("Cancel", action: close)' in view
(d/'Controller.swift').write_text('import Foundation\nimport CoreGraphics\n'+body[body.index('struct PiQuote {'):] +
    '\nfunc saveHTML(_ quote: PiQuote, to url: URL, close: () -> Void) throws {'+save+'}\n')
quote = '二度目 π 👩🏽‍💻 e\u0301\n" & </blockquote><img src=x>'
page = ''.join(f'<p id="{key}">{html.escape(quote)}</p>' for key in ['first','second'])
class Selection(HTMLParser):
    def handle_starttag(self, name, attrs): self.key = dict(attrs)['id']
    def handle_data(self, text): selected[self.key] = text
selected = {}
Selection().feed(page)
assert selected['first'] == selected['second'] == quote
(d/'selection.txt').write_text(selected['second'])
PY
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
    Packages/CraCore/Sources/CraCore/CleanURL.swift "$tmp/Controller.swift" Tests/PiOfflineQuoteTests.swift -o "$tmp/probe"
"$tmp/probe" "$tmp"
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import sys
from urllib.parse import unquote
from html.parser import HTMLParser
d = Path(sys.argv[1])
class Snapshot(HTMLParser):
    def handle_starttag(self, name, attrs):
        assert name in ['html','meta','title','style','small','blockquote','a'], name
        self.key = name
        if name == 'a':
            assert dict(attrs)['rel'] == 'noreferrer'
            links.append(dict(attrs)['href'])
    def handle_endtag(self, tag): self.key = None
    def handle_data(self, data):
        if self.key == 'blockquote': chunks.append(data)
links, chunks = [], []
data = (d/'snapshot.html').read_text()
Snapshot().feed(data)
raw = (d/'selection.txt').read_text()
assert ''.join(chunks) == raw and "default-src 'none'" in data
assert len(links) == 2 and links[1] == "https://example.test/a?lang=ja&utm_source=test&n=2#second"
assert unquote(links[0]) == "https://example.test/a?lang=ja&n=2#:~:text=" + ' '.join(raw.split()), unquote(links[0])
print("PASS B33 — offline HTML parser recovered the exact repeated Unicode passage, inert markup, jump and original fallback")
PY
