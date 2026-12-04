// Keys the green screen out of every frame of a GIF and writes a looping animated PNG, trimmed
// to the area any frame uses, plus a preview frame over a dark colour.
//
// usage: swift cutout.swift in.gif out.png preview.png [maxWidth]
//
// The artist's GIFs are rendered on flat green (#17E52F or so). A pixel's "greenness" is how far
// green rises above the brighter of red and blue: the screen is about 0.75, the sage plant and the
// teal desk about 0.1. Alpha fades out between 0.12 and 0.30, and the green that spills onto the
// edges is pulled back down to the red/blue level so nothing glows green on a dark background.
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2]), preview = URL(fileURLWithPath: args[3])
let maxWidth = args.count > 4 ? Double(args[4])! : 0
let source = CGImageSourceCreateWithURL(input as CFURL, nil)!
let count = CGImageSourceGetCount(source)
let ci = CIContext()
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

var frames: [(CGImage, Double)] = []
var minX = Int.max, minY = Int.max, maxX = 0, maxY = 0

for i in 0..<count {
    let frame = CGImageSourceCreateImageAtIndex(source, i, nil)!
    let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
    let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1

    let w = frame.width, h = frame.height
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(frame, in: CGRect(x: 0, y: 0, width: w, height: h))
    for y in 0..<h {
        for x in 0..<w {
            let i = (y * w + x) * 4
            let r = Double(rgba[i]) / 255, b = Double(rgba[i + 2]) / 255
            var g = Double(rgba[i + 1]) / 255
            let greenness = g - max(r, b)
            let a = 1 - min(max((greenness - 0.12) / 0.18, 0), 1)
            g = min(g, max(r, b) + 0.04)   // spill
            rgba[i] = UInt8(r * a * 255); rgba[i + 1] = UInt8(g * a * 255); rgba[i + 2] = UInt8(b * a * 255)
            rgba[i + 3] = UInt8(a * 255)
            if a > 0.1 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
        }
    }
    frames.append((ctx.makeImage()!, delay))
}

let pad = 4
let crop = CGRect(x: max(minX - pad, 0), y: max(minY - pad, 0),
                  width: min(maxX + pad, frames[0].0.width - 1) - max(minX - pad, 0) + 1,
                  height: min(maxY + pad, frames[0].0.height - 1) - max(minY - pad, 0) + 1)
let dest = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, frames.count, nil)!
CGImageDestinationSetProperties(dest, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary)
for (i, (frame, delay)) in frames.enumerated() {
    var image = CIImage(cgImage: frame.cropping(to: crop)!)
    if maxWidth > 0, image.extent.width > maxWidth {
        let s = maxWidth / image.extent.width
        image = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: s, kCIInputAspectRatioKey: 1])
    }
    let extent = image.extent.integral
    let cg = ci.createCGImage(image, from: extent, format: .RGBA8, colorSpace: sRGB)!
    CGImageDestinationAddImage(dest, cg, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: delay, kCGImagePropertyAPNGUnclampedDelayTime: delay]] as CFDictionary)
    if i == frames.count / 3 {
        let dark = CIImage(color: CIColor(red: 0.11, green: 0.09, blue: 0.22)).cropped(to: extent)
        let pv = CGImageDestinationCreateWithURL(preview as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(pv, ci.createCGImage(image.composited(over: dark), from: extent)!, nil)
        CGImageDestinationFinalize(pv)
    }
}
guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(output.path)") }
print("\(output.lastPathComponent): \(frames.count) frames, \(Int(crop.width))x\(Int(crop.height)) before scaling")
