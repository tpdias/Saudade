import Foundation

/// One change as it was really made, for the turn's card: "Drums volume  75 → 60".
struct AppliedChange: Equatable, Identifiable {
    enum Kind: Equatable {
        /// The mix: heard at once.
        case mix
        /// A song setting: saved now, heard in the next take.
        case setting
        /// New notes being written (or waiting in line).
        case writing
        /// Not made; `after` says why.
        case skipped
    }
    var id = UUID()
    var action: ChatAction
    var kind: Kind
    var track: TrackID? = nil
    var label: String
    var before: String? = nil
    var after: String? = nil
    /// Where a knob was and is, to go on from ("a bit more"); nil for any other change.
    var steps: Steps? = nil
    /// The request itself, when it was about a part of the song.
    var asked: ChatChange? = nil

    struct Steps: Equatable {
        var from: Double
        var to: Double
        /// Where it was before the first of a run of changes: "too much" goes halfway back to here.
        var origin: Double
    }
}

/// Changes that wait for a tap, because they replace the song's notes or drop a part.
struct ChatConfirmation: Equatable {
    var question: String
    var button: String
    var changes: [ChatChange]
}

struct ChatOutcome: Equatable {
    var applied: [AppliedChange] = []
    var confirmation: ChatConfirmation? = nil
    /// The message asked to take back the last turn.
    var wantsUndo = false
    /// Tracks whose rewrite this turn started or lined up.
    var rewrites: Set<TrackID> = []
    /// This turn started (or lined up) a new take or Extend.
    var startedTake = false

    /// This and what came of the rest of the same message.
    func joined(by next: ChatOutcome) -> ChatOutcome {
        ChatOutcome(applied: applied + next.applied, confirmation: next.confirmation ?? confirmation, wantsUndo: wantsUndo || next.wantsUndo,
                    rewrites: rewrites.union(next.rewrites), startedTake: startedTake || next.startedTake)
    }

    var made: [AppliedChange] { applied.filter { $0.kind != .skipped } }
    /// The changes that made a difference: a knob already at its end reads "0 → 0" and isn't one.
    var realChanges: [AppliedChange] { made.filter { $0.before == nil || $0.before != $0.after } }
    /// Some changes are heard only once a new take is written.
    var heardInNextTake: Bool { applied.contains { $0.kind == .setting } }
}

/// Turns what a message asks for into the song's own actions, and reports what really
/// happened, so the card never shows a change that wasn't made.
@MainActor
enum ChatApplier {
    static func apply(_ changes: [ChatChange], to model: ProjectViewModel, confirmed: Bool = false) -> ChatOutcome {
        var outcome = ChatOutcome()
        var waiting: [ChatChange] = []
        for change in changes {
            if change.action == .undo { outcome.wantsUndo = true; continue }
            // Without the music model nothing can be written: say so, before asking anything.
            if case .offline = model.status, let label = writingLabel(change.action) {
                outcome.applied.append(AppliedChange(action: change.action, kind: .skipped, track: change.track,
                                                     label: label, after: L("The music model isn't available")))
                continue
            }
            if let part = change.part { apply(change, in: part, to: model, into: &outcome); continue }
            if change.action.asksFirst, !confirmed { waiting.append(change); continue }
            // A track the song doesn't have: its busyness is the whole song's.
            let track = change.track.flatMap { model.project.currentSnapshot?.hasTrack($0) == true ? $0 : nil }
            let old = value(of: change.action, on: track, in: model), count = outcome.applied.count
            model.askedInTalk { apply(change, to: model, into: &outcome) }
            if outcome.applied.count > count, let i = outcome.applied.indices.last, outcome.applied[i].kind == .mix || outcome.applied[i].kind == .setting,
               let old, let new = value(of: change.action, on: track, in: model) {
                outcome.applied[i].steps = .init(from: old, to: new, origin: old)
            }
        }
        if !waiting.isEmpty { outcome.confirmation = confirmation(for: waiting, model: model) }
        return outcome
    }

    // MARK: Asking first

    private static func confirmation(for changes: [ChatChange], model: ProjectViewModel) -> ChatConfirmation {
        if let style = changes.first(where: { $0.action == .style }).flatMap({ musicStyle($0.value) }), style != model.project.style {
            return ChatConfirmation(question: L("Write a new take in \(style.title)?"), button: L("Write New Take"), changes: changes)
        }
        if let remove = changes.first(where: { $0.action == .removeTrack }), let track = remove.track {
            return ChatConfirmation(question: L("Remove the \(track.inlineTitle)?"), button: L("Remove"), changes: changes)
        }
        if let add = changes.first(where: { $0.action == .addTrack }), let track = add.track,
           !changes.contains(where: { $0.action == .newTake || $0.action == .style }) {
            return ChatConfirmation(question: L("Add the \(track.inlineTitle)?"), button: L("Add"), changes: changes)
        }
        return ChatConfirmation(question: L("Write a new take?"), button: L("Write New Take"), changes: changes)
    }

    // MARK: A part of the song

    /// Softer, louder, silent or new notes in one stretch: the notes change, and nothing outside it.
    private static func apply(_ c: ChatChange, in part: ClosedRange<Double>, to model: ProjectViewModel, into out: inout ChatOutcome) {
        let label = (c.track?.title ?? L("Whole band")) + " " + model.label(part)
        func add(_ kind: AppliedChange.Kind, _ after: String) {
            out.applied.append(AppliedChange(action: c.action, kind: kind, track: c.track, label: label, after: after, asked: kind == .skipped ? nil : c))
        }
        if let reason = model.mixBlocker { return add(.skipped, reason) }
        guard let song = model.project.currentSnapshot else { return add(.skipped, L("Write a take first")) }
        if let track = c.track, !song.hasTrack(track) { return add(.skipped, L("No \(track.inlineTitle) in this song")) }
        if c.action == .rewrite {
            guard let track = c.track else { return add(.skipped, L("Say which track")) }
            guard !song.track(track).isLocked else { return add(.skipped, L("The \(track.inlineTitle) is locked")) }
            model.rewrite(track, range: part)
            guard model.rewritingTrack == track || model.rewriteSlot(of: track) != nil else { return add(.skipped, L("Busy. Try again in a moment")) }
            out.rewrites.insert(track)
            return add(.writing, writingStatus(of: track, model))
        }
        let tracks = c.track.map { [$0] } ?? song.tracks.filter { !$0.isMuted }.map(\.id)
        guard tracks.contains(where: { !NoteEditing.notes(song.track($0).notes, in: part).isEmpty }) else { return add(.skipped, L("Nothing plays there")) }
        guard !model.isGeneratorBusy else { return add(.skipped, L("Busy. Try again in a moment")) }
        if c.action == .mute {
            let done = model.changePart(part, of: tracks, title: label) { NoteEditing.removing($0.notes, range: part) }
            return add(done ? .mix : .skipped, done ? L("Silent") : L("No change"))
        }
        let done = model.changePart(part, of: tracks, title: label) { NoteEditing.scaling($0.notes, range: part, by: factor(c)) }
        add(done ? .mix : .skipped, done ? words(forPart: c) : L("No change"))
    }

    private static func factor(_ c: ChatChange) -> Double {
        let step: Double = switch c.amount { case .little: 0.15; case .some: 0.3; case .lot: 0.5 }
        return c.direction == .more ? 1 + step : 1 - step
    }

    private static func words(forPart c: ChatChange) -> String {
        switch (c.direction == .more, c.amount) {
        case (true, .little): L("A little louder")
        case (true, .some): L("Louder")
        case (true, .lot): L("Much louder")
        case (false, .little): L("A little softer")
        case (false, .some): L("Softer")
        case (false, .lot): L("Much softer")
        }
    }

    /// A part made softer or louder again by another amount, from the notes as they were before.
    static func remake(_ change: inout AppliedChange, _ amount: ChatAmount, from old: SongSnapshot, in model: ProjectViewModel) -> Bool {
        guard var c = change.asked, let part = c.part, let song = model.project.currentSnapshot else { return false }
        c.amount = amount
        let tracks = c.track.map { [$0] } ?? song.tracks.filter { !$0.isMuted }.map(\.id)
        guard model.changePart(part, of: tracks, title: change.label, { NoteEditing.scaling(old.track($0.id).notes, range: part, by: factor(c)) }) else { return false }
        change.asked = c
        change.after = words(forPart: c)
        return true
    }

    // MARK: One change

    private static func apply(_ c: ChatChange, to model: ProjectViewModel, into out: inout ChatOutcome) {
        let p = model.project
        func skip(_ label: String, _ why: String) {
            out.applied.append(AppliedChange(action: c.action, kind: .skipped, track: c.track, label: label, after: why))
        }
        func knob(_ old: Double) -> Double { step(old, c) }
        // While an older version plays, the mix heard isn't the one a change would go into.
        if let reason = model.mixBlocker, let label = mixLabel(c, in: p) { return skip(label, reason) }

        switch c.action {
        // Song settings
        case .tempo:
            let old = model.displayedTempo ?? 90
            var new = old
            switch c.direction {
            case .more: new = old + c.amount.bpm
            case .less: new = old - c.amount.bpm
            default: new = c.value.flatMap { Double($0.filter { $0.isNumber || $0 == "." }) } ?? old
            }
            new = min(max(new.rounded(), Project.tempoRange.lowerBound), Project.tempoRange.upperBound)
            guard new != old.rounded() else { return skip(L("Tempo"), L("Already \(Int(new)) BPM")) }
            model.setTempo(new)
            out.applied.append(AppliedChange(action: .tempo, kind: .setting, label: L("Tempo"),
                                             before: L("\(Int(old.rounded())) BPM"), after: L("\(Int(new)) BPM")))
        case .busyness, .noteLength:
            let isBusy = c.action == .busyness
            if let track = c.track, p.currentSnapshot?.hasTrack(track) == true {
                let old = isBusy ? model.busyness(for: track) : model.noteLength(for: track)
                let new = knob(old)
                isBusy ? model.setTrackBusyness(new, for: track) : model.setTrackNoteLength(new, for: track)
                out.applied.append(AppliedChange(action: c.action, kind: .setting, track: track,
                                                 label: isBusy ? L("\(track.title) busyness") : L("\(track.title) note length"),
                                                 before: pct(old), after: pct(new)))
            } else {
                let old = isBusy ? p.songBusyness : p.songNoteLength
                let new = knob(old)
                isBusy ? model.setBusyness(new) : model.setNoteLength(new)
                out.applied.append(AppliedChange(action: c.action, kind: .setting,
                                                 label: isBusy ? L("Busyness") : L("Note length"), before: pct(old), after: pct(new)))
            }
        case .groove:
            let old = p.songGroove, new = knob(old)
            model.setGroove(new)
            out.applied.append(AppliedChange(action: .groove, kind: .setting, label: L("Groove"), before: pct(old), after: pct(new)))
        case .dynamics:
            let old = p.songDynamics, new = knob(old)
            model.setDynamics(new)
            out.applied.append(AppliedChange(action: .dynamics, kind: .setting, label: L("Dynamics"), before: pct(old), after: pct(new)))
        case .key, .mode:
            let old = model.displayedKey
            guard let new = key(for: c, from: old) else { return skip(L("Key"), L("Not a key")) }
            guard new != old else { return skip(L("Key"), L("Already \(MusicKey.display(new))")) }
            model.setKey(new)
            out.applied.append(AppliedChange(action: c.action, kind: .setting, label: L("Key"),
                                             before: old.map { MusicKey.display($0) } ?? L("Auto"), after: MusicKey.display(new)))

        // The mix
        case .volume, .mute, .unmute:
            guard let track = c.track, let t = p.currentSnapshot?.tracks.first(where: { $0.id == track }) else {
                return skip(L("Volume"), c.track.map { L("No \($0.inlineTitle) in this song") } ?? L("Say which track"))
            }
            switch c.action {
            case .mute:
                guard !t.isMuted else { return skip(track.title, L("Already muted")) }
                model.setMuted(true, for: track)
                out.applied.append(AppliedChange(action: .mute, kind: .mix, track: track, label: track.title, before: L("On"), after: L("Muted")))
            case .unmute:
                guard t.isMuted else { return skip(track.title, L("Not muted")) }
                model.setMuted(false, for: track)
                out.applied.append(AppliedChange(action: .unmute, kind: .mix, track: track, label: track.title, before: L("Muted"), after: L("On")))
            default:
                let new = knob(t.volume)
                guard new != t.volume || t.isMuted && c.direction == .more else { return skip(L("\(track.title) volume"), L("No change")) }
                model.setVolume(new, for: track)
                if t.isMuted, c.direction == .more { model.setMuted(false, for: track) }
                out.applied.append(AppliedChange(action: .volume, kind: .mix, track: track, label: L("\(track.title) volume"),
                                                 before: pct(t.volume), after: pct(new)))
            }
        case .warmth, .reverb, .echo, .grit:
            if let track = c.track {
                guard let t = p.currentSnapshot?.tracks.first(where: { $0.id == track }) else {
                    return skip(effectTitle(c.action), L("No \(track.inlineTitle) in this song"))
                }
                var e = t.effects
                let path: WritableKeyPath<TrackEffects, Double> = switch c.action {
                case .warmth: \.warmth
                case .reverb: \.reverb
                case .echo: \.echo
                default: \.grit
                }
                let old = e[keyPath: path]
                e[keyPath: path] = knob(old)
                model.setTrackEffects(e, for: track)
                out.applied.append(AppliedChange(action: c.action, kind: .mix, track: track,
                                                 label: trackEffectTitle(c.action, track),
                                                 before: pct(old), after: pct(e[keyPath: path])))
            } else if c.action == .warmth || c.action == .reverb {
                mixKnob(c.action == .warmth ? \.warmth : \.reverb, c, model, &out)
            } else {
                skip(effectTitle(c.action), L("Say which track"))
            }
        case .sound, .synth, .start, .fade, .punch, .shimmer, .tremble, .width, .low, .high:
            if c.action == .sound, c.track == nil, let band = BandSound.all.first(where: { $0.name == c.value }) {
                guard p.currentSnapshot != nil else { return skip(L("Band Sound"), L("Write a take first")) }
                model.endCompare()
                let old = model.bandSound
                guard band != old else { return skip(L("Band Sound"), L("Already \(band.title)")) }
                model.change(to: band)
                out.applied.append(AppliedChange(action: .sound, kind: .mix, label: L("Band Sound"),
                                                 before: old?.title, after: band.title))
                return
            }
            guard let track = c.track else { return skip(effectTitle(c.action), L("Say which track")) }
            guard p.currentSnapshot?.hasTrack(track) == true else {
                return skip(effectTitle(c.action), L("No \(track.inlineTitle) in this song"))
            }
            model.endCompare()   // what is changed is the sound as it is now
            if let control = c.action.soundControl {
                let old = model.value(of: control, for: track), new = step(old, c, control)
                guard new != old else { return skip(soundTitle(c.action, track), L("No change")) }
                model.setSound(model.sound(of: track, setting: [control: new]), for: track)
                out.applied.append(AppliedChange(action: c.action, kind: .mix, track: track, label: soundTitle(c.action, track),
                                                 before: words(old, control), after: words(new, control)))
            } else {
                guard let pick = sound(c.direction == .off ? "Natural" : c.value ?? "", for: track, saved: model.store.savedSounds(for: track)) else {
                    return skip(L("Sound"), L("Say which sound"))
                }
                let old = model.soundName(track)
                switch pick {
                case .readyMade(let sound):
                    guard model.shownSound(track) ?? TrackSound() != TrackSound(sound) else { return skip(L("Sound"), L("Already \(old)")) }
                    model.change(to: TrackSound(sound), for: track)
                case .saved(let sound):
                    guard model.savedSound(track)?.id != sound.id else { return skip(L("Sound"), L("Already \(old)")) }
                    model.change(to: sound)
                }
                out.applied.append(AppliedChange(action: .sound, kind: .mix, track: track, label: soundTitle(.sound, track),
                                                 before: old, after: model.soundName(track)))
            }
        case .vinyl: mixKnob(\.vinyl, c, model, &out)
        case .wobble: mixKnob(\.wobble, c, model, &out)
        case .pump: mixKnob(\.pump, c, model, &out)
        case .tape: mixKnob(\.tape, c, model, &out)
        case .background:
            var bg = model.currentEffects.background
            let old = bg
            if c.direction == .off || c.value.flatMap(ambience) == Ambience.none {
                bg.ambience = .none
            } else if let a = c.value.flatMap(ambience), a != .none {
                if bg.ambience != a { bg.ambience = a; if bg.level <= 0 { bg.level = 0.5 } }
                else { bg.level = step(bg.level, c.direction == .set ? ChatChange(action: .background) : c) }
            } else if bg.isOn, c.direction == .more || c.direction == .less {
                bg.level = step(bg.level, c)
            } else {
                return skip(L("Background"), L("Say which sound"))
            }
            guard bg != old else { return skip(L("Background"), L("No change")) }
            model.setBackground(bg)
            let before = old.isOn ? old.ambience.title : Ambience.none.title
            let after = bg.isOn ? bg.ambience.title : Ambience.none.title
            out.applied.append(AppliedChange(action: .background, kind: .mix, label: L("Background"),
                                             before: before == after ? pct(old.level) : before,
                                             after: before == after ? pct(bg.level) : after))

        // Writing
        case .rewrite:
            guard let track = c.track else { return skip(L("Rewrite"), L("Say which track")) }
            guard p.currentSnapshot != nil else { return skip(L("Rewrite"), L("Write a take first")) }
            guard p.currentSnapshot?.hasTrack(track) == true else { return skip(L("Rewrite"), L("No \(track.inlineTitle) in this song")) }
            guard model.project.currentSnapshot?.track(track).isLocked != true else { return skip(L("Rewrite"), L("The \(track.inlineTitle) is locked")) }
            model.rewrite(track)
            guard model.rewritingTrack == track || model.rewriteSlot(of: track) != nil else {
                return skip(L("Rewrite"), L("Busy. Try again in a moment"))
            }
            out.rewrites.insert(track)
            out.applied.append(AppliedChange(action: .rewrite, kind: .writing, track: track,
                                             label: L("Rewriting \(track.inlineTitle)"), after: writingStatus(of: track, model)))
        case .extend:
            guard let snapshot = p.currentSnapshot else { return skip(L("Extend"), L("Write a take first")) }
            guard snapshot.lengthSeconds < ProjectViewModel.maxSongLength - 1 else { return skip(L("Extend"), L("Already 3:00")) }
            guard model.canExtend else { return skip(L("Extend"), L("Busy. Try again in a moment")) }
            model.extend()
            out.startedTake = true
            out.applied.append(AppliedChange(action: .extend, kind: .writing, label: L("Extending"),
                                             before: time(snapshot.lengthSeconds),
                                             after: time(min(snapshot.lengthSeconds + ProjectViewModel.extendStep, ProjectViewModel.maxSongLength))))
        case .addTrack:
            guard let track = c.track, !track.isCore else { return skip(L("Add track"), L("Keys, lead or vibes can be added")) }
            guard p.currentSnapshot?.hasTrack(track) != true else { return skip(L("Add track"), L("Already in the song")) }
            guard model.canChangeTracks else { return skip(L("Add track"), L("Busy. Try again in a moment")) }
            model.addTrack(track)
            out.rewrites.insert(track)
            out.applied.append(AppliedChange(action: .addTrack, kind: .writing, track: track,
                                             label: L("Adding \(track.inlineTitle)"), after: writingStatus(of: track, model)))
        case .newTake, .style:
            if c.action == .style, let style = musicStyle(c.value), style != p.style { model.setStyle(style) }
            guard model.canGenerate else { return skip(L("New take"), L("Busy. Try again in a moment")) }
            let before = model.isGeneratorBusy
            model.generate()
            out.startedTake = true
            out.applied.append(AppliedChange(action: c.action, kind: .writing, label: L("New take in \(model.project.style.title)"),
                                             after: before ? L("In line") : L("Writing")))
        case .removeTrack:
            guard let track = c.track, !track.isCore else { return skip(L("Remove track"), L("Only keys, lead or vibes can be removed")) }
            guard p.currentSnapshot?.hasTrack(track) == true else { return skip(L("Remove track"), L("No \(track.inlineTitle) in this song")) }
            guard model.canChangeTracks else { return skip(L("Remove track"), L("Busy. Try again in a moment")) }
            model.removeTrack(track)
            out.applied.append(AppliedChange(action: .removeTrack, kind: .mix, track: track, label: track.title,
                                             before: L("On"), after: L("Removed")))
        case .rename:
            let name = (c.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"“”")))
            guard !name.isEmpty, name != p.name else { return skip(L("Name"), L("Say the new name")) }
            let old = p.name
            model.rename(to: String(name.prefix(60)))
            out.applied.append(AppliedChange(action: .rename, kind: .mix, label: L("Name"), before: old, after: model.project.name))
        case .undo:
            out.wantsUndo = true
        }
    }

    // MARK: Helpers

    /// Where a knob stands now, in its own unit (0...1, BPM, decibels); nil when the action isn't one.
    static func value(of action: ChatAction, on track: TrackID?, in model: ProjectViewModel) -> Double? {
        let p = model.project
        let part = track.flatMap { id in p.currentSnapshot?.tracks.first { $0.id == id } }
        if let control = action.soundControl { return part.map { model.value(of: control, for: $0.id) } }
        let mix = model.currentEffects
        switch action {
        case .tempo: return model.displayedTempo?.rounded()
        case .busyness: return part.map { model.busyness(for: $0.id) } ?? p.songBusyness
        case .noteLength: return part.map { model.noteLength(for: $0.id) } ?? p.songNoteLength
        case .groove: return p.songGroove
        case .dynamics: return p.songDynamics
        case .volume: return part?.volume
        case .warmth: return part?.effects.warmth ?? mix.warmth
        case .reverb: return part?.effects.reverb ?? mix.reverb
        case .echo: return part?.effects.echo
        case .grit: return part?.effects.grit
        case .vinyl: return mix.vinyl
        case .wobble: return mix.wobble
        case .pump: return mix.pump
        case .tape: return mix.tape
        case .background: return mix.background.isOn ? mix.background.level : nil
        default: return nil
        }
    }

    /// What a change that has the model write new notes is called on the card; nil for any other.
    private static func writingLabel(_ action: ChatAction) -> String? {
        switch action {
        case .rewrite: L("Rewrite")
        case .extend: L("Extend")
        case .addTrack: L("Add track")
        case .newTake, .style: L("New take")
        default: nil
        }
    }

    /// What a change to the mix or to one track's own settings is called on the card; nil for any other change.
    private static func mixLabel(_ c: ChatChange, in project: Project) -> String? {
        switch c.action {
        case .volume, .mute, .unmute: L("Volume")
        case .warmth, .reverb, .echo, .grit, .vinyl, .wobble, .pump, .tape: effectTitle(c.action)
        case .sound, .synth, .start, .fade, .punch, .shimmer, .tremble, .width, .low, .high: effectTitle(c.action)
        case .background: L("Background")
        case .busyness, .noteLength:
            c.track.map { project.currentSnapshot?.hasTrack($0) == true } == true
                ? (c.action == .busyness ? L("Busyness") : L("Note length")) : nil
        default: nil
        }
    }

    private static func mixKnob(_ path: WritableKeyPath<MixEffects, Double>, _ c: ChatChange, _ model: ProjectViewModel,
                                _ out: inout ChatOutcome) {
        guard model.project.currentSnapshot != nil else {
            out.applied.append(AppliedChange(action: c.action, kind: .skipped, label: effectTitle(c.action), after: L("Write a take first")))
            return
        }
        var e = model.currentEffects
        let old = e[keyPath: path]
        e[keyPath: path] = step(old, c)
        model.setEffects(e)
        out.applied.append(AppliedChange(action: c.action, kind: .mix, label: effectTitle(c.action), before: pct(old), after: pct(e[keyPath: path])))
    }

    /// A 0...1 knob moved by the change's direction and amount (on = at least halfway, off = 0).
    static func step(_ old: Double, _ c: ChatChange) -> Double {
        let new: Double = switch c.direction {
        case .more: old + c.amount.step
        case .less: old - c.amount.step
        case .on: max(old, 0.5)
        case .off: 0
        case .set: c.value.flatMap { Double($0.filter { $0.isNumber || $0 == "." }) }.map { $0 > 1 ? $0 / 100 : $0 } ?? old + c.amount.step
        }
        return (min(max(new, 0), 1) * 100).rounded() / 100
    }

    /// An instrument's own control moved the same way, over its own range: tone in decibels, fade
    /// and width to both sides of as recorded.
    static func step(_ old: Double, _ c: ChatChange, _ control: SoundControl) -> Double {
        let isTone = control.range.upperBound > 1, size = c.amount.step * (isTone ? 20 : control.range.lowerBound < 0 ? 1.5 : 1)
        let new: Double = switch c.direction {
        case .more: old + size
        case .less: old - size
        case .on: max(old, control.range.upperBound / 2)
        case .off: control.neutral
        case .set: c.value.flatMap { Double($0.filter { $0.isNumber || $0 == "." || $0 == "-" }) }
            .map { !isTone && abs($0) > 1 ? $0 / 100 : $0 } ?? old + size
        }
        let clamped = min(max(new, control.range.lowerBound), control.range.upperBound)
        return isTone ? clamped.rounded() : (clamped * 100).rounded() / 100
    }
    /// As the Mixer writes it: "60", "+30", "−4 dB".
    private static func words(_ v: Double, _ control: SoundControl) -> String {
        if control.range.upperBound > 1 { return ShapeItYourself.decibels(v) }
        return control.range.lowerBound < 0 ? ShapeItYourself.signed(v * 100) : pct(v)
    }

    enum SoundPick: Equatable { case readyMade(ReadyMadeSound), saved(SavedSound) }

    /// The sound a name means on this instrument, in English or the app's language: one of the
    /// player's own first; "synth" is the ready-made one that is mostly synth.
    static func sound(_ value: String, for track: TrackID, saved: [SavedSound] = []) -> SoundPick? {
        let v = OfflineIdeas.fold(value).trimmingCharacters(in: .whitespacesAndNewlines), all = ReadyMadeSound.all(for: track)
        guard !v.isEmpty else { return nil }
        if let own = saved.last(where: { OfflineIdeas.fold($0.name) == v }) { return .saved(own) }
        func isNamed(_ sound: ReadyMadeSound, _ test: (String) -> Bool) -> Bool {
            [sound.name, sound.title].contains { test(OfflineIdeas.fold($0)) }
        }
        if let same = all.first(where: { isNamed($0) { $0 == v } }) { return .readyMade(same) }
        if v.contains("synth") || v.contains("sintet") || v.contains("合成") {
            return (all.first { $0.name.hasSuffix("Synth") } ?? all.last).map { .readyMade($0) }
        }
        return all.first { isNamed($0) { v.contains($0) } }.map { .readyMade($0) }
    }

    static func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))" }
    static func time(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    static func musicStyle(_ value: String?) -> MusicStyle? {
        guard let v = value.map(OfflineIdeas.fold) else { return nil }
        if v.contains("bossa") || v.contains("brazil") { return .bossa }
        if v.contains("lo") || v.contains("hip") { return .lofi }
        return nil
    }

    static func ambience(_ value: String) -> Ambience? {
        let v = OfflineIdeas.fold(value)
        if let a = Ambience(rawValue: v) { return a }
        if v.contains("sea") || v.contains("wave") || v.contains("beach") { return .ocean }
        if v.contains("bird") || v.contains("wood") { return .forest }
        if v.contains("car") || v.contains("driv") || v.contains("highway") { return .road }
        if v.contains("coffee") || v.contains("cafe") || v.contains("cooking") { return .kitchen }
        if v.contains("gray") { return .grey }
        if v.contains("off") || v.contains("silence") || v.contains("nothing") { return Ambience.none }
        return Ambience.allCases.first { v.contains($0.rawValue) && $0 != .none }
    }

    /// The key a change asks for, as one of `MusicKey.names`: "A minor", "Bb", "f# major", "Em";
    /// a `.mode` change keeps the tonic and switches major and minor.
    static func key(for c: ChatChange, from current: String?) -> String? {
        let base = current ?? "C major"
        let raw = (c.value ?? "").trimmingCharacters(in: .whitespaces)
        if c.action == .mode {
            let v = raw.lowercased()
            let mode = v.contains("minor") || v == "m" || v == "min" ? "minor" : v.contains("major") || v == "maj" ? "major" : nil
            guard let mode, let tonic = base.split(separator: " ").first else { return nil }
            return "\(tonic) \(mode)"
        }
        let pattern = #"^([A-Ga-g])\s*(#|♯|b|♭|sharp|flat)?\s*(major|minor|maj|min|m)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: raw).map { String(raw[$0]).lowercased() } }
        var tonic = group(1)!.uppercased()
        switch group(2) {
        case "#", "♯", "sharp": tonic += "#"
        case "b", "♭", "flat":
            let flats = ["Db": "C#", "Eb": "D#", "Gb": "F#", "Ab": "G#", "Bb": "A#", "Cb": "B", "Fb": "E"]
            tonic = flats[tonic + "b"] ?? tonic
        default: break
        }
        let mode = switch group(3) {
        case "minor", "min", "m": "minor"
        case "major", "maj": "major"
        default: base.hasSuffix("minor") ? "minor" : "major"
        }
        let name = "\(tonic) \(mode)"
        return MusicKey.names.contains(name) ? name : nil
    }

    static func trackEffectTitle(_ action: ChatAction, _ track: TrackID) -> String {
        switch action {
        case .warmth: L("\(track.title) warmth")
        case .reverb: L("\(track.title) reverb")
        case .echo: L("\(track.title) echo")
        default: L("\(track.title) grit")
        }
    }

    static func soundTitle(_ action: ChatAction, _ track: TrackID) -> String {
        switch action {
        case .synth: L("\(track.title) synth")
        case .start: L("\(track.title) start")
        case .fade: L("\(track.title) fade")
        case .punch: L("\(track.title) punch")
        case .shimmer: L("\(track.title) shimmer")
        case .tremble: L("\(track.title) tremble")
        case .width: L("\(track.title) width")
        case .low: L("\(track.title) lows")
        case .high: L("\(track.title) highs")
        default: L("\(track.title) sound")
        }
    }

    static func effectTitle(_ action: ChatAction) -> String {
        switch action {
        case .warmth: L("Warmth")
        case .reverb: L("Reverb")
        case .echo: L("Echo")
        case .grit: L("Grit")
        case .vinyl: L("Vinyl")
        case .wobble: L("Wobble")
        case .pump: L("Pump")
        case .tape: L("Tape")
        case .synth: L("Blend")
        case .start: L("Start (note)")
        case .fade: L("Fade")
        case .punch: L("Punch")
        case .shimmer: L("Shimmer")
        case .tremble: L("Tremble")
        case .width: L("Width")
        case .low: L("Low")
        case .high: L("High")
        case .sound: L("Sound")
        default: action.rawValue
        }
    }

    /// "Writing" or "#2 in line".
    static func writingStatus(of track: TrackID, _ model: ProjectViewModel) -> String {
        if model.rewritingTrack == track { return L("Writing") }
        if let slot = model.rewriteSlot(of: track) { return L("#\(slot + (model.isGenerating || model.rewritingTrack != nil ? 1 : 0)) in line") }
        return L("Writing")
    }
}
