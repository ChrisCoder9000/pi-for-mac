"""Inject EACCES at opendir in a disposable build of the production scanner."""
import sys,subprocess
from pathlib import Path
src=Path(sys.argv[1])
work=Path(sys.argv[2]).resolve()
assert work.name.startswith('pi8-media.')
core=src/'Packages/CraCore/Sources/CraCore'
lib=(core/'MediaLibrary.swift').read_text()
lib='public enum MediaLibrary {\n'+lib[lib.index('    public struct File:'):lib.index('    public struct Scans<')]+'\n}'
lib=lib.replace("L10n.tr(","(")
scan=(src/'Sources/Cra/Services/MediaFolderScan.swift').read_text()
assert scan.count('opendir(base)')==1
scan=scan.replace('opendir(base)','fixtureOpen(base)')
for name in ['denied','permitted']:
    folder=work/name
    folder.mkdir(exist_ok=True)
    (folder/(name+'.png')).write_bytes((src/'Tests/Fixtures/HomeBackground/night.png').read_bytes())
main=(core/'DirectoryEntry.swift').read_text()+'\n'+lib+'\n'+scan+r"""
let root = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
let denied = root.appendingPathComponent("denied")
let permitted = root.appendingPathComponent("permitted")
var refused = 0
func fixtureOpen(_ path:String) -> UnsafeMutablePointer<DIR>? {
    if path == denied.path { refused += 1; errno=EACCES; return nil }
    return Darwin.opendir(path)
}
precondition(MediaFolderScan.newest(in:[denied],query:"").isEmpty)
precondition(MediaFolderScan.newest(in:[denied,permitted],query:"").map(\.name)==["permitted.png"])
precondition(refused==2)
print("PASS U42 injected EACCES excluded all denied entries while the permitted folder remained readable.")
"""
(work/'denial.swift').write_text(main)
subprocess.run(['xcrun','swift',str(work/'denial.swift'),str(work)],check=True)
