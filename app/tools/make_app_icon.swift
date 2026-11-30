#!/usr/bin/env swift
// Builds the app icon from Saudade's layered SVGs.
//
//   swift app/tools/make_app_icon.swift docs/design/saudade/assets/AppIcon \
//       app/Assets.xcassets/AppIcon.appiconset docs/design/icon
//
// - iOS: full-bleed 1024 PNGs for light, dark and tinted (the system applies the mask).
// - Mac: the light artwork in the macOS rounded square (824 of 1024, with the standard drop
//   shadow), at 16 to 512 @1x/@2x.
// - docs/design/icon: the three SVGs and each of their groups (`background`, `disc`, `label`,
//   `bars`) as its own SVG, to rebuild the icon in Icon Composer (glass on `label` and `bars`).

import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count == 4 else {
    print("usage: make_app_icon.swift <AppIcon svg dir> <appiconset dir> <layers out dir>")
    exit(1)
}
let src = URL(fileURLWithPath: args[1])
let iconset = URL(fileURLWithPath: args[2])
let docs = URL(fileURLWithPath: args[3])
let fm = FileManager.default

func svg(_ appearance: String) -> URL { src.appendingPathComponent("AppIcon-\(appearance).svg") }

/// Draws into a square bitmap of `pixels` and writes a PNG.
func render(pixels: Int, to url: URL, opaque: Bool = false, draw: (CGContext, CGFloat) -> Void) throws {
    let cg = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: opaque ? CGImageAlphaInfo.noneSkipLast.rawValue
                                          : CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
    draw(cg, CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

func image(_ url: URL) -> NSImage {
    guard let image = NSImage(contentsOf: url) else { fatalError("Could not load \(url.path)") }
    return image
}

// MARK: iOS

for (appearance, file, opaque) in [("light", "AppIcon-iOS.png", true),
                                   ("dark", "AppIcon-iOS-dark.png", true),
                                   ("tinted", "AppIcon-iOS-tinted.png", false)] {
    let art = image(svg(appearance))
    try render(pixels: 1024, to: iconset.appendingPathComponent(file), opaque: opaque) { _, side in
        art.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    }
}

// MARK: Mac

let macArt = image(svg("light"))
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: pixels, to: iconset.appendingPathComponent(name)) { cg, side in
            let k = side / 1024
            let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
            let shape = CGPath(roundedRect: tile, cornerWidth: 185.4 * k, cornerHeight: 185.4 * k, transform: nil)
            // Drop shadow (macOS icon grid: 28 px blur, 12 px down, 50% black at 1024).
            if pixels >= 32 {
                cg.saveGState()
                cg.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k,
                             color: NSColor.black.withAlphaComponent(0.5).cgColor)
                cg.addPath(shape); cg.setFillColor(NSColor.black.cgColor); cg.fillPath()
                cg.restoreGState()
            }
            cg.saveGState()
            cg.addPath(shape); cg.clip()
            macArt.draw(in: tile)
            cg.restoreGState()
        }
    }
}

// MARK: Icon Composer sources

try? fm.removeItem(at: docs)
try fm.createDirectory(at: docs.appendingPathComponent("layers"), withIntermediateDirectories: true)
let groups = ["background", "disc", "label", "bars"]
for appearance in ["light", "dark", "tinted"] {
    let text = try String(contentsOf: svg(appearance), encoding: .utf8)
    try text.write(to: docs.appendingPathComponent("AppIcon-\(appearance).svg"), atomically: true, encoding: .utf8)
    let header = String(text[..<text.range(of: ">")!.upperBound])
    let dir = docs.appendingPathComponent("layers/\(appearance)")
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    for (i, group) in groups.enumerated() {
        guard let line = text.split(separator: "\n").first(where: { $0.contains("<g id=\"\(group)\"") }) else { continue }
        // The tinted icon has an empty background: the system draws it.
        if line.contains("<g id=\"\(group)\"></g>") { continue }
        try "\(header)\n\(line)\n</svg>\n".write(to: dir.appendingPathComponent("\(i + 1)-\(group).svg"),
                                                atomically: true, encoding: .utf8)
    }
}
print("Wrote \(iconset.path) and \(docs.path)")
