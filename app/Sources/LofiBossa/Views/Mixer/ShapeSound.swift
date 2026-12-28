import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The five parts of an instrument's sound in "Shape It Yourself".
enum SoundSection: String, CaseIterable, Identifiable {
    case wave, tone, shape, movement, space
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .wave: "Wave"
        case .tone: "Tone"
        case .shape: "Shape"
        case .movement: "Movement"
        case .space: "Space (sound)"   // "Space" is the key on the keyboard
        }
    }
    /// The controls it holds; Space has the instrument's effects too.
    var controls: [SoundControl] {
        switch self {
        case .wave: [.blend, .shape, .octave, .thickness]
        case .tone: [.low, .lowPlace, .middle, .middlePlace, .high, .highPlace]
        case .shape: [.start, .fade, .punch]
        case .movement: [.shimmer, .tremble, .speed, .onBeat]
        case .space: [.width]
        }
    }
}

/// Every control of an instrument's sound: a picture to drag and sliders that do the same.
struct ShapeItYourself: View {
    @Bindable var model: ProjectViewModel
    let id: TrackID
    let levels: MixerLevels
    let pictureHeight: CGFloat
    /// The sliders beside the picture instead of under it, in this many columns.
    var isWide = false
    var columns = 1
    /// Save Sound beside Reset, where no heading above has it.
    var showsSave = false
    @State private var section = SoundSection.wave

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: SaudadeSpace.s16)) : AnyLayout(VStackLayout(spacing: SaudadeSpace.s12))
        VStack(spacing: SaudadeSpace.s12) {
            sections
            layout {
                ShapePicture(model: model, id: id, section: section, levels: levels).frame(height: pictureHeight)
                VStack(alignment: .leading, spacing: SaudadeSpace.s8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SaudadeSpace.s16, alignment: .top), count: columns),
                              alignment: .leading, spacing: 0) { rows }
                    HStack(spacing: SaudadeSpace.s8) {
                        Button { model.resetSection(section, of: id) } label: { Text("Reset") }
                            .buttonStyle(MixerButtonStyle(height: SaudadePlatform.current.isTouch ? 44 : 32))
                            .frame(maxWidth: 140)
                            .disabled(!model.canResetSection(section, of: id))
                            .help("Gives these controls back to the Character pad")
                            .accessibilityHint("Gives these controls back to the Character pad")
                        if showsSave {
                            Spacer(minLength: 0)
                            SaveSoundButton(model: model, id: id, height: 44)
                        }
                    }
                }
            }
        }
        .disabled(model.mixBlocker != nil)
    }

    @ViewBuilder private var sections: some View {
        #if os(macOS)
        SaudadePicker("Shape It Yourself", selection: $section, options: SoundSection.allCases) { Text($0.title) }
            .accessibilityIdentifier("shape-sections")
        #else
        // Each as wide as its word, which equal widths have no room for on an iPhone.
        ViewThatFits(in: .horizontal) {
            sectionButtons
            ScrollView(.horizontal) { sectionButtons }.scrollIndicators(.hidden)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shape-sections")
        #endif
    }

    #if os(iOS)
    private var sectionButtons: some View {
        HStack(spacing: SaudadeSpace.s4) {
            ForEach(SoundSection.allCases) { part in
                Button { section = part } label: {
                    Text(part.title).saudadeFont(.label).lineLimit(1).fixedSize()
                        .padding(.horizontal, SaudadeSpace.s8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(InstrumentTabStyle(isOn: part == section))
                .accessibilityAddTraits(part == section ? .isSelected : [])
            }
        }
    }
    #endif

    @ViewBuilder private var rows: some View {
        switch section {
        case .wave:
            row(.blend, "Blend", help: "From the recorded instrument to the synth wave", ends: .init(low: "Recorded", high: "Synth"))
            row(.shape, "Wave Shape", help: "From a round wave to a sharp one", ends: .init(low: "Round", high: "Sharp")) { Self.shape($0) }
            if id == .drums {
                row(.octave, "Pitch") { Self.signed($0 * 100) }
            } else {
                row(.octave, "Octave", step: 1) { Self.signed($0) }
            }
            row(.thickness, "Thickness")
        case .tone:
            row(.low, "Low") { Self.decibels($0) }
            row(.middle, "Middle") { Self.decibels($0) }
            row(.high, "High") { Self.decibels($0) }
        case .shape:
            row(.start, "Start (note)", help: "How gently each note begins", ends: .init(low: "Snap (sound)", high: "Swell (sound)"))
            row(.fade, "Fade", help: "How long each note rings on", ends: .init(low: "Short", high: "Long")) { Self.signed($0 * 100) }
            row(.punch, "Punch", help: "How much the first instant of each note stands out")
        case .movement:
            row(.shimmer, "Shimmer")
            row(.tremble, "Tremble")
            let onBeat = model.value(of: .onBeat, for: id) >= 0.5
            row(.speed, "Speed") { Self.speed($0, onBeat: onBeat) }
            Toggle("Follow the Beat", isOn: Binding(get: { onBeat }, set: { model.setControls([.onBeat: $0 ? 1 : 0], for: id) }))
                .checkboxToggleStyle()
                .saudadeFont(.body)
                .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 32)
        case .space:
            effect("Pan", \.pan, range: -1...1) { PanTrack.words($0) }
            row(.width, "Width") { Self.signed($0 * 100) }
            effect("Reverb", \.reverb)
            effect("Echo", \.echo)
            echoTime
            effect("Warmth", \.warmth)
            effect("Grit", \.grit)
        }
    }

    private func row(_ control: SoundControl, _ title: LocalizedStringKey, step: Double? = nil, help: LocalizedStringKey? = nil,
                     ends: SoundSlider.Ends? = nil, format: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))" }) -> some View {
        SoundSlider(title: title, value: Binding(get: { model.value(of: control, for: id) }, set: { model.setControls([control: $0], for: id) }),
                    range: control.range, step: step, resting: model.padValue(of: control, for: id), help: help, track: id, format: format,
                    onEditingChanged: model.mixGesture,
                    giveBack: model.isSetByHand(control, for: id) ? { model.setControls([control: nil], for: id) } : nil, ends: ends)
            .accessibilityIdentifier("control-\(control.rawValue)")
    }

    private func effect(_ title: LocalizedStringKey, _ key: WritableKeyPath<TrackEffects, Double>, range: ClosedRange<Double> = 0...1,
                        format: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))" }) -> some View {
        SoundSlider(title: title, value: Binding(get: { model.shownEffects(id)[keyPath: key] },
                                                 set: { new in model.changeEffects(of: id) { $0[keyPath: key] = new } }),
                    range: range, resting: model.defaultEffects(of: id)[keyPath: key], track: id, format: format,
                    onEditingChanged: model.mixGesture)
    }

    private var echoTime: some View {
        HStack {
            Text("Echo Time").saudadeFont(.body).foregroundStyle(Color.ink)
            Spacer(minLength: SaudadeSpace.s8)
            Picker("Echo Time", selection: Binding(get: { model.shownEffects(id).echoBeats }, set: { new in model.changeEffects(of: id) { $0.echoBeats = new } })) {
                Text("Standard").tag(Double?.none)
                Text(verbatim: "1/16").tag(Double?.some(0.25))
                Text(verbatim: "1/8").tag(Double?.some(0.5))
                Text(verbatim: "1/8 .").tag(Double?.some(0.75))
                Text(verbatim: "1/4").tag(Double?.some(1))
            }
            .labelsHidden()
            .fixedSize()
        }
        .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 40)
        .help("The time between echoes, as a note length in the song's tempo")
    }

    // MARK: Values in words

    static func signed(_ v: Double) -> String { let n = Int(v.rounded()); return n > 0 ? "+\(n)" : n < 0 ? "−\(-n)" : "0" }
    static func decibels(_ v: Double) -> String { signed(v) + " dB" }
    static func shape(_ v: Double) -> String { v < 0.2 ? L("Round") : v < 0.5 ? L("Soft") : v < 0.8 ? L("Bright") : L("Sharp") }
    static func speed(_ v: Double, onBeat: Bool) -> String {
        guard onBeat else { return SoundValues([.speed: v, .onBeat: 0]).movementRate(beat: 1).formatted(.number.precision(.significantDigits(2))) + " Hz" }
        return [L("1 bar"), "1/2", "1/4", "1/8"][min(Int(v * 4), 3)]
    }
}

/// One control. A dot after its name says it was set by hand; pressing the dot, or a double-click
/// on the slider, gives it back.
struct SoundSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    /// Where a double-click returns.
    var resting: Double? = nil
    var help: LocalizedStringKey? = nil
    let track: TrackID
    var format: (Double) -> String
    var onEditingChanged: (Bool) -> Void = { _ in }
    var giveBack: (() -> Void)? = nil
    /// What lies at either end, where a number alone says little.
    var ends: Ends? = nil
    struct Ends { let low, high: LocalizedStringKey }

    var body: some View {
        VStack(spacing: 0) {
            control
            if let ends {
                HStack {
                    Text(ends.low)
                    Spacer(minLength: SaudadeSpace.s8)
                    Text(ends.high)
                }
                .saudadeFont(.caption).foregroundStyle(Color.ink2).lineLimit(1)
                .padding(.top, SaudadePlatform.current.isTouch ? -8 : 0)
                .padding(.bottom, SaudadePlatform.current.isTouch ? SaudadeSpace.s12 : SaudadeSpace.s4)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var control: some View {
        #if os(macOS)
        ValueSlider(title: title, value: $value, range: range, step: step, defaultValue: resting, format: format, help: help,
                    showsRule: false, onEditingChanged: onEditingChanged, giveBack: giveBack)
        #else
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: SaudadeSpace.s4) {
                Text(title).saudadeFont(.body).foregroundStyle(Color.ink)
                if let giveBack { HandSetDot(giveBack: giveBack) }
                Spacer(minLength: SaudadeSpace.s8)
                Text(verbatim: format(value)).saudadeFont(.readout).monospacedDigit().foregroundStyle(Color.ink2)
            }
            .accessibilityElement(children: .contain)
            slider
                .tint(track.sgNoteColor)
                .accessibilityValue(format(value))
                .frame(minHeight: SaudadeSize.Phone.hit)
        }
        .padding(.top, SaudadeSpace.s4)
        #endif
    }

    #if os(iOS)
    @ViewBuilder private var slider: some View {
        if let step {
            Slider(value: $value, in: range, step: step) { Text(title) } onEditingChanged: { onEditingChanged($0) }
        } else {
            Slider(value: $value, in: range) { Text(title) } onEditingChanged: { onEditingChanged($0) }
        }
    }
    #endif
}

/// Beside a control that was set by hand.
struct HandSetDot: View {
    let giveBack: () -> Void
    @Environment(\.saudadeStyle) private var style
    var body: some View {
        Button(action: giveBack) {
            Circle().fill(style.accent).frame(width: 8, height: 8)
                .padding(SaudadePlatform.current.isTouch ? 18 : 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(SaudadePlatform.current.isTouch ? -14 : -4)
        .help("Set by hand. Click to give it back to the Character pad")
        .accessibilityLabel("Set by hand")
        .accessibilityHint("Gives it back to the Character pad")
    }
}

// MARK: - The picture

/// What a section does to the sound, with one or more knobs to drag. The sliders beside it do the
/// same for keyboards and VoiceOver.
struct ShapePicture: View {
    let model: ProjectViewModel
    let id: TrackID
    let section: SoundSection
    let levels: MixerLevels
    @State private var held: Int?
    @State private var grip = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Knob {
        let at: CGPoint
        let move: (CGPoint) -> Void
    }

    var body: some View {
        GeometryReader { geo in
            let knobs = knobs(in: geo.size), values = values
            let effects = model.shownEffects(id)
            MixerPaletteReader { palette, style in
                MixerFrames(isPlaying: model.isSounding && !reduceMotion) { now in
                    let live = Live(level: reduceMotion ? 0 : levels.level(id, at: now),
                                    spectrum: section == .tone && !reduceMotion ? levels.spectrum(id) : nil,
                                    t: reduceMotion ? 0 : now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                    Canvas { ctx, size in
                        let wax = palette.wax(id, style: style)
                        draw(&ctx, size, values: values, effects: effects, wax: wax, live: live)
                        for (i, knob) in knobs.enumerated() {
                            func dot(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: knob.at.x - r, y: knob.at.y - r, width: 2 * r, height: 2 * r)) }
                            let r: CGFloat = held == i ? 14 : 12
                            ctx.fill(dot(r), with: .color(.white))
                            ctx.fill(dot(r * 0.55), with: .color(wax.color))
                        }
                    }
                }
                .background(palette.picture.color)
            }
            .contentShape(Rectangle())
            .modifier(PadPress { press, at in
                switch press {
                case .began:
                    guard let i = knobs.indices.min(by: { distance(knobs[$0].at, at) < distance(knobs[$1].at, at) }) else { return }
                    let near = distance(knobs[i].at, at) < 30
                    grip = near ? CGSize(width: knobs[i].at.x - at.x, height: knobs[i].at.y - at.y) : .zero
                    held = i
                    model.beginMixGesture()
                    if !near { knobs[i].move(at) }
                case .moved:
                    if let held, knobs.indices.contains(held) { knobs[held].move(CGPoint(x: at.x + grip.width, y: at.y + grip.height)) }
                case .ended:
                    held = nil
                    model.endMixGesture()
                }
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)   // like the Character pad
        .help("Drag the picture to shape the sound")
        .accessibilityRepresentation { places }
        .accessibilityIdentifier("shape-picture")
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private var values: SoundValues { (model.shownSound(id) ?? TrackSound()).values(for: id) }

    /// Where the tone bands sit has no slider of its own: VoiceOver gets one here.
    @ViewBuilder private var places: some View {
        if section == .tone {
            VStack {
                place(L("Low, where"), .lowPlace)
                place(L("Middle, where"), .middlePlace)
                place(L("High, where"), .highPlace)
            }
        }
    }
    private func place(_ title: String, _ control: SoundControl) -> some View {
        Slider(value: Binding(get: { model.value(of: control, for: id) }, set: { model.setControls([control: $0], for: id) }), in: 0...1) { Text(verbatim: title) }
            .accessibilityValue("\(Int(control.hertz(at: model.value(of: control, for: id)))) Hz")
    }

    // MARK: Knobs

    /// The picture's inner edges: a knob is never cut off.
    private static let edge: CGFloat = 20
    private static func along(_ v: Double, _ length: CGFloat) -> CGFloat { edge + v * (length - 2 * edge) }
    private static func value(_ at: CGFloat, _ length: CGFloat) -> Double { min(max(Double((at - edge) / max(length - 2 * edge, 1)), 0), 1) }

    /// Frequencies from left to right, in even steps of pitch.
    private static let lowest = 40.0, highest = 16000.0
    static func x(hertz: Double, width: CGFloat) -> CGFloat { width * log(hertz / lowest) / log(highest / lowest) }
    static func hertz(x: CGFloat, width: CGFloat) -> Double { lowest * pow(highest / lowest, Double(x / max(width, 1))) }

    private func knobs(in size: CGSize) -> [Knob] {
        let w = size.width, h = size.height, v = values
        func set(_ new: [SoundControl: Double?]) { model.setControls(new, for: id) }
        switch section {
        case .wave:
            return [Knob(at: CGPoint(x: Self.along(v[.shape], w), y: Self.along(1 - v[.blend], h))) {
                set([.shape: Self.value($0.x, w), .blend: 1 - Self.value($0.y, h)])
            }]
        case .tone:
            return [(SoundControl.low, SoundControl.lowPlace), (.middle, .middlePlace), (.high, .highPlace)].map { gain, place in
                Knob(at: CGPoint(x: Self.x(hertz: place.hertz(at: v[place]), width: w), y: Self.along(0.5 - v[gain] / 24, h))) {
                    // Level again near the middle line.
                    let decibels = (0.5 - Self.value($0.y, h)) * 24
                    set([gain: abs(decibels) < 0.5 ? 0 : decibels, place: place.value(atHertz: Self.hertz(x: $0.x, width: w))])
                }
            }
        case .shape:
            let note = NoteShape(v, size)
            return [Knob(at: note.top) { set([.start: min(max(Double(($0.x / w - 0.06) / 0.34), 0), 1)]) },
                    Knob(at: note.end) {
                        let fade = min(max(Double(($0.x / w - 0.56) / 0.38) * 2 - 1, -1), 1)
                        set([.fade: abs(fade) < 0.04 ? 0 : fade])
                    }]
        case .movement:
            return [Knob(at: CGPoint(x: Self.along(v[.shimmer], w), y: Self.along(1 - v[.tremble], h))) {
                set([.shimmer: Self.value($0.x, w), .tremble: 1 - Self.value($0.y, h)])
            }]
        case .space:
            let e = model.shownEffects(id)
            return [Knob(at: CGPoint(x: Self.along((e.pan + 1) / 2, w), y: Self.along(1 - e.reverb, h))) { at in
                let pan = Self.value(at.x, w) * 2 - 1
                model.changeEffects(of: id) { $0.pan = abs(pan) < 0.04 ? 0 : pan; $0.reverb = 1 - Self.value(at.y, h) }
            }]
        }
    }

    /// A note from its first instant to its last.
    private struct NoteShape {
        let first, top, held, end: CGPoint
        init(_ v: SoundValues, _ size: CGSize) {
            let w = size.width, h = size.height, hold = h * (0.36 + 0.2 * v[.punch])
            first = CGPoint(x: w * 0.06, y: h * 0.86)
            top = CGPoint(x: w * (0.06 + 0.34 * v[.start]), y: h * 0.2)
            held = CGPoint(x: w * 0.52, y: hold)
            end = CGPoint(x: w * (0.56 + 0.38 * (v[.fade] + 1) / 2), y: h * 0.86)
        }
        var path: Path {
            var p = Path()
            p.move(to: first)
            p.addLine(to: top)
            p.addQuadCurve(to: held, control: CGPoint(x: top.x + (held.x - top.x) * 0.35, y: held.y))
            p.addQuadCurve(to: end, control: CGPoint(x: held.x + (end.x - held.x) * 0.3, y: end.y))
            return p
        }
    }

    // MARK: Drawing

    private struct Live {
        let level: Double
        let spectrum: [Double]?
        let t: Double
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, values v: SoundValues, effects e: TrackEffects, wax: SaudadeRGBA, live: Live) {
        let w = size.width, h = size.height
        let thick = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round), thin = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
        func curve(_ y: (Double) -> CGFloat) -> Path {
            var p = Path()
            for i in 0...160 {
                let k = Double(i) / 160, at = CGPoint(x: w * k, y: y(k))
                if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
            return p
        }
        switch section {
        case .wave:
            // One turn after another of the recorded instrument's wave, more and more the synth's.
            let turns = 2.0 * pow(2, id == .drums ? 0 : v[.octave])
            func height(_ k: Double) -> Double {
                let a = k * turns, own = 0.55 * sin(2 * .pi * a) + 0.27 * sin(4 * .pi * a + 0.7) + 0.13 * sin(6 * .pi * a + 1.9)
                return own + (0.85 * MixerLevels.synth(v[.shape], at: a) - own) * v[.blend]
            }
            if v[.thickness] > 0.02 {
                ctx.stroke(curve { h / 2 - height($0 + 0.02 + 0.05 * v[.thickness]) * h * 0.32 }, with: .color(wax.color.opacity(0.4)), style: thin)
            }
            ctx.stroke(curve { h / 2 - height($0) * h * 0.32 * (1 + 0.12 * live.level) }, with: .color(wax.color), style: thick)
        case .tone:
            if let spectrum = live.spectrum {
                let step = w / CGFloat(spectrum.count)
                for (i, s) in spectrum.enumerated() where s > 0.01 {
                    ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * step + 2, y: h - h * 0.85 * s, width: step - 4, height: h * 0.85 * s + 8), cornerRadius: 4),
                             with: .color(wax.color.opacity(0.22)))
                }
            }
            ctx.stroke(curve { _ in h / 2 }, with: .color(.white.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
            let bands = [ToneBand(0, gain: v[.low], hz: SoundControl.lowPlace.hertz(at: v[.lowPlace])),
                         ToneBand(1, gain: v[.middle], hz: SoundControl.middlePlace.hertz(at: v[.middlePlace])),
                         ToneBand(2, gain: v[.high], hz: SoundControl.highPlace.hertz(at: v[.highPlace]))]
            ctx.stroke(curve { k in
                let hz = Self.hertz(x: w * k, width: w)
                return Self.along(min(max(0.5 - bands.reduce(0) { $0 + $1.gain(at: hz) } / 24, -0.1), 1.1), h)
            }, with: .color(wax.color), style: thick)
        case .shape:
            let note = NoteShape(v, size)
            var body = note.path
            body.closeSubpath()
            ctx.fill(body, with: .color(wax.color.opacity(0.22 + 0.2 * live.level)))
            ctx.stroke(note.path, with: .color(wax.color), style: thick)
        case .movement:
            let shimmer = v[.shimmer], tremble = v[.tremble], waves = 1 + 5 * v[.speed]
            for side in [-1.0, 1, 0] where side == 0 || shimmer > 0.03 {
                ctx.stroke(curve { k in
                    let swell = 1 - tremble * 0.85 * (0.5 + 0.5 * sin(k * waves * 2 * .pi + live.t * 3))
                    return h / 2 + side * shimmer * h * 0.14 * sin(k * 5 + live.t) - sin(k * 14 * .pi) * h * 0.24 * swell
                }, with: .color(wax.color.opacity(side == 0 ? 1 : 0.4)), style: side == 0 ? thick : thin)
            }
        case .space:
            // From where you sit: left and right, near and far.
            for i in 1...4 {
                let r = CGFloat(i) * h * 0.27
                ctx.stroke(Path(ellipseIn: CGRect(x: w / 2 - r * 1.6, y: h - r, width: r * 3.2, height: 2 * r)), with: .color(.white.opacity(0.1)), lineWidth: 1.5)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: w / 2 - 8, y: h - 20, width: 16, height: 16)), with: .color(.white.opacity(0.6)))
            let at = CGPoint(x: Self.along((e.pan + 1) / 2, w), y: Self.along(1 - e.reverb, h))
            for echo in stride(from: 3, through: 1, by: -1) where e.echo > 0.02 {
                let r = 16 + CGFloat(echo) * 14
                ctx.stroke(Path(ellipseIn: CGRect(x: at.x - r * 1.4, y: at.y - r, width: r * 2.8, height: r * 2)),
                           with: .color(wax.color.opacity(e.echo * 0.7 / Double(echo))), lineWidth: 2)
            }
            let wide = 22 + (v[.width] + 1) / 2 * w * 0.16, tall = 17 + 5 * live.level
            ctx.fill(Path(ellipseIn: CGRect(x: at.x - wide, y: at.y - tall, width: wide * 2, height: tall * 2)), with: .color(wax.color.opacity(0.35)))
        }
    }
}

extension ProjectViewModel {
    /// Back to what the pad has; Space to the style's effects too. One step of undo.
    func resetSection(_ section: SoundSection, of id: TrackID) {
        beginMixGesture()
        setControls(Dictionary(uniqueKeysWithValues: section.controls.map { ($0, Double?.none) }), for: id)
        if section == .space { changeEffects(of: id) { $0 = defaultEffects(of: id) } }
        endMixGesture()
    }
    func canResetSection(_ section: SoundSection, of id: TrackID) -> Bool {
        section.controls.contains { isSetByHand($0, for: id) } || (section == .space && shownEffects(id) != defaultEffects(of: id))
    }
}

// MARK: - My Sounds

/// The sounds saved for this instrument.
struct MySounds: View {
    let model: ProjectViewModel
    let id: TrackID
    let columns: Int
    let height: CGFloat
    @State private var renamed: SavedSound?
    @State private var deleted: SavedSound?
    @State private var name = ""

    var body: some View {
        let saved = model.store.savedSounds(for: id), picked = model.savedSound(id)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SaudadeSpace.s8), count: columns), spacing: SaudadeSpace.s8) {
            ForEach(saved) { sound in
                Button { model.pick(sound) } label: {
                    Text(verbatim: sound.name).saudadeFont(.label).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                }
                .buttonStyle(MixerButtonStyle(height: height, isOn: sound.id == picked?.id))
                .disabled(model.mixBlocker != nil)
                .accessibilityAddTraits(sound.id == picked?.id ? .isSelected : [])
                .contextMenu {
                    Button("Rename…") { name = sound.name; renamed = sound }
                    Button("Delete…", role: .destructive) { deleted = sound }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("My Sounds")
        .alert("Rename Sound", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { sound in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.store.rename(sound, to: name) }
        }
        .confirmationDialog(deleted.map { L("Delete “\($0.name)”?") } ?? "", isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
                            titleVisibility: .visible, presenting: deleted) { sound in
            Button("Delete", role: .destructive) { model.store.delete(sound) }
        } message: { _ in Text("Songs that use it keep how they sound.") }
    }
}

/// Beside "Shape It Yourself": keeps the instrument's sound under a name.
struct SaveSoundButton: View {
    let model: ProjectViewModel
    let id: TrackID
    let height: CGFloat
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        Button { name = model.suggestedSoundName(id); naming = true } label: {
            Text("Save Sound…").saudadeFont(.label).lineLimit(1).minimumScaleFactor(0.7)
        }
        .buttonStyle(MixerButtonStyle(height: height))
        .frame(maxWidth: 160)
        .disabled(!model.canSaveSound(id))
        .help("Keeps this sound for this instrument in any song")
        .accessibilityHint("Keeps this sound for this instrument in any song")
        .accessibilityIdentifier("save-sound")
        .alert("Save Sound", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.saveSound(id, as: name) }
        } message: { Text("You can use it for this instrument in any song.") }
    }
}

// MARK: - Next rewrite

/// How the instrument's next notes are written, which is not heard until then.
struct NextRewrite: View {
    let model: ProjectViewModel
    let id: TrackID

    var body: some View {
        let track = trackBinding(model, id)
        VStack(alignment: .leading, spacing: SaudadeSpace.s4) {
            Text("Next Rewrite").saudadeFont(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text("Heard when this part is written again, not now.").saudadeFont(.caption).foregroundStyle(Color.ink2)
            follow("Busyness", sameTitle: "Busyness Same as Song", value: track.busyness, song: model.project.songBusyness)
            follow("Note Length", sameTitle: "Note Length Same as Song", value: track.noteLength, song: model.project.songNoteLength)
        }
        .disabled(model.mixBlocker != nil)
    }

    @ViewBuilder private func follow(_ title: LocalizedStringKey, sameTitle: LocalizedStringKey, value: Binding<Double?>, song: Double) -> some View {
        Toggle(sameTitle, isOn: Binding(get: { value.wrappedValue == nil }, set: { value.wrappedValue = $0 ? nil : song }))
            .checkboxToggleStyle()
            .saudadeFont(.body)
            .frame(minHeight: SaudadePlatform.current.isTouch ? 44 : 28)
        if value.wrappedValue != nil {
            SoundSlider(title: title, value: Binding(get: { value.wrappedValue ?? song }, set: { value.wrappedValue = $0 }),
                        track: id, format: { "\(Int(($0 * 100).rounded()))" }, onEditingChanged: model.mixGesture)
        }
    }
}
