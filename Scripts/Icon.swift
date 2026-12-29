import AppKit

func color(_ value: Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(value >> 16)/255, green:CGFloat((value >> 8) & 255)/255, blue:CGFloat(value & 255)/255, alpha:alpha)
}
func icon(_ n:Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let gc = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    gc.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
    let rect = NSRect(x:92,y:92,width:840,height:840)
    let tile = NSBezierPath(roundedRect:rect,xRadius:191,yRadius:191)
    gc.cgContext.setShadow(offset:CGSize(width:0,height:-16),blur:25,color:color(0x000c2a,0.28).cgColor)
    color(0x004944).setFill()
    tile.fill()
    gc.cgContext.setShadow(offset:.zero,blur:0,color:nil)
    NSGradient(starting:color(0x22c7ae),ending:color(0x005057))!.draw(in:tile,angle:-70)
    color(0xffffff,0.25).setStroke()
    tile.lineWidth = 4
    tile.stroke()
    func layer(_ y:CGFloat,_ tint:Int) {
        let p = NSBezierPath()
        p.move(to:NSPoint(x:267,y:y-31))
        p.curve(to:NSPoint(x:267,y:y+31),controlPoint1:NSPoint(x:226,y:y-10),controlPoint2:NSPoint(x:226,y:y+10))
        p.line(to:NSPoint(x:467,y:y+139))
        p.curve(to:NSPoint(x:557,y:y+139),controlPoint1:NSPoint(x:499,y:y+156),controlPoint2:NSPoint(x:525,y:y+156))
        p.line(to:NSPoint(x:757,y:y+31))
        p.curve(to:NSPoint(x:757,y:y-31),controlPoint1:NSPoint(x:798,y:y+10),controlPoint2:NSPoint(x:798,y:y-10))
        p.line(to:NSPoint(x:557,y:y-139))
        p.curve(to:NSPoint(x:467,y:y-139),controlPoint1:NSPoint(x:525,y:y-156),controlPoint2:NSPoint(x:499,y:y-156))
        p.close()
        color(tint).setFill()
        p.fill()
    }
    gc.cgContext.setShadow(offset:CGSize(width:0,height:-16),blur:18,color:color(0x003637,0.4).cgColor)
    layer(388,0x50deca)
    layer(513,0xa3fae6)
    layer(638,0xffffff)
    color(0xffca65).setFill()
    NSBezierPath(ovalIn:NSRect(x:568,y:200,width:244,height:244)).fill()
    gc.cgContext.setShadow(offset:.zero,blur:0,color:nil)
    color(0x004e4e).setFill()
    NSBezierPath(roundedRect:NSRect(x:614,y:300,width:152,height:44),xRadius:22,yRadius:22).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}
let root = URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let name = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try icon(n*scale).write(to:root.appendingPathComponent(name))
    }
}
