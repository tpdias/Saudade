// Draws the app icon: the clay record of the opening (`ClayRecordRenderer`), so both always match.
//
//   swiftc -O -parse-as-library -o /tmp/make_app_icon app/tools/make_app_icon.swift \
//       app/Sources/LofiBossa/Views/Character/ClayRecordRenderer.swift
//   /tmp/make_app_icon app/Assets.xcassets/AppIcon.appiconset
//
// - iOS: full-bleed 1024 PNGs for light, dark and tinted (the system applies the mask).
// - Mac: the light artwork in the macOS rounded square (824 of 1024, with the standard drop
//   shadow), at 16 to 512 @1x/@2x. The smaller, the closer it is seen.

import AppKit
import Metal

@main enum MakeAppIcon {
    static let light = ClayRecordRenderer.Ground.wall([0.165, 0.122, 0.333])      // #2a1f55
    static let dark = ClayRecordRenderer.Ground.wall([0.067, 0.055, 0.125])       // #110e20

    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            print("usage: make_app_icon <appiconset dir>")
            exit(1)
        }
        let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = try ClayRecordRenderer(device: device) else {
            fatalError("This Mac can't draw with Metal")
        }
        func art(_ ground: ClayRecordRenderer.Ground, room: Float = 2.62) -> CGImage {
            guard let image = renderer.still(.resting, on: ground, room: room, side: 1024) else { fatalError("Could not draw it") }
            return image
        }

        for (ground, file, opaque) in [(light, "AppIcon-iOS.png", true), (dark, "AppIcon-iOS-dark.png", true),
                                       (.grey, "AppIcon-iOS-tinted.png", false)] {
            let image = art(ground)
            try render(pixels: 1024, to: iconset.appendingPathComponent(file), opaque: opaque) { cg, side in
                cg.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
        }

        let large = art(light), small = art(light, room: 2.3), tiny = art(light, room: 1.9), tiniest = art(light, room: 1.4)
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
                    cg.draw(pixels <= 16 ? tiniest : pixels <= 32 ? tiny : pixels <= 64 ? small : large, in: tile)
                    cg.restoreGState()
                }
            }
        }
        print("Wrote \(iconset.path)")
    }

    /// Draws into a square bitmap of `pixels` and writes a PNG.
    static func render(pixels: Int, to url: URL, opaque: Bool = false, draw: (CGContext, CGFloat) -> Void) throws {
        let cg = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: opaque ? CGImageAlphaInfo.noneSkipLast.rawValue
                                              : CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.interpolationQuality = .high
        draw(cg, CGFloat(pixels))
        let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}
