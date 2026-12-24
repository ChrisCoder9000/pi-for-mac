import AppKit
import CraCore
@main @MainActor enum CheckPortrait {
    typealias R = PortraitCaptureRenderer
    typealias P = PortraitCapture
    typealias Source = PortraitCaptureView.Source
    static func image(_ color:NSColor) -> NSImage {
        let ctx=CGContext(data:nil,width:56,height:32,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(color.usingColorSpace(.sRGB)!.cgColor)
        ctx.fill(CGRect(x:0,y:0,width:56,height:32))
        return NSImage(cgImage:ctx.makeImage()!,size:NSSize(width:1120,height:640))
    }
    static func assertTest(_ condition:Bool,_ message:String) {
        if !condition { fputs("FAIL \(message)\n", stderr); exit(1) }
    }
    static func preview(_ s:Source,_ c:P.Choices)->NSBitmapImageRep {
        // Render both paths into the same sRGB color space used for the exported PNG.
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:520,pixelsHigh:440,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!.retagging(with:.sRGB)!
        let ctx=NSGraphicsContext(bitmapImageRep:rep)!
        ctx.cgContext.translateBy(x:0,y:440)
        ctx.cgContext.scaleBy(x:2,y:-2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx.cgContext,flipped:true)
        drawPreview(s,c)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    static func rgb(_ img:NSBitmapImageRep,_ x:Int,_ y:Int)->[Int] {
        // Both contexts are tagged sRGB with packed RGBA8 data. Reading the raw bytes avoids
        // converting colorAt's calibrated NSColor a second time.
        precondition(img.colorSpace == .sRGB && img.bitmapFormat.rawValue == 0 && img.bitsPerPixel == 32)
        let at=y*img.bytesPerRow + x*4
        return (0..<3).map { Int(img.bitmapData![at+$0]) }
    }
    static func delta(_ a:[Int],_ b:[Int])->Int {
        zip(a,b).map{abs($0-$1)}.max()!
    }
    static func run(_ dark:Bool,_ style:P.Background) {
        let paper=NSColor(srgbRed:0.46,green:0.19,blue:0.38,alpha:1)
        let s=Source(page:image(dark ? .black:.white),siteColor:P.parseColor("#1F6FEB"),wallpaperURL:nil,wallpaper:image(paper))
        let site=P.Choices(background:style,colorPosition:0.16,hidesWatermark:false)
        let hidden=P.Choices(background:style,colorPosition:0.16,hidesWatermark:true)
        let thumb=preview(s,site)
        let withMark=R.render(source:s,choices:site)!.rep
        let plain=R.render(source:s,choices:hidden)!.rep
        let layout=P.layout(page:s.page.size,watermarkAspect:R.watermarkAspect)
        let w=withMark.pixelsWide, h=withMark.pixelsHigh, mark=layout.watermark!
        assertTest(w==5088 && w==plain.pixelsWide && h==plain.pixelsHigh,"bitmap bounds")
        let center=rgb(withMark,w/2,h/2)
        assertTest(delta(center,rgb(thumb,260,228))<=2 && (dark ? center.max()!<5 : center.min()!>250),"appearance \(center)")
        let small=rgb(thumb,40,118), large=rgb(plain,w/24,Int(Double(h)*0.07))
        assertTest(delta(small,large)<=12,"\(style) preview \(small) and output \(large)")
        if style == .wallpaper {
            assertTest(delta(large,[117,48,97])<=3,"wallpaper \(large)")}
        var label=0, glyph=0, outside=0
        for y in stride(from:0,to:h,by:17) {
            for x in stride(from:0,to:w,by:17) where !mark.insetBy(dx:-1,dy:-1).contains(CGPoint(x:x,y:y)) {
                if delta(rgb(withMark,x,y),rgb(plain,x,y))>2 { outside+=1 }
            }
        }
        for y in Int(mark.minY)..<Int(mark.maxY) {
            for x in Int(mark.minX)..<Int(mark.maxX) {
                if delta(rgb(withMark,x,y),rgb(plain,x,y))>8 {
                    if x<Int(mark.minX+mark.height) {glyph+=1} else {label+=1}
                }
            }
        }
        assertTest(glyph>50 && label>300 && outside==0,"mark \(glyph), label \(label), outside \(outside)")
        print("PASS",dark ? "dark" : "light",style,"5088px, background",small,large,"glyph",glyph,"text",label,"outside",outside)
    }
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        for dark in [false,true] {
            app.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            for style in P.Background.allCases {autoreleasepool {run(dark,style)}}
        }
    }
}
