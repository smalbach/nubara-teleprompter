// Renders Assets/AppIcon.svg into Assets/AppIcon.icns (run from the project root).
import AppKit

let svg = URL(fileURLWithPath: "Assets/AppIcon.svg")
guard let image = NSImage(contentsOf: svg) else { fatalError("cannot load SVG") }
let iconset = URL(fileURLWithPath: "Assets/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// No 16/32 px versions: at those sizes the tile edge blurs and macOS puts the icon inside a
// gray tile. Without them it scales down a larger one, which keeps the right shape.
for size in [128, 256, 512] {
    try! png(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try! png(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try! png(1024).write(to: URL(fileURLWithPath: "Assets/AppIcon.png"))
