import AppKit
import Foundation

func check(_ value: Bool, _ why: String) {
    guard value else { fputs("FAIL \(why)\n", stderr); exit(1) }
}
let board = NSPasteboard(name: .init("local.pi.synthetic.pi-eight-long"))
guard let data = board.data(forType: .png), let bitmap = NSBitmapImageRep(data: data) else {
    fputs("FAIL No PNG on the designated test pasteboard.\n", stderr);exit(1)
}
let h=bitmap.pixelsHigh, w=bitmap.pixelsWide
check(h >= 3500 && h <= 16002 && w < 2000, "unexpected size \(w) x \(h)")
let scale=Double(h)/28848.0
// Use a single conversion from the PNG color profile into a known sRGB RGBA8 surface.
let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                      space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
context.draw(bitmap.cgImage!, in:CGRect(x:0,y:0,width:w,height:h))
let pixels=context.data!.assumingMemoryBound(to:UInt8.self)
func color(_ x: Int,_ y: Int) -> (Int,Int,Int) {
    let px = Int((Double(x)*scale).rounded())
    let py = Int((Double(y)*scale).rounded())
    guard px>=0,px<w,py>=0,py<h else {return (-1,-1,-1)}
    let start=(py*w+px)*4
    return (Int(pixels[start]),Int(pixels[start+1]),Int(pixels[start+2]))
}
func decoded(_ n:Int) -> Int {
    var number=0
    for j in 0..<10 {
        let c=color(16*j+8,48+32*(n-1)+16)
        if c.0>153 && c.1>153 && c.2>153 {number += 1 << j}
    }
    return number
}
let differs=(1...900).filter { decoded($0) != $0 }
print("Size \(w)x\(h). First and last decoded rows \(decoded(1)) and \(decoded(900)). Changed rows \(differs.count).")
// Browser captures may carry a display profile. Test each solid patch for its
// distinctive channel contrast throughout the interior, away from antialiased edges.
for x in [490,520,550] {
    for dy in [36,48,60] {
        let frame=color(x,4000+dy), delayed=color(x,24020+dy)
        check(min(frame.0,frame.2)>170 && min(frame.0,frame.2)-frame.1>100, "missing document frame \(frame)")
        check(delayed.1>195 && delayed.1-max(delayed.0,delayed.2)>100, "missing delayed image \(delayed)")
    }
}
var red:[Int]=[]
for y in 0..<28848 {
    let c=color(180,y)
    if c.0>195 && c.0-max(c.1,c.2)>120 {red.append(y)}
}
check((red.first ?? 500)<3 && red.count>=28 && red.count<=36 && (red.last ?? 0)-(red.first ?? 0)<36, "header appears \(red.count) CSS pixels at \(red.prefix(2)) through \(red.suffix(2))")
print("Fixed header",red.first!,red.last!)
check(differs.isEmpty, "missing or repeated rows \(differs.prefix(10))")
print("PASS 900 unique numbered rows in order. One header, embedded frame, delayed image and the last row survived.")
board.clearContents()
