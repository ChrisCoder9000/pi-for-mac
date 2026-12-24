import AppKit

@main enum Probe {
    static let root = URL(fileURLWithPath:ProcessInfo.processInfo.environment["PI_DATA_DIR"]!)
    static let profile = UUID(uuidString:"12121212-1212-1212-1212-121212121212")!
    static let store = PiNoteStore(root:root,profile:profile)
    static let samples = ["Café π e\u{301} 👩🏽‍💻","مرحباً بالعالم 👋 שלום"]
    static func url(_ index: Int) -> String { "https://fixture.invalid/docs?part=\(index)&keep=yes#source" }
    static func plain(_ index: Int) -> String { "\n\n- " + samples[index] + "\n- [\(samples[index])](\(url(index)))\n\n1. \(samples[index])\n2. ✓" }
    static func paste(_ editor:Editor, _ raw:String, rich:Bool) {
        let pb = NSPasteboard.general
        if rich {
            let item = NSAttributedString(string:raw,attributes:[.font:NSFont.boldSystemFont(ofSize:14)])
            pb.rich = item.rtf(from:NSRange(location:0,length:item.length),documentAttributes:[:])!
            pb.plain = "wrong plain fallback"
            pb.types = [.rtf,.string]
        } else {
            pb.rich = nil
            pb.plain = raw
            pb.types = [.string]
        }
        let text = editor.bodyView
        text.setSelectedRange(.init(location:text.string.utf16.count,length:0))
        text.step { text.paste(nil) }
    }
    static func create(_ index:Int) throws {
        let record = try store.create(title:"Same title")
        let editor = Editor(store,record)
        let text = editor.bodyView
        paste(editor,samples[index],rich:true)
        precondition(editor.notice.contains("attachments are omitted"))
        precondition(text.string == "**" + samples[index] + "**", "rtf: " + text.string)
        let rich = text.string
        paste(editor,plain(index),rich:false)
        let both = rich + plain(index)
        precondition(text.string.utf8.elementsEqual(both.utf8))
        editor.undo()
        precondition(text.string == rich)
        editor.redo()
        precondition(text.string == both)
        paste(editor,"discard",rich:false)
        editor.undo()
        precondition(text.string == both)
        editor.flush()
        precondition(editor.note.body == both && editor.note.revision == 2)
        try both.write(to:root.appendingPathComponent("expected-\(index).txt"),atomically:true,encoding:.utf8)
        print("PASS C02 — rich and plain paste through production paste, undo, redo, second undo and production save for sample \(index+1)")
    }
    static func reopen(_ sample:Int) throws {
        let expected = try String(contentsOf:root.appendingPathComponent("expected-\(sample).txt"),encoding:.utf8)
        let key = try store.index().entries.first{$0.body.contains(url(sample))}!.id
        let loaded = try store.load(key)
        precondition(!loaded.recovered && loaded.note.body.utf8.elementsEqual(expected.utf8))
        let app = AppDelegate()
        app.store.current = profile
        let editor = Editor(store,loaded.note)
        editor.connect(app,profile:profile)
        let view = PiNoteMarkdown.preview(editor.bodyView.string)
        precondition(view.string.contains("•  "+samples[sample]) && view.string.contains("1. "+samples[sample]))
        var links:[(Any,Int)] = []
        view.enumerateAttribute(.link,in:NSRange(location:0,length:view.length)) { link,range,_ in
            if let link { links.append((link,range.location)) }
        }
        precondition(links.count == 1)
        let (link,position) = links[0]
        func follow(_ address:Any) {
            precondition(editor.textView(editor.bodyView,clickedOnLink:address,at:position))
        }
        follow(link)
        precondition(app.store.requests.count == 1 && app.store.requests[0].0 == url(sample) && app.store.requests[0].1 == app.main!.windowID)
        app.store.current = UUID()
        follow(link)
        app.store.current = profile
        app.main!.isIncognito = true
        follow(link)
        app.main!.isIncognito = false
        follow("file:///never")
        precondition(app.store.requests.count == 1)
        let after = try store.load(key)
        precondition(after.note == loaded.note && after.note.body.utf8.elementsEqual(expected.utf8))
        print("PASS C02 — separate launch, exact saved text, list preview and production link routing to the intended tab for sample \(sample+1), with wrong profile, private and non-web links refused")
    }
    static func main() throws {
        for i in samples.indices {
            if CommandLine.arguments.last == "create" { try create(i); try formattingTools(i) }
            else { try reopen(i) }
        }
        if CommandLine.arguments.last == "reopen" { try portability() }
    }
}

extension Probe {
    static func formattingTools(_ sample:Int) throws {
        let local = PiNoteStore(root:root,profile:UUID())
        let title = samples[sample]
        for (index,tool) in PiNoteMarkdown.Tool.allCases.enumerated() {
            let wants: String
            switch tool {
            case .heading: wants = "# " + title
            case .bold: wants = "**" + title + "**"
            case .italic: wants = "*" + title + "*"
            case .code: wants = "\u{60}" + title + "\u{60}"
            case .numbers: wants = "1. " + title
            case .bullets: wants = "- " + title
            case .link: wants = "[" + title + "](https://example.com)"
            }
            let editor = Editor(local, try local.create(title:"Formatting",body:title))
            let text = editor.bodyView
            text.setSelectedRange(NSRange(location:0,length:title.utf16.count))
            text.step { editor.apply(index) }
            precondition(text.string == wants)
            if tool == .link {
                precondition((text.string as NSString).substring(with:text.selectedRange()) == "https://example.com")
            }
            editor.undo()
            precondition(text.string == title)
            editor.redo()
            editor.flush()
            let persisted = try local.load(editor.note.id)
            precondition(persisted.note.body == wants)
        }
        print("PASS C02 — all seven editor formatting actions, undo, redo, URL selection and persistence for sample \(sample+1)")
    }

    static func portability() throws {
        let local = PiNoteStore(root:root,profile:UUID())
        let destination = PiNoteStore(root:root,profile:UUID())
        let name = "Duplicate title π"
        let attachment = root.appendingPathComponent("source.txt")
        let bytes = Data("a linked resource, never edited by the importer".utf8)
        try bytes.write(to:attachment)
        let bodies = samples.enumerated().map { index,sample in
            sample + "\n\n[External](\(url(index)))\n[Local](\(attachment.absoluteString))\n![Image](https://fixture.invalid/\(index).png)\n\n~~retained markup~~"
        }
        let originals = try bodies.map { text -> PiNote in
            let first = try local.create(title:name,body:text)
            return try local.save(first,title:name,body:text+"\nFinal")
        }
        let single = root.appendingPathComponent("one.md")
        try originals[0].markdown.write(to:single)
        let reimported = try destination.importText(from:single)
        precondition(reimported.title == name && reimported.body == originals[0].body)
        let folder = try local.exportAll(local.index().entries,into:root)
        let entries = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        precondition(entries.count == 2 && Set(entries.map(\.lastPathComponent)).count == 2)
        let malformed = folder.appendingPathComponent("bad.md")
        try Data([0xff,0xff]).write(to:malformed)
        let batch = PiNoteStore(root:root,profile:UUID())
        var refused = 0
        for file in [entries[0],malformed,entries[1]] {
            do { _ = try batch.importText(from:file) }
            catch PiNoteStore.Failure.invalidText { refused += 1 }
        }
        let records = try batch.index().entries
        precondition(records.count == 2 && refused == 1 && records.allSatisfy{ $0.title == name })
        precondition(Set(records.map{Data($0.body.utf8)}) == Set(originals.map{Data($0.body.utf8)}))
        for note in records {
            precondition(note.body.components(separatedBy:"](").count - 1 == 3)
            precondition(note.body.contains(attachment.absoluteString))
            precondition(note.body.components(separatedBy:"![").count - 1 == 1)
        }
        let source = try Data(contentsOf:attachment)
        precondition(source == bytes)
        let damaged = local.folder.appendingPathComponent(originals[0].id.uuidString+".json")
        try Data("damaged".utf8).write(to:damaged)
        let recovered = try local.load(originals[0].id)
        let unaffected = try local.load(originals[1].id)
        precondition(recovered.recovered && recovered.note.body == bodies[0] && unaffected.note == originals[1])
        print("PASS C04 — single and duplicate-title batch Markdown, two exact bodies, six intact resource references, unchanged local resource, malformed file skipped and prior revision recovered")
        let editor = Editor(batch, records[0])
        let pb = NSPasteboard.general
        pb.rich = nil
        pb.plain = "Plain fallback"
        pb.types = [.html,.string]
        editor.bodyView.step { editor.bodyView.paste(nil) }
        precondition(editor.notice == "Pasted text only. HTML styling is omitted.")
        pb.plain = nil
        pb.types = []
        editor.bodyView.step { editor.bodyView.paste(nil) }
        precondition(editor.notice.contains("File attachments are unsupported"))
        let omission = PiNoteMarkdown.convertedPaste(NSAttributedString(string:"Text \u{fffc}"))
        precondition(omission == "Text [Attachment omitted]")
        print("PASS C04 — production pasted-HTML warning, unsupported-file warning and rich attachment omission marker")
        print("GAP C04 — Markdown references survive but binary attachments are not embedded or transferred, and rich historical snapshots are not reconstructed")
    }
}
