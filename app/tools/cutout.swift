// Cuts the background out of every frame of a GIF with Vision's foreground mask and writes an
// animated PNG (looping) plus a preview frame over a dark colour.
// usage: swift cutout.swift in.gif out.png preview.png [maxWidth]
import Foundation
import Vision
import CoreImage
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2]), preview = URL(fileURLWithPath: args[3])
let maxWidth = args.count > 4 ? Double(args[4])! : 0
/// `--subject-only`: Vision's mask alone (no floating notes).
let subjectOnly = args.contains("--subject-only")
let source = CGImageSourceCreateWithURL(input as CFURL, nil)!
let count = CGImageSourceGetCount(source)
let ci = CIContext()
var frames: [(CGImage, Double)] = []
var minX = Int.max, minY = Int.max, maxX = 0, maxY = 0

for i in 0..<count {
    let frame = CGImageSourceCreateImageAtIndex(source, i, nil)!
    let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
    let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1

    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: frame)
    try! handler.perform([request])
    guard let result = request.results?.first else { fatalError("no subject in frame \(i)") }
    let mask = try! result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
    // Vision finds the character; the floating notes and sparkles it leaves out are the only
    // coloured things on a grey-white background, so any pixel with colour in it stays too.
    let w = frame.width, h = frame.height
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(frame, in: CGRect(x: 0, y: 0, width: w, height: h))
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    let mw = CVPixelBufferGetWidth(mask), mh = CVPixelBufferGetHeight(mask)
    let rowBytes = CVPixelBufferGetBytesPerRow(mask)
    let base = CVPixelBufferGetBaseAddress(mask)!
    // Colour, averaged over 7x7 (summed-area table), so the GIF's dither specks don't count.
    var sat = [Double](repeating: 0, count: (w + 1) * (h + 1))
    for y in 0..<h {
        var rowSum = 0.0
        for x in 0..<w {
            let i = (y * w + x) * 4
            let r = Double(rgba[i]), g = Double(rgba[i + 1]), b = Double(rgba[i + 2])
            rowSum += (max(r, g, b) - min(r, g, b)) / 255
            sat[(y + 1) * (w + 1) + x + 1] = sat[y * (w + 1) + x + 1] + rowSum
        }
    }
    let k = 3
    for y in 0..<h {
        let my = min(y * mh / h, mh - 1)
        let row = base.advanced(by: my * rowBytes).assumingMemoryBound(to: Float32.self)
        let y0 = max(y - k, 0), y1 = min(y + k + 1, h)
        for x in 0..<w {
            let x0 = max(x - k, 0), x1 = min(x + k + 1, w)
            let sum = sat[y1 * (w + 1) + x1] - sat[y0 * (w + 1) + x1] - sat[y1 * (w + 1) + x0] + sat[y0 * (w + 1) + x0]
            let mean = sum / Double((y1 - y0) * (x1 - x0))
            let i = (y * w + x) * 4
            let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
            let own = max(r, g, b) - min(r, g, b)
            let colour = min(max((mean - 0.06) / 0.06, 0), 1) * min(max((own - 0.04) / 0.06, 0), 1)
            let a = max(Double(row[min(x * mw / w, mw - 1)]), subjectOnly ? 0 : colour)
            rgba[i] = UInt8(r * a * 255); rgba[i + 1] = UInt8(g * a * 255); rgba[i + 2] = UInt8(b * a * 255)
            rgba[i + 3] = UInt8(a * 255)
        }
    }
    CVPixelBufferUnlockBaseAddress(mask, .readOnly)
    for y in 0..<h { for x in 0..<w where rgba[(y * w + x) * 4 + 3] > 8 {
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    } }
    frames.append((ctx.makeImage()!, delay))
}

// Every frame cut to the area any frame uses (plus a little room), then scaled.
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
    let cg = ci.createCGImage(image, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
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
