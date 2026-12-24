import Foundation
import CraCore

@main enum Zap {
    static func main() throws {
        if CommandLine.arguments.count == 1 {
            print(BoostZap.script)
            return
        }
        let selectors = BoostZap.parseTaken(CommandLine.arguments[1])
        precondition(selectors.count == 1 && ["#sponsor","input.sponsored"].contains(selectors[0]))
        let selected = selectors[0]
        var b = Boost(host: "fixture.invalid")
        var undo = BoostHistory()
        undo.record(b)
        b.zap(selected)
        b.zap(selected)
        precondition(b.zapped == [selected] && BoostZap.hint(zapped:b.zapped, hovered:0) == .restore(selected))
        let reopened = try JSONDecoder().decode(Boost.self, from: JSONEncoder().encode(b))
        precondition(reopened == b)
        let before = undo.popLast()!
        b.unzap(selected)
        precondition(b == before && b.zapped.isEmpty)
        let results = ["on": reopened.stylesheet,"undo": before.stylesheet,"restore": b.stylesheet]
        print(String(decoding: try JSONEncoder().encode(results),as: UTF8.self))
    }
}
