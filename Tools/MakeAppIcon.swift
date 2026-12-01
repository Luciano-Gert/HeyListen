// Generates the Hey Listen app icon: a glowing fairy (orb + four translucent wings) on a red squircle.
// Usage: swift Tools/MakeAppIcon.swift out_1024.png
// Then: for px in 16 32 64 128 256 512 1024; do sips -z $px $px out_1024.png --out HeyListen/Assets.xcassets/AppIcon.appiconset/icon_$px.png; done
import AppKit

let px = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: px, height: px)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let S = CGFloat(px)

// ── Squircle background (macOS icon grid: 824pt body in a 1024 canvas) ──────────
let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor.black.setFill(); bodyPath.fill()
ctx.restoreGState()

ctx.saveGState()
bodyPath.addClip()
NSGradient(colors: [NSColor(red: 0.93, green: 0.22, blue: 0.24, alpha: 1),
                    NSColor(red: 0.55, green: 0.04, blue: 0.10, alpha: 1)])!.draw(in: body, angle: -90)

let center = CGPoint(x: S / 2, y: S / 2 + 10)

// Big soft glow behind the fairy
let glow = NSGradient(colors: [NSColor(red: 1.0, green: 0.88, blue: 0.80, alpha: 0.60),
                               NSColor(red: 1.0, green: 0.60, blue: 0.55, alpha: 0.20),
                               NSColor(red: 1.0, green: 0.50, blue: 0.50, alpha: 0.0)],
                      atLocations: [0, 0.45, 1], colorSpace: .deviceRGB)!
glow.draw(fromCenter: center, radius: 0, toCenter: center, radius: 400, options: [])

// ── Wings: slim ellipses that start at the orb and sweep outward ───────────────
func wing(angle: CGFloat, length: CGFloat, width: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle * .pi / 180)
    let rect = CGRect(x: 40, y: -width / 2, width: length, height: width)
    let path = NSBezierPath(ovalIn: rect)
    NSGradient(colors: [NSColor(red: 1.0, green: 0.97, blue: 0.95, alpha: 0.85),
                        NSColor(red: 1.0, green: 0.85, blue: 0.85, alpha: 0.30)])!.draw(in: path, angle: 0)
    NSColor.white.withAlphaComponent(0.85).setStroke()
    path.lineWidth = 5
    path.stroke()
    let vein = NSBezierPath()
    vein.move(to: CGPoint(x: 70, y: 0)); vein.line(to: CGPoint(x: 40 + length - 40, y: 0))
    NSColor.white.withAlphaComponent(0.45).setStroke(); vein.lineWidth = 4; vein.stroke()
    ctx.restoreGState()
}
wing(angle: 28,  length: 330, width: 128)   // upper right
wing(angle: 152, length: 330, width: 128)   // upper left
wing(angle: -24, length: 235, width: 92)    // lower right
wing(angle: 204, length: 235, width: 92)    // lower left

// ── Orb (the fairy's body) ──────────────────────────────────────────────────────
let orbGlow = NSGradient(colors: [NSColor.white,
                                  NSColor(red: 1.0, green: 0.93, blue: 0.88, alpha: 0.95),
                                  NSColor(red: 1.0, green: 0.70, blue: 0.65, alpha: 0.0)],
                         atLocations: [0, 0.35, 1], colorSpace: .deviceRGB)!
orbGlow.draw(fromCenter: center, radius: 0, toCenter: center, radius: 190, options: [])
NSColor.white.setFill()
NSBezierPath(ovalIn: CGRect(x: center.x - 62, y: center.y - 62, width: 124, height: 124)).fill()

// ── Sparkles ────────────────────────────────────────────────────────────────────
func sparkle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: CGFloat) {
    let p = NSBezierPath()
    p.move(to: CGPoint(x: x, y: y + r))
    p.curve(to: CGPoint(x: x + r, y: y), controlPoint1: CGPoint(x: x + r * 0.12, y: y + r * 0.12), controlPoint2: CGPoint(x: x + r * 0.12, y: y + r * 0.12))
    p.curve(to: CGPoint(x: x, y: y - r), controlPoint1: CGPoint(x: x + r * 0.12, y: y - r * 0.12), controlPoint2: CGPoint(x: x + r * 0.12, y: y - r * 0.12))
    p.curve(to: CGPoint(x: x - r, y: y), controlPoint1: CGPoint(x: x - r * 0.12, y: y - r * 0.12), controlPoint2: CGPoint(x: x - r * 0.12, y: y - r * 0.12))
    p.curve(to: CGPoint(x: x, y: y + r), controlPoint1: CGPoint(x: x - r * 0.12, y: y + r * 0.12), controlPoint2: CGPoint(x: x - r * 0.12, y: y + r * 0.12))
    NSColor.white.withAlphaComponent(a).setFill(); p.fill()
}
sparkle(300, 730, 34, 0.9)
sparkle(735, 760, 24, 0.75)
sparkle(760, 300, 30, 0.8)
sparkle(270, 290, 18, 0.6)
sparkle(640, 830, 14, 0.55)
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
