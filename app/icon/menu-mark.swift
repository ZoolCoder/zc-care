// Optical adaptation of the ZoolCoder pinwheel in mark.svg. The larger
// center and wider seams keep the four blades distinct at 18 points.
import AppKit

let resources = URL(fileURLWithPath: CommandLine.arguments[1])
let artwork = URL(fileURLWithPath: CommandLine.arguments[2])
var page = CGRect(x: 0, y: 0, width: 18, height: 18)

func rotated(_ path: CGPath, by quarterTurns: Int) -> CGPath {
    var t = CGAffineTransform(translationX: 9, y: 9)
        .rotated(by: CGFloat(quarterTurns) * .pi / 2)
        .translatedBy(x: -9.29, y: -8.70)
    return path.copy(using: &t)!
}

let blade = CGMutablePath()
blade.move(to: CGPoint(x: 0.65, y: 8.95))
blade.addCurve(to: CGPoint(x: 6, y: 15.4), control1: CGPoint(x: 0.65, y: 13.2), control2: CGPoint(x: 2.5, y: 15.4))
blade.addLine(to: CGPoint(x: 7.9, y: 15.4))
blade.addQuadCurve(to: CGPoint(x: 8.4, y: 14.9), control: CGPoint(x: 8.4, y: 15.4))
blade.addCurve(to: CGPoint(x: 2.1, y: 8.45), control1: CGPoint(x: 8.25, y: 10.6), control2: CGPoint(x: 5.65, y: 8.45))
blade.addLine(to: CGPoint(x: 1.15, y: 8.45))
blade.addQuadCurve(to: CGPoint(x: 0.65, y: 8.95), control: CGPoint(x: 0.65, y: 8.45))
blade.closeSubpath()

let spark = CGMutablePath()
spark.move(to: CGPoint(x: 9, y: 11.65))
for i in 0..<4 {
    let t = CGAffineTransform(translationX: 9, y: 9).rotated(by: CGFloat(i) * .pi / 2)
    spark.addCurve(to: CGPoint(x: -2.65, y: 0), control1: CGPoint(x: -0.42, y: 0.64),
                   control2: CGPoint(x: -0.64, y: 0.42), transform: t)
}
spark.closeSubpath()

// Preserve the system's light, dark and selected status item colors.
let data = NSMutableData()
let pdf = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &page, nil)!
pdf.beginPDFPage(nil)
for i in 0..<4 { pdf.addPath(rotated(blade, by: i)) }
pdf.addPath(spark)
pdf.fillPath()
pdf.endPDFPage()
pdf.closePDF()
try data.write(to: resources.appendingPathComponent("MenuBarMark.pdf"))

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// A colored version of the same paths for the panel header.
let pixels = 396
let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: 20, y: 20)
ctx.translateBy(x: 0.9, y: 0.9)
let shades: [[UInt32]] = [
    [0xDFFFFF, 0x52F1FC, 0x097BFA, 0x83EAFF],
    [0xA5FBFF, 0x419BFF, 0x2535C7, 0x78BCFF],
    [0xE7DCFF, 0xB178FF, 0x5722BE, 0xC395FF],
    [0xE1F6FF, 0x7DC4FF, 0x505BEE, 0xADAAFF]
]
for (i, colors) in shades.enumerated() {
    let path = rotated(blade, by: i)
    let box = path.boundingBoxOfPath
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: nil, colors: colors.map { color($0) } as CFArray,
                              locations: [0, 0.22, 0.84, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: box.midX - 1, y: box.maxY),
                           end: CGPoint(x: box.midX + 1, y: box.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.setStrokeColor(color(0xFFFFFF, 0.72))
    ctx.setLineWidth(0.32)
    ctx.addPath(path)
    ctx.strokePath()
    ctx.restoreGState()
}
ctx.addPath(spark)
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: artwork.appendingPathComponent("zoolcoder.png"))
