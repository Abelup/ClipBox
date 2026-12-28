import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha).cgColor
}

func draw(_ c: CGContext, small: Bool) {
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat,
             _ colors: [Int], depth: CGFloat = 0, angle: CGFloat = 0) {
        c.saveGState()
        c.translateBy(x: x + w/2, y: y + h/2)
        c.rotate(by: angle * .pi/180)
        let rect = CGRect(x: -w/2, y: -h/2, width: w, height: h)
        let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        if depth > 0 {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -depth * 0.55), blur: depth, color: color(0x001450, 0.42))
            c.addPath(path)
            c.setFillColor(color(colors.last!))
            c.fillPath()
            c.restoreGState()
        }
        c.addPath(path)
        c.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: colors.map { color($0) } as CFArray, locations: nil)!
        c.drawLinearGradient(gradient, start: CGPoint(x: -w/6,y: h/2), end: CGPoint(x:w/6,y:-h/2),
                             options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
        c.addPath(path)
        c.setStrokeColor(color(0xffffff, 0.38))
        c.setLineWidth(6)
        c.strokePath()
        c.restoreGState()
    }
    box(100,100,824,824,186,[0x40baff,0x1567ef,0x2029ab],depth:24)
    box(243,257,457,503,76,[0x8cfff0,0x1bd7d6],depth:32,angle:12)
    c.saveGState()
    c.translateBy(x: 543,y: 478)
    c.rotate(by: -0.10472)
    box(-225,-248,450,496,71,[0xffffff,0xffffff,0xd7eaff],depth:30)
    let line: CGFloat = small ? 47 : 34
    box(-155,74,175,line,line/2,[0x409eff,0x2468ed])
    box(-155,-19,small ? 292 : 251,line,line/2,[0x85b0f6,0x77a6ef])
    box(-155,-112,small ? 190 : 152,line,line/2,[0x85b0f6,0x77a6ef])
    c.restoreGState()
    c.saveGState()
    c.translateBy(x: 686,y: 691)
    c.rotate(by: -0.36)
    let wire = CGMutablePath()
    wire.move(to: CGPoint(x: 92,y: -106))
    wire.addLine(to: CGPoint(x: 92,y: 52))
    wire.addArc(center: CGPoint(x: 0,y: 52), radius: 92, startAngle: 0, endAngle: .pi, clockwise: false)
    wire.addLine(to: CGPoint(x: -92,y: -80))
    wire.addArc(center: CGPoint(x: -33,y: -80), radius: 59, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
    wire.addLine(to: CGPoint(x: 26,y: 36))
    c.setLineCap(.round)
    func stroke(_ width: CGFloat, _ hex: Int, _ offset: CGFloat) {
        c.saveGState()
        c.translateBy(x:0,y:offset)
        c.addPath(wire)
        c.setStrokeColor(color(hex))
        c.setLineWidth(width)
        c.strokePath()
        c.restoreGState()
    }
    let width: CGFloat = small ? 49 : 43
    c.saveGState()
    c.setShadow(offset: CGSize(width:0,height:-10),blur:14,color:color(0x331700,0.38))
    stroke(width,0xc64a0b,-5)
    c.restoreGState()
    stroke(width,0xff8613,0)
    stroke(width * 0.78,0xffad1a,3)
    stroke(width * 0.35,0xffd45b,7)
    c.restoreGState()
}

for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        let context = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let ratio = CGFloat(pixels)/1024
        context.scaleBy(x:ratio,y:ratio)
        draw(context,small:pixels <= 64)
        let bitmap = NSBitmapImageRep(cgImage:context.makeImage()!)
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(size)x\(size)\(suffix).png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name))
    }
}
