import Foundation

/// A short description of the song as it is now, sent with every message so the model knows
/// what "softer" or "the melody" refers to. Values are 0–100; kept short so a long chat
/// doesn't fill the model's context.
@MainActor
enum ChatContext {
    static func describe(_ model: ProjectViewModel) -> String {
        let p = model.project
        var lines: [String] = []
        var song = "Style \(p.style == .bossa ? "bossa" : "lofi")"
        song += ", key \(model.displayedKey ?? "auto")"
        song += ", tempo \(model.displayedTempo.map { "\(Int($0.rounded())) BPM" } ?? "auto")"
        song += ", length \(Int((p.currentSnapshot?.lengthSeconds ?? p.lengthSeconds).rounded())) s"
        lines.append(song + ".")
        lines.append("Busyness \(pct(p.songBusyness)), note length \(pct(p.songNoteLength)), groove \(pct(p.songGroove)), dynamics \(pct(p.songDynamics)).")
        if let snapshot = p.currentSnapshot {
            let tracks = snapshot.tracks.map { t -> String in
                var s = "\(t.id.rawValue) volume \(pct(t.volume))"
                if t.isMuted { s += " muted" }
                if t.isLocked { s += " locked" }
                if let b = t.busyness { s += " busyness \(pct(b))" }
                if let sound = t.sound { s += " sound \(sound.readyMade(for: t.id)?.name ?? "custom")" }
                return s
            }
            lines.append("Tracks: " + tracks.joined(separator: "; ") + ".")
            lines.append("Sounds: " + snapshot.tracks.map { t in
                let saved = model.store.savedSounds(for: t.id).suffix(3).map { String($0.name.prefix(30)) }
                return "\(t.id.rawValue) " + (ReadyMadeSound.all(for: t.id).map(\.name) + saved).joined(separator: ", ")
            }.joined(separator: "; ") + ".")
            let missing = TrackID.optional.filter { !snapshot.hasTrack($0) }.map(\.rawValue)
            if !missing.isEmpty { lines.append("Could add: " + missing.joined(separator: ", ") + ".") }
        } else {
            lines.append("No take written yet.")
        }
        let e = model.currentEffects
        var mix = "Mix: warmth \(pct(e.warmth)), reverb \(pct(e.reverb)), vinyl \(pct(e.vinyl)), wobble \(pct(e.wobble)), pump \(pct(e.pump)), tape \(pct(e.tape))"
        mix += e.background.isOn ? ", background \(e.background.ambience.rawValue) \(pct(e.background.level))." : ", no background."
        lines.append(mix)
        if model.isGenerating { lines.append("A new take is being written.") }
        if let t = model.rewritingTrack { lines.append("The \(t.rawValue) is being rewritten.") }
        return lines.joined(separator: "\n")
    }

    static func pct(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 100).rounded()) }
}
