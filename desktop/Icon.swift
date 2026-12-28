import AppKit

let out = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1).cgColor }
let box = CGRect(x: 70, y: 70, width: 884, height: 884)
ctx.addPath(CGPath(roundedRect: box, cornerWidth: 198, cornerHeight: 198, transform: nil))
ctx.clip()
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(0.13,0.28,0.29),color(0.035,0.085,0.10)] as CFArray, locations: [0,1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 100,y: 930), end: CGPoint(x: 900,y: 80), options: [])
func polygon(_ points: [(CGFloat,CGFloat)], _ fill: CGColor) {
    ctx.beginPath(); ctx.move(to: CGPoint(x: points[0].0,y: points[0].1))
    for p in points.dropFirst() { ctx.addLine(to: CGPoint(x:p.0,y:p.1)) }
    ctx.closePath(); ctx.setFillColor(fill); ctx.fillPath()
}
polygon([(512,840),(805,684),(805,339),(512,180),(219,339),(219,684)],color(0.31,0.83,0.74))
let ink = color(0.06,0.19,0.20)
polygon([(512,744),(735,627),(512,511),(289,627)],ink)
polygon([(289,547),(479,445),(479,267),(289,369)],ink)
polygon([(545,445),(735,547),(735,369),(545,267)],ink)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
