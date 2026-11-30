#!/usr/bin/env swift
// Turns Saudade's two-layer SVG glyphs into custom SF Symbol templates.
//
//   swift app/tools/make_glyph_symbols.swift \
//       docs/design/saudade/assets/Icons app/Assets.xcassets/Glyphs
//
// Each source SVG is a 24 x 24 drawing with a `line` group (1.75 round strokes)
// and an `accent` group (solid fills). SF Symbols only take filled outlines, so
// the strokes are outlined with Core Graphics, overlaps are merged, and the two
// groups become two layers: `line` is hierarchical primary and `accent` is
// hierarchical secondary, so `.symbolRenderingMode(.palette)` tints them apart.
// The same outline is written for Ultralight, Regular and Black, so the glyph
// keeps its drawn weight and scales with the text size.
//
// Needs macOS 14 or later (CGPath.normalized).

import CoreGraphics
import Foundation

// MARK: - SVG parsing

struct Shape {
    var path: CGPath
    var group: String
}

final class GlyphParser: NSObject, XMLParserDelegate {
    private var transforms: [CGAffineTransform] = [.identity]
    private var groups: [String?] = []
    private(set) var shapes: [Shape] = []
    private(set) var strokeWidth: CGFloat = 1.75

    private var currentGroup: String? { groups.last { $0 != nil } ?? nil }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes a: [String: String] = [:]) {
        let local = (a["transform"].map(parseTransform) ?? .identity)
            .concatenating(transforms.last!)
        transforms.append(local)
        if name == "g" {
            groups.append(a["id"])
            if a["id"] == "line", let w = a["stroke-width"].flatMap(Double.init) { strokeWidth = w }
            return
        }
        guard let group = currentGroup else { return }
        let path = CGMutablePath()
        func n(_ key: String) -> CGFloat { CGFloat(Double(a[key] ?? "0") ?? 0) }
        switch name {
        case "rect":
            let r = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height"))
            let rx = min(a["rx"] != nil ? n("rx") : n("ry"), r.width / 2)
            let ry = min(a["ry"] != nil ? n("ry") : rx, r.height / 2)
            if rx > 0 { path.addRoundedRect(in: r, cornerWidth: rx, cornerHeight: ry, transform: local) }
            else { path.addRect(r, transform: local) }
        case "circle":
            let r = n("r")
            path.addEllipse(in: CGRect(x: n("cx") - r, y: n("cy") - r, width: 2 * r, height: 2 * r), transform: local)
        case "ellipse":
            path.addEllipse(in: CGRect(x: n("cx") - n("rx"), y: n("cy") - n("ry"),
                                       width: 2 * n("rx"), height: 2 * n("ry")), transform: local)
        case "path":
            path.addPath(parsePathData(a["d"] ?? ""), transform: local)
        default:
            return
        }
        shapes.append(Shape(path: path, group: group))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        transforms.removeLast()
        if name == "g" { groups.removeLast() }
    }
}

/// Supports `translate`, `rotate(a [cx cy])`, `scale` and `matrix`, applied left to right as in SVG.
func parseTransform(_ s: String) -> CGAffineTransform {
    var result = CGAffineTransform.identity
    let scanner = Scanner(string: s)
    while let fn = scanner.scanUpToString("(") {
        _ = scanner.scanString("(")
        let args = (scanner.scanUpToString(")") ?? "")
            .split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }.map { CGFloat($0) }
        _ = scanner.scanString(")")
        var t = CGAffineTransform.identity
        switch fn.trimmingCharacters(in: .whitespaces) {
        case "translate": t = CGAffineTransform(translationX: args[0], y: args.count > 1 ? args[1] : 0)
        case "scale": t = CGAffineTransform(scaleX: args[0], y: args.count > 1 ? args[1] : args[0])
        case "rotate":
            let angle = args[0] * .pi / 180
            if args.count == 3 {
                t = CGAffineTransform(translationX: -args[1], y: -args[2])
                    .concatenating(CGAffineTransform(rotationAngle: angle))
                    .concatenating(CGAffineTransform(translationX: args[1], y: args[2]))
            } else { t = CGAffineTransform(rotationAngle: angle) }
        case "matrix": t = CGAffineTransform(a: args[0], b: args[1], c: args[2], d: args[3], tx: args[4], ty: args[5])
        default: break
        }
        // SVG: the rightmost transform applies first.
        result = t.concatenating(result)
    }
    return result
}

func parsePathData(_ d: String) -> CGPath {
    // Tokenise into commands and numbers.
    var tokens: [Any] = []
    var i = d.startIndex
    while i < d.endIndex {
        let c = d[i]
        if c.isLetter && c != "e" && c != "E" { tokens.append(c); i = d.index(after: i); continue }
        if c == "," || c.isWhitespace { i = d.index(after: i); continue }
        var j = i
        var seenDot = false, seenExp = false
        if d[j] == "-" || d[j] == "+" { j = d.index(after: j) }
        while j < d.endIndex {
            let ch = d[j]
            if ch.isNumber { j = d.index(after: j) }
            else if ch == "." && !seenDot && !seenExp { seenDot = true; j = d.index(after: j) }
            else if (ch == "e" || ch == "E") && !seenExp {
                seenExp = true; j = d.index(after: j)
                if j < d.endIndex, d[j] == "-" || d[j] == "+" { j = d.index(after: j) }
            } else { break }
        }
        tokens.append(CGFloat(Double(d[i..<j])!))
        i = j
    }

    let path = CGMutablePath()
    var cur = CGPoint.zero, start = CGPoint.zero
    var lastCtrl: CGPoint? = nil, lastQuad: CGPoint? = nil
    var cmd: Character = "M"
    var k = 0
    func num() -> CGFloat { defer { k += 1 }; return tokens[k] as! CGFloat }
    func pt(_ rel: Bool) -> CGPoint { let x = num(), y = num(); return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y) }

    while k < tokens.count {
        if let c = tokens[k] as? Character { cmd = c; k += 1; if c == "z" || c == "Z" {
            path.closeSubpath(); cur = start; lastCtrl = nil; lastQuad = nil; continue } }
        let rel = cmd.isLowercase
        switch cmd.uppercased() {
        case "M":
            cur = pt(rel); start = cur; path.move(to: cur)
            cmd = rel ? "l" : "L"; lastCtrl = nil; lastQuad = nil
        case "L": cur = pt(rel); path.addLine(to: cur); lastCtrl = nil; lastQuad = nil
        case "H": let x = num(); cur = CGPoint(x: rel ? cur.x + x : x, y: cur.y); path.addLine(to: cur); lastCtrl = nil; lastQuad = nil
        case "V": let y = num(); cur = CGPoint(x: cur.x, y: rel ? cur.y + y : y); path.addLine(to: cur); lastCtrl = nil; lastQuad = nil
        case "C":
            let c1 = pt(rel), c2 = pt(rel), p = pt(rel)
            path.addCurve(to: p, control1: c1, control2: c2); cur = p; lastCtrl = c2; lastQuad = nil
        case "S":
            let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
            let c2 = pt(rel), p = pt(rel)
            path.addCurve(to: p, control1: c1, control2: c2); cur = p; lastCtrl = c2; lastQuad = nil
        case "Q":
            let c = pt(rel), p = pt(rel)
            path.addQuadCurve(to: p, control: c); cur = p; lastQuad = c; lastCtrl = nil
        case "T":
            let c = lastQuad.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
            let p = pt(rel)
            path.addQuadCurve(to: p, control: c); cur = p; lastQuad = c; lastCtrl = nil
        case "A":
            let rx = num(), ry = num(), rot = num(), large = num() != 0, sweep = num() != 0
            let p = pt(rel)
            addArc(path, from: cur, to: p, rx: rx, ry: ry, rotation: rot, large: large, sweep: sweep)
            cur = p; lastCtrl = nil; lastQuad = nil
        default:
            fatalError("Unsupported path command \(cmd)")
        }
    }
    return path
}

/// SVG endpoint arc to cubic Béziers (SVG 1.1 implementation notes, F.6.5).
func addArc(_ path: CGMutablePath, from p1: CGPoint, to p2: CGPoint, rx rxIn: CGFloat, ry ryIn: CGFloat,
            rotation: CGFloat, large: Bool, sweep: Bool) {
    if p1 == p2 { return }
    var rx = abs(rxIn), ry = abs(ryIn)
    if rx == 0 || ry == 0 { path.addLine(to: p2); return }
    let phi = rotation * .pi / 180, cosP = cos(phi), sinP = sin(phi)
    let dx = (p1.x - p2.x) / 2, dy = (p1.y - p2.y) / 2
    let x1p = cosP * dx + sinP * dy, y1p = -sinP * dx + cosP * dy
    let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
    if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
    let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    var coef = sqrt(max(0, num / den))
    if large == sweep { coef = -coef }
    let cxp = coef * rx * y1p / ry, cyp = -coef * ry * x1p / rx
    let cx = cosP * cxp - sinP * cyp + (p1.x + p2.x) / 2
    let cy = sinP * cxp + cosP * cyp + (p1.y + p2.y) / 2
    func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
        let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy); return a
    }
    let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    var dTheta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if !sweep && dTheta > 0 { dTheta -= 2 * .pi }
    if sweep && dTheta < 0 { dTheta += 2 * .pi }
    let segments = Int(ceil(abs(dTheta) / (.pi / 2)))
    let delta = dTheta / CGFloat(segments)
    let t = 4.0 / 3.0 * tan(delta / 4)
    func point(_ a: CGFloat) -> CGPoint {
        let x = rx * cos(a), y = ry * sin(a)
        return CGPoint(x: cosP * x - sinP * y + cx, y: sinP * x + cosP * y + cy)
    }
    func deriv(_ a: CGFloat) -> CGPoint {
        let x = -rx * sin(a), y = ry * cos(a)
        return CGPoint(x: cosP * x - sinP * y, y: sinP * x + cosP * y)
    }
    var a = theta1
    for s in 0..<segments {
        let b = a + delta
        let pA = point(a), pB = s == segments - 1 ? p2 : point(b)
        let dA = deriv(a), dB = deriv(b)
        path.addCurve(to: pB,
                      control1: CGPoint(x: pA.x + t * dA.x, y: pA.y + t * dA.y),
                      control2: CGPoint(x: pB.x - t * dB.x, y: pB.y - t * dB.y))
        a = b
    }
}

// MARK: - Outlining

func outline(_ shapes: [Shape], group: String, strokeWidth: CGFloat) -> CGPath? {
    let parts = shapes.filter { $0.group == group }
    guard !parts.isEmpty else { return nil }
    let merged = CGMutablePath()
    for part in parts {
        if group == "line" {
            merged.addPath(part.path.copy(strokingWithWidth: strokeWidth, lineCap: .round,
                                          lineJoin: .round, miterLimit: 4))
        } else {
            merged.addPath(part.path)
        }
    }
    return merged.normalized(using: .winding)
}

// MARK: - Template writing

/// Symbol units per 24-pt grid unit. A glyph drawn with `.font(.system(size: 24))`
/// fills a 24 pt box at the default (medium) image scale.
let unitsPerGrid: CGFloat = 3.2
let capHeight: CGFloat = 70.459 // small scale, at 100 pt

func svgData(_ path: CGPath, originX: CGFloat) -> String {
    func f(_ v: CGFloat) -> String {
        var s = String(format: "%.3f", Double(v))
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }
    func p(_ q: CGPoint) -> String {
        // grid → symbol space: x from the left margin, y centred on the cap height.
        let x = q.x * unitsPerGrid + originX
        let y = (q.y - 12) * unitsPerGrid - capHeight / 2
        return "\(f(x)) \(f(y))"
    }
    var out = ""
    path.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: out += "M\(p(e.points[0]))"
        case .addLineToPoint: out += "L\(p(e.points[0]))"
        case .addQuadCurveToPoint: out += "Q\(p(e.points[0])) \(p(e.points[1]))"
        case .addCurveToPoint: out += "C\(p(e.points[0])) \(p(e.points[1])) \(p(e.points[2]))"
        case .closeSubpath: out += "Z"
        @unknown default: break
        }
    }
    return out
}

func template(name: String, line: CGPath, accent: CGPath?) -> String {
    let width = 24 * unitsPerGrid
    let variants: [(id: String, left: CGFloat)] = [("Ultralight-S", 508), ("Regular-S", 1396), ("Black-S", 2877)]
    var guides = ""
    var symbols = ""
    for v in variants {
        guides += """
          <line id="left-margin-\(v.id)" style="fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;" x1="\(v.left)" x2="\(v.left)" y1="600.785" y2="720.121"/>
          <line id="right-margin-\(v.id)" style="fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;" x1="\(v.left + width)" x2="\(v.left + width)" y1="600.785" y2="720.121"/>

        """
        symbols += "  <g id=\"\(v.id)\" transform=\"matrix(1 0 0 1 \(v.left) 696)\">\n"
        symbols += "   <path class=\"monochrome-0 multicolor-0:tintColor hierarchical-0:primary SFSymbolsPreviewWireframe\" d=\"\(svgData(line, originX: 0))\"/>\n"
        if let accent {
            symbols += "   <path class=\"monochrome-1 multicolor-1:tintColor hierarchical-1:secondary SFSymbolsPreviewWireframe\" d=\"\(svgData(accent, originX: 0))\"/>\n"
        }
        symbols += "  </g>\n"
    }
    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
    <!-- Generated by app/tools/make_glyph_symbols.swift from docs/design/saudade/assets/Icons/\(name).svg. Do not edit. -->
    <svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
     <style>
    .monochrome-0 {fill:#000000}
    .monochrome-1 {fill:#000000}
    .multicolor-0:tintColor {fill:#007AFF}
    .multicolor-1:tintColor {fill:#007AFF}
    .hierarchical-0:primary {fill:#212121}
    .hierarchical-1:secondary {fill:#8C8C8C}
    .SFSymbolsPreviewWireframe {fill:none;opacity:1.0;stroke:black;stroke-width:0.5}
     </style>
     <g id="Notes">
      <rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/>
      <text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;text-anchor:end;" transform="matrix(1 0 0 1 3036 1933)">Template v.4.0</text>
      <text id="descriptive-name" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;text-anchor:end;" transform="matrix(1 0 0 1 3036 1969)">\(name)</text>
     </g>
     <g id="Guides">
      <line id="Baseline-S" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="696" y2="696"/>
      <line id="Capline-S" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="625.541" y2="625.541"/>
      <line id="Baseline-M" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1126" y2="1126"/>
      <line id="Capline-M" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1055.54" y2="1055.54"/>
      <line id="Baseline-L" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1556" y2="1556"/>
      <line id="Capline-L" style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;" x1="263" x2="3036" y1="1485.54" y2="1485.54"/>
    \(guides) </g>
     <g id="Symbols">
    \(symbols) </g>
    </svg>

    """
}

// MARK: - Main

let args = CommandLine.arguments
guard args.count == 3 else {
    print("usage: make_glyph_symbols.swift <icons dir> <output dir>")
    exit(1)
}
let inDir = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])
let fm = FileManager.default
try? fm.removeItem(at: outDir)
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
try #"{ "info" : { "author" : "xcode", "version" : 1 } }"#.write(
    to: outDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

let files = try fm.contentsOfDirectory(atPath: inDir.path).filter { $0.hasPrefix("icon-") && $0.hasSuffix(".svg") }.sorted()
for file in files {
    let base = String(file.dropFirst("icon-".count).dropLast(".svg".count)) // mood-rainy-study
    let symbolName = "saudade." + base.replacingOccurrences(of: "-", with: ".")
    let parser = XMLParser(contentsOf: inDir.appendingPathComponent(file))!
    let glyph = GlyphParser()
    parser.delegate = glyph
    guard parser.parse() else { fatalError("Could not parse \(file)") }
    guard let line = outline(glyph.shapes, group: "line", strokeWidth: glyph.strokeWidth) else {
        fatalError("\(file) has no line group")
    }
    let accent = outline(glyph.shapes, group: "accent", strokeWidth: glyph.strokeWidth)
    let set = outDir.appendingPathComponent("\(symbolName).symbolset")
    try fm.createDirectory(at: set, withIntermediateDirectories: true)
    try template(name: symbolName, line: line, accent: accent)
        .write(to: set.appendingPathComponent("\(symbolName).svg"), atomically: true, encoding: .utf8)
    try """
    {
      "info" : { "author" : "xcode", "version" : 1 },
      "properties" : { "symbol-rendering-intent" : "template" },
      "symbols" : [ { "filename" : "\(symbolName).svg", "idiom" : "universal" } ]
    }

    """.write(to: set.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    print("\(symbolName)\(accent == nil ? " (no accent)" : "")")
}
