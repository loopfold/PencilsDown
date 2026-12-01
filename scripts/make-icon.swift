// Builds PencilsDown/Assets.xcassets/AppIcon.appiconset from a flat icon render.
// Usage: swift scripts/make-icon.swift Design/icon-source.jpg
//
// The source has a fake (baked-in) checkerboard background. The icon body is the only
// saturated area, so we find its bounds, crop it, re-mask it with a clean rounded rect and
// place it on a transparent canvas using Apple's macOS icon grid (824 pt body in 1024, with shadow).
import AppKit

let srcPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Design/icon-source.jpg"
let outDir = "PencilsDown/Assets.xcassets/AppIcon.appiconset"

guard let src = NSImage(contentsOfFile: srcPath) else { fatalError("can't read \(srcPath)") }
var proposed = CGRect(origin: .zero, size: src.size)
let image = src.cgImage(forProposedRect: &proposed, context: nil, hints: nil)!
let w = image.width, h = image.height

// Pixels, row 0 = top (same orientation as CGImage.cropping).
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let scan = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: rgb,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
scan.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
let px = scan.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)

// Count saturated pixels per row/column; checkerboard and grey shadow are unsaturated.
var rows = [Int](repeating: 0, count: h), cols = [Int](repeating: 0, count: w)
for y in 0..<h {
    for x in 0..<w {
        let i = (y * w + x) * 4
        let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
        if max(r, g, b) - min(r, g, b) > 40 { rows[y] += 1; cols[x] += 1 }
    }
}
let minCount = 20  // ignore stray JPEG noise
let top = rows.firstIndex { $0 > minCount }!, bottom = rows.lastIndex { $0 > minCount }!
let left = cols.firstIndex { $0 > minCount }!, right = cols.lastIndex { $0 > minCount }!
let inset = 4  // trim anti-aliased fringe that still carries checkerboard
let bodyRect = CGRect(x: left + inset, y: top + inset, width: right - left - 2 * inset, height: bottom - top - 2 * inset)
print("body:", bodyRect)
let body = image.cropping(to: bodyRect)!

func render(_ n: Int) -> CGImage {
    let s = CGFloat(n) / 1024
    let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let frame = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let radius = 0.235 * frame.width  // slightly rounder than the source so its corners never peek out
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 20 * s,
                  color: CGColor(gray: 0, alpha: 0.3))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    ctx.draw(body, in: frame)
    ctx.endTransparencyLayer()
    return ctx.makeImage()!
}

func writePNG(_ img: CGImage, _ path: String) {
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}

try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
var entries: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let file = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        writePNG(render(pt * scale), "\(outDir)/\(file)")
        entries.append(#"{"filename":"\#(file)","idiom":"mac","scale":"\#(scale)x","size":"\#(pt)x\#(pt)"}"#)
    }
}
let json = #"{"images":[\#(entries.joined(separator: ","))],"info":{"author":"xcode","version":1}}"#
try! json.write(toFile: "\(outDir)/Contents.json", atomically: true, encoding: .utf8)
try! #"{"info":{"author":"xcode","version":1}}"#.write(toFile: "PencilsDown/Assets.xcassets/Contents.json",
                                                      atomically: true, encoding: .utf8)
print("wrote \(entries.count) icons to \(outDir)")
