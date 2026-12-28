import Foundation
import FoundationModels
import Observation

/// Answers one chat message: what it asks the song to change.
@MainActor
protocol ChatResponding: AnyObject {
    /// `song` is `ChatContext`'s description; `earlier` the last few turns, oldest first.
    /// Throws `InterpretProblem`.
    func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply
    /// What kind of message this is; nil when that can't be told.
    func sort(_ message: String) async -> ChatRoute?
    /// Where a wish for the whole song points; nil when that can't be told.
    func theme(of wish: String) async -> ChatTheme?
    func prewarm()
}

extension ChatResponding {
    func sort(_ message: String) async -> ChatRoute? { nil }
    func theme(of wish: String) async -> ChatTheme? { nil }
}

/// The on-device model. Each message gets a fresh session carrying the song and the last few
/// turns, so a long chat never fills the model's small context.
@MainActor
final class ModelChatResponder: ChatResponding {
    private var warm: LanguageModelSession?
    var timeout: Duration = .seconds(12)

    nonisolated init() {}

    static let instructions = """
        You help someone change an instrumental lo-fi or bossa nova song they are listening to in an app \
        that writes its music on the device. Read their message and the song as it is now, and choose \
        changes from the lists you are given. Include one change for every thing they ask for, and \
        no others. \
        Softer, quieter and louder are volume; calmer or simpler is less busyness, busier is more; \
        dreamier is longer notes and more reverb; warmer is more warmth; faster and slower are tempo; \
        dusty or old is more vinyl and tape; an instrument that should sound like something is sound, \
        with one of its sounds as value; a softer start of its notes is more softStart, not volume. When they name an instrument, set track. \
        If it is unclear which track they mean, make no changes and ask. If they ask for something \
        the app can't do, or it isn't about the music, make no changes and say what can change. \
        Never say I. Never write lyrics, and never name real artists or songs.
        """

    func prewarm() {
        guard SongIdeaModel.isAvailable, warm == nil else { return }
        let session = LanguageModelSession(model: SongIdeaModel.model, instructions: Self.instructions)
        session.prewarm()
        warm = session
    }

    func reply(to message: String, song: String, earlier: [String]) async throws -> ChatReply {
        guard SongIdeaModel.isAvailable else { throw InterpretProblem.modelUnavailable }
        do {
            return try await ask(message, song: song, earlier: earlier)
        } catch let error as LanguageModelError {
            // Too long for the model's context: once more without the earlier turns.
            if case .contextSizeExceeded = error, !earlier.isEmpty {
                do { return try await ask(message, song: song, earlier: []) } catch { throw SongIdeaModel.problem(for: error) }
            }
            throw SongIdeaModel.problem(for: error)
        } catch {
            throw SongIdeaModel.problem(for: error)
        }
    }

    func sort(_ message: String) async -> ChatRoute? {
        guard SongIdeaModel.isAvailable else { return nil }
        return await ChatSort.byModel(message)
    }

    func theme(of wish: String) async -> ChatTheme? {
        guard SongIdeaModel.isAvailable else { return nil }
        return await ChatSort.label(ModelChatTheme.self, ModelChatTheme.instructions, wish).flatMap { ChatTheme(rawValue: $0.theme) }
    }

    private func ask(_ message: String, song: String, earlier: [String]) async throws -> ChatReply {
        let session = warm ?? LanguageModelSession(model: SongIdeaModel.model, instructions: Self.instructions)
        warm = nil
        let history = earlier.isEmpty ? "" : "Earlier in this chat:\n" + earlier.joined(separator: "\n") + "\n\n"
        let prompt = "\(history)The song now:\n\(song)\n\nThey say: \"\(message)\"\nAnswer in the language of their message."
        let timeout = timeout
        let answer = try await withThrowingTaskGroup(of: ModelChatReply?.self) { group in
            group.addTask {
                try await session.respond(to: prompt, generating: ModelChatReply.self,
                                          options: GenerationOptions(temperature: 0.3)).content
            }
            group.addTask { try await Task.sleep(for: timeout); return nil }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let reply = first else { throw InterpretProblem.tooSlow }
            return reply
        }
        return answer.chatReply
    }
}

/// The Talk conversation of one song. What was said is saved beside the song; Undo works while
/// the song is open.
/// Every message becomes a turn whose changes are made at once (or after a tap, for the big
/// ones) and can be taken back with one Undo.
@MainActor
@Observable
final class SongChat {
    struct Turn: Identifiable, Equatable {
        enum State: Equatable { case thinking, answered, failed(String) }
        let id = UUID()
        let message: String
        var state: State = .thinking
        /// What is still being worked out: the part of the message the words alone didn't cover.
        var waiting: String?
        var reply = ""
        /// An answer to a question, or to how the person is doing: nothing in the song changed.
        var said: [ChatBlock] = []
        /// Moves to tick, for a wish about the whole song.
        var plan: ChatPlan?
        var outcome = ChatOutcome()
        var suggestions: [String] = []
        var question: String?
        var choices: [String] = []
        /// What its question is about: the answer may leave it out ("Louder").
        var about: TrackID?
        /// Changes that wait for an instrument.
        var pending: [ChatChange] = []
        /// The part of the song its question is about.
        var part: ClosedRange<Double>?
        /// "Guitar 0:10–0:18": the section that was selected on the timeline when this was asked.
        var selection: String?
        /// Its question is whether to change everything, since a part can't be.
        var isWholeSongQuestion = false
        /// Read with keywords, not the model.
        var usedKeywords = false
        /// The song before this turn changed it.
        var restorePoint: Project?
        var isUndone = false
        /// This message took back an earlier turn's changes.
        var tookBack = false
        /// Not Now was pressed on its question.
        var declined = false
        /// About how the person is doing: never saved.
        var isPrivate = false
        /// Read back from disk: there to read, with no Undo.
        var isRestored = false
        /// The take it was about.
        var version: Version.ID?
        /// The take its change to a part of the song made.
        var madeVersion: Version.ID?
        /// The moves among its suggestions: a tap does exactly that, whatever the words.
        var offered: [ChatMove] = []
        /// What Talk learned from it, to unlearn on Undo.
        var learned: [TalkTaste.Key] = []

        /// The mix before this turn changed it, to compare with.
        var mixBefore: MixState? {
            guard canUndo, outcome.made.contains(where: { $0.kind == .mix && $0.asked == nil }) else { return nil }
            return restorePoint?.currentSnapshot.map(MixState.init)
        }
        var canUndo: Bool { restorePoint != nil && !isUndone && !outcome.made.isEmpty }
    }

    private(set) var turns: [Turn] = []
    /// The line the band left, when nobody asked.
    private(set) var note: TalkNote?
    /// The take the last note was about: each gets one at most.
    @ObservationIgnored private var noted: Version.ID?
    let taste: TalkTaste
    /// The turn of the Band Meeting going on now.
    private(set) var meeting: Turn.ID?
    @ObservationIgnored private var meetingTask: Task<Void, Never>?
    /// How fast a meeting goes: 1 in real time, 0 at once (tests).
    @ObservationIgnored var meetingPace = 1.0
    @ObservationIgnored private(set) weak var model: ProjectViewModel?
    /// Called the moment a message is added, before its reply (the tutorial's Talk callout
    /// steps aside then, so it never lands on the new message).
    @ObservationIgnored var onTurnAdded: (() -> Void)?
    /// Whether the starters include rewriting a track. Off during the tutorial's Talk step: a
    /// rewrite needs the music model, which may still be loading then.
    var suggestsRewrites = true
    @ObservationIgnored private let responder: ChatResponding?
    @ObservationIgnored private let modelReady: () -> Bool

    /// `responder` nil = keywords only. `modelReady` says whether Apple Intelligence can be used.
    init(model: ProjectViewModel, responder: ChatResponding? = ModelChatResponder(), taste: TalkTaste = .shared,
         modelReady: @escaping () -> Bool = { SongIdeaModel.isAvailable }) {
        self.model = model
        self.responder = responder
        self.modelReady = modelReady
        self.taste = taste
        if let saved = model.store.talk(of: model.project.id) {
            turns = saved.turns.map { $0.restored(current: model.project.currentVersionID) }
            noted = saved.noted
        }
    }

    // MARK: Saving

    private func save() {
        guard let model else { return }
        let turns = turns.compactMap { SavedTalk.Turn($0, version: model.project.currentVersionID) }
        model.store.saveTalk(SavedTalk(turns: Array(turns.suffix(SavedTalk.maxTurns)), noted: noted), of: model.project.id)
    }

    /// Forgets this song's chat. The song stays as it is.
    func clear() {
        guard !isThinking else { return }
        endMeeting()
        model?.hearInTalk(nil)
        turns = []
        save()
    }

    // MARK: Quiet notes

    /// After a take, or when a song is opened: the band may leave one line. From the notes alone,
    /// so it costs no memory while music is written.
    func leaveNote() {
        guard taste.leavesNotes, let model, !model.isTutorialOn(), !model.isGeneratorBusy, let song = model.project.currentSnapshot,
              let version = model.project.currentVersionID, noted != version else { return }
        noted = version
        note = nil
        save()
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        guard let fact = MoveBook.remarks(ears, limit: 1).first, let track = fact.tracks.first else { return }
        note = TalkNote(track: track, fact: fact, version: version)
    }

    /// The note, while it is still about the song that is heard.
    var currentNote: TalkNote? {
        guard let note, taste.leavesNotes, meeting == nil, note.version == model?.project.currentVersionID,
              case .says(_, let text, _) = ChatAnswers.line(note.fact, by: note.track) else { return nil }
        // Said in the chat already.
        return turns.contains { $0.said.contains { if case .says(_, text, _) = $0 { true } else { false } } } ? nil : note
    }

    func dismissNote() { note = nil }

    /// The note becomes part of the chat, with what could change.
    func openNote() {
        guard let model, let note = currentNote, !isThinking else { return }
        self.note = nil
        var turn = Turn(message: "")
        turn.said = [ChatAnswers.line(note.fact, by: note.track)]
        turn.reply = ChatAnswers.Answer(blocks: turn.said).spoken
        turn.plan = MoveBook.propose([], for: model, offered: offeredMoves, writes: suggestsRewrites, taste: taste).plan
        turn.version = note.version
        turn.state = .answered
        turns.append(turn)
        save()
    }

    /// Moves offered in this chat already.
    private var offeredMoves: Set<ChatMove.ID> { Set(turns.flatMap { ($0.plan?.moves ?? []) + $0.offered }.map(\.id)) }

    // MARK: Learning

    private func learn(from i: Int) {
        guard let model, !model.isTutorialOn() else { return }
        let new = TalkTaste.keys(turns[i].outcome.made).filter { !turns[i].learned.contains($0) }
        taste.kept(new)
        turns[i].learned += new
    }

    var isThinking: Bool { turns.last?.state == .thinking }

    /// What Talk is doing while a turn thinks, in a few words.
    private(set) var progress = ""

    /// Shown once at the top when the model can't be used: why simple matching is used instead.
    var keywordNote: String? {
        responder == nil || !modelReady() ? (SongIdeaModel.unavailableReason ?? L("Simple matching is used.")) : nil
    }

    func prewarm() { if modelReady() { responder?.prewarm() } }

    /// Requests to start from, chosen for this song.
    var starterSuggestions: [String] {
        guard let model else { return [] }
        var out: [String] = []
        let snapshot = model.project.currentSnapshot
        if suggestsRewrites, snapshot != nil { out.append(L("What does the band think?")) }
        if let drums = snapshot?.tracks.first(where: { $0.id == .drums }), drums.volume > 0.35, !drums.isMuted { out.append(L("Softer drums")) }
        // Changes heard at once first: tempo and busyness are only heard in the next take.
        let background = model.currentEffects.background
        out.append(!background.isOn ? L("Add rain") : background.ambience == .rain ? L("Ocean waves instead") : L("Rain instead"))
        // The tutorial's: Talk answers questions too.
        if !suggestsRewrites { out.append(L("What key is this in?")) }
        out.append(L("More wobble"))
        if suggestsRewrites, let piano = snapshot?.tracks.first(where: { $0.id == .piano }), piano.sound == nil, !piano.isMuted {
            out.append(L("Piano like a synth"))
        }
        if suggestsRewrites, snapshot?.hasTrack(.bass) == true { out.append(L("Rewrite the bass")) }
        return out
    }

    // MARK: Sending

    static let maxLength = 300

    func send(_ text: String) async {
        var message = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxLength))
        guard !message.isEmpty, !isThinking, let model else { return }
        endMeeting()
        let move = turns.last?.offered.first { $0.title == message }
        turns.append(Turn(message: message))
        onTurnAdded?()
        let i = turns.count - 1
        model.markTalkChange(nil)
        turns[i].version = model.project.currentVersionID
        model.hearInTalk(nil)
        progress = L("Listening through…")
        defer { save() }

        if let move { return finish(i, reply: ChatReply(reply: "", changes: move.changes), keywords: false) }
        if BandMeeting.isAsked(message) {
            Explore.shared.tick(.ask)
            if !startMeeting(i) { offerPlan(i, for: []) }   // nobody has a remark to make
            return
        }
        if ChatHelp.opensExport(message), model.project.hasGenerated {
            model.opensExport = true
            turns[i].reply = L("Opened Export.")
            turns[i].state = .answered
            return
        }
        if answerTheQuestion(i, with: message) { return }
        let acted = acting(before: i)
        if let followUp = ChatFollowUp.byWords(message, after: context(acted)), follow(followUp, i, after: acted) { return }
        if changePart(i, with: message, after: acted) { return }
        // The words first: quicker, and they know the plain ones. The model sorts the rest.
        var route = ChatSort.byWords(message)
        // "Even softer" is about the instrument the chat was about.
        if route == nil || route?.kind == .change, let track = tracks(of: acted).first, tracks(of: acted).count == 1,
           let changes = OfflineChat.changes(from: message, about: track), changes != OfflineChat.changes(from: message) {
            return finish(i, reply: ChatReply(reply: "", changes: changes), keywords: responder == nil || !modelReady())
        }
        // How the app works, and what it doesn't have: said before the model can make something up.
        if route?.kind == .question, route?.topic != .word, route?.topic != .help || ChatHelp.asked(in: message) == .undo, let help = ChatHelp.asked(in: message) {
            return says(i, help.answer)
        }
        if route?.kind != .question, let limit = ChatLimit.asked(in: message) {
            // What else was asked for is still done; "chorus" there is a part of a song, not an effect.
            let rest = OfflineChat.changes(from: message)?.filter { limit != .arrangement || $0.action != .shimmer } ?? []
            let answer = limit.answer(in: model)
            if rest.isEmpty { return says(i, answer) }
            finish(i, reply: ChatReply(reply: "", changes: rest, suggestions: answer.suggestions), keywords: false)
            turns[i].said = answer.blocks
            return
        }
        if route == nil || route?.kind == .change {
            // What the words say completely is done now; the model only gets what is left.
            let reading = ChatReading(message)
            if reading.isComplete { return finish(i, reply: ChatReply(reply: "", changes: reading.changes), keywords: responder == nil || !modelReady()) }
            if !reading.changes.isEmpty, responder != nil, modelReady() {
                finish(i, reply: ChatReply(reply: "", changes: reading.changes), keywords: false)
                message = reading.rest.joined(separator: ", ")
                route = ChatSort.byWords(message)
                turns[i].suggestions = []
                turns[i].offered = []
                turns[i].waiting = message
                turns[i].state = .thinking
                // Shown before the model takes the processor.
                try? await Task.sleep(for: .milliseconds(30))
            }
            if ask(i, about: message) { turns[i].waiting = nil; return }
        }
        defer { turns[i].waiting = nil }
        let known = route != nil
        progress = OfflineChat.track(in: message).map { L("Finding it: \($0.inlineTitle)…") } ?? L("Finding the right change…")
        // The rest of a request that names an instrument is a request: nothing to sort.
        if route == nil, turns[i].waiting != nil, OfflineChat.track(in: message) != nil { route = ChatRoute(kind: .change) }
        if route == nil, let responder, modelReady() { route = await responder.sort(message) }
        if route?.kind == .plan { progress = L("Looking for ideas…"); return await plan(i, for: message) }
        if let route, route.kind == .question || route.kind == .mood {
            let answer = ChatAnswers.answer(to: route, about: model)
            turns[i].isPrivate = route.kind == .mood
            if route.kind == .question { Explore.shared.tick(.ask) }
            turns[i].said = answer.blocks
            turns[i].reply = answer.spoken
            turns[i].suggestions = answer.suggestions
            turns[i].state = .answered
            return
        }

        var reply: ChatReply
        var keywords = false
        if let responder, modelReady() {
            do {
                reply = try await responder.reply(to: message, song: ChatContext.describe(model), earlier: earlier())
                if reply.question == nil, let found = OfflineChat.changes(from: message) {
                    if reply.changes.isEmpty {
                        // The model found nothing to change and asked nothing: the keywords did.
                        reply = ChatReply(reply: "", changes: found)
                        keywords = true
                    } else {
                        // It can take a softer start for less of it: the words themselves say which.
                        for k in found where k.action == .start {
                            for i in reply.changes.indices where reply.changes[i].action == .start && reply.changes[i].track == k.track {
                                reply.changes[i].direction = k.direction
                            }
                        }
                        // "Take out the vinyl" is none of it, and "turn it down" is not more.
                        for k in found where k.direction == .off || k.direction == .less {
                            for i in reply.changes.indices where reply.changes[i].action == k.action && reply.changes[i].track == k.track && (k.direction == .off || reply.changes[i].direction == .more) {
                                reply.changes[i].direction = k.direction
                            }
                        }
                        // It can also give one instrument's change to the next one in the sentence.
                        reply.changes.removeAll { OfflineChat.isMeantForAnother($0, in: message) }
                        // For the whole band, the words again: the model names one instrument, or none.
                        if let band = found.first(where: { $0.bandSound != nil }) {
                            reply.changes.removeAll { $0.action.isKindOfSound }
                            reply.changes.append(band)
                        }
                        // The small model sometimes drops part of a request ("…and add rain"):
                        // what the keywords clearly found and the model left out is added.
                        let missed = found.filter { k in
                            !reply.changes.contains {
                                ($0.action == k.action || $0.action.isKindOfSound && k.action.isKindOfSound) && ($0.track == k.track || k.track == nil)
                            }
                        }
                        if !missed.isEmpty {
                            reply.changes = Array((reply.changes + missed).prefix(4))
                            reply.reply = ""   // its words no longer cover everything
                        }
                    }
                }
            } catch {
                if SongIdeaModel.problem(for: error) == .declined, turns[i].outcome.applied.isEmpty {
                    turns[i].state = .failed(L("Couldn’t help with that. Try asking about the music."))
                    return
                }
                reply = Self.offlineReply(to: message)
                keywords = true
            }
        } else {
            reply = Self.offlineReply(to: message)
            keywords = true
        }
        // The part done already was taken back meanwhile: the rest goes with it.
        if turns[i].isUndone { turns[i].state = .answered; return }
        // Sorted as a change, but there is none in it: a wish after all.
        if !known, route != nil, reply.changes.isEmpty, reply.question == nil, turns[i].waiting == nil || !ChatTheme.named(in: message).isEmpty { return await plan(i, for: message) }
        // The model can say one thing twice, which would move the knob twice.
        var seen = Set<String>()
        reply.changes.removeAll { !seen.insert("\($0.action) \($0.track?.rawValue ?? "")").inserted }
        // Nor what is done already.
        let done = Set(turns[i].outcome.applied.map { "\($0.action) \($0.track?.rawValue ?? "")" })
        reply.changes.removeAll { done.contains("\($0.action) \($0.track?.rawValue ?? "")") }
        if let left = turns[i].waiting, reply.changes.isEmpty, reply.question == nil {
            turns[i].outcome.applied.append(AppliedChange(action: .undo, kind: .skipped, label: left, after: L("Not understood")))
            turns[i].state = .answered
            return
        }
        finish(i, reply: reply, keywords: keywords)
    }

    // MARK: While typing

    /// What a message would do, when its words alone say it: "Drums, softer". Empty when unsure,
    /// so what is shown is always what happens.
    func understood(_ text: String) -> [ChatChange] {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard message.count > 2, message.count <= Self.maxLength, !isThinking, let model, let song = model.project.currentSnapshot, model.mixBlocker == nil,
              turns.last?.question == nil, !BandMeeting.isAsked(message), !ChatHelp.opensExport(message),
              ChatFollowUp.byWords(message, after: context(acting(before: turns.count))) == nil, ChatLimit.asked(in: message) == nil else { return [] }
        if let route = ChatSort.byWords(message), route.kind != .change { return [] }
        func fits(_ changes: [ChatChange]) -> [ChatChange] {
            changes.allSatisfy { $0.track == nil || $0.action == .addTrack || song.hasTrack($0.track!) } ? changes : []
        }
        let named = ChatPlace.named(in: message), selected = model.sectionSelection
        if let named {
            let reading = ChatReading(named.rest, inPart: true), ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
            guard reading.isComplete, reading.changes.allSatisfy(\.worksInAPart),
                  let part = named.place.range(bars: ears.bars, length: song.lengthSeconds, selection: selected?.range) else { return [] }
            return fits(reading.changes.map { var c = $0; c.part = part; return c })
        }
        let reading = ChatReading(message)
        guard reading.isComplete else { return [] }
        if let selected, reading.changes.allSatisfy({ $0.worksInAPart && $0.track == selected.track }) {
            return fits(reading.changes.map { var c = $0; c.part = selected.range; return c })
        }
        return fits(reading.changes)
    }

    private func says(_ i: Int, _ answer: ChatAnswers.Answer) {
        turns[i].said = answer.blocks
        turns[i].reply = answer.spoken
        turns[i].suggestions = answer.suggestions
        turns[i].state = .answered
    }

    // MARK: A part of the song

    /// "Mute the guitar in the first half": done to that part only, from the words alone, since the
    /// model mixes parts up. False when the message is about the whole song.
    private func changePart(_ i: Int, with message: String, after acted: Int?) -> Bool {
        guard let model, let song = model.project.currentSnapshot, !ChatSort.isQuestion(message), ChatLimit.asked(in: message) == nil else { return false }
        let named = ChatPlace.named(in: message), selected = model.sectionSelection
        // "Softer drums, add rain, and the guitar softer at the end": the end is the guitar's, since
        // rain can't be added to a part. What the others ask for is done to the whole song first.
        let clauses = OfflineChat.clauses(of: message)
        if let named, named.place != .here, clauses.count > 1 {
            let here = clauses.filter { ChatPlace.named(in: $0) != nil }, others = ChatReading(clauses.filter { ChatPlace.named(in: $0) == nil }.joined(separator: ", "))
            if !here.isEmpty, here.count < clauses.count, others.isComplete, !others.changes.allSatisfy(\.worksInAPart) {
                finish(i, reply: ChatReply(reply: "", changes: others.changes), keywords: false)
                turns[i].suggestions = []
                turns[i].offered = []
                if !changePart(i, with: here.joined(separator: ", "), after: acted) {
                    turns[i].outcome.applied.append(AppliedChange(action: .undo, kind: .skipped, label: here.joined(separator: ", "), after: L("Not understood")))
                }
                return true
            }
        }
        let text = named?.rest ?? message
        var changes = OfflineChat.changes(from: text) ?? []
        if changes.contains(where: \.hasNoPlace) { return false }
        let ears = SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)
        let part: ClosedRange<Double>
        if let named {
            if named.place == .here, selected == nil {
                guard !changes.isEmpty else { return false }
                says(i, .init(blocks: [.says(.producer, L("Which part? Select it on the timeline, or say when: “at 0:20”, “the ending”."))]))
                return true
            }
            guard let range = named.place.range(bars: ears.bars, length: song.lengthSeconds, selection: selected?.range) else {
                says(i, .init(blocks: [.says(.producer, L("The song lasts \(formatTimecode(song.lengthSeconds))."))]))
                return true
            }
            part = range
        } else {
            // A selected section takes what can be done to it, unless another instrument is named.
            guard let selected, !changes.isEmpty, changes.allSatisfy({ $0.worksInAPart && ($0.track == nil || $0.track == selected.track) }) else { return false }
            part = selected.range
        }
        if let selected, named == nil || named?.place == .here {
            turns[i].selection = selected.track.title + " " + model.label(selected.range)
            for c in changes.indices where changes[c].track == nil && changes[c].worksInAPart { changes[c].track = selected.track }
        }
        let calmer = ChatFollowUp.Text(text).hasStem(["calm", "ruhig", "tranquil", "安静", "平静"])
        changes = changes.compactMap { change in
            var change = change
            // An instrument leaves a part by falling silent there.
            if change.action == .removeTrack { change.action = .mute }
            // Calmer is softer there. Fewer notes can't be promised for a few bars, so that is asked about.
            if change.action == .busyness {
                guard calmer, change.direction == .less else { return nil }
                change.action = .volume
            }
            return change
        }
        guard !changes.isEmpty else {
            let isBusy = ChatFollowUp.Text(text).hasStem(["bus", "crowd", "voll", "uberladen", "cargad", "llen", "charge", "rempli", "pien", "affollat", "chei", "carregad", "繁", "满", "忙"])
            let track = OfflineChat.track(in: text) ?? (named?.place == .here ? selected?.track : nil)
            let busiest = song.tracks.filter { !$0.isMuted }.max { NoteEditing.notes($0.notes, in: part).count < NoteEditing.notes($1.notes, in: part).count }
            turns[i].about = track ?? (isBusy ? busiest?.id : nil)
            turns[i].question = track == nil && isBusy && busiest != nil ? L("Most notes there: \(busiest!.id.title). What should change?") : L("What should change at \(model.label(part))?")
            turns[i].choices = [L("Softer"), L("Silent"), L("New notes")]
            turns[i].part = part
            turns[i].state = .answered
            return true
        }
        make(changes, in: part, i)
        return true
    }

    /// Does what can be done to a part, and asks before the rest changes the whole song.
    private func make(_ changes: [ChatChange], in part: ClosedRange<Double>, _ i: Int) {
        guard let model, let song = model.project.currentSnapshot else { return }
        let inPart = changes.filter(\.worksInAPart).map { var change = $0; change.part = part; return change }
        let unnamed = inPart.filter { $0.track == nil && $0.action != .volume }
        let ready = inPart.filter { !unnamed.contains($0) }, whole = changes.filter { !$0.worksInAPart }
        if !ready.isEmpty { finish(i, reply: ChatReply(reply: "", changes: ready), keywords: false) }
        if !unnamed.isEmpty {
            turns[i].question = L("Which instrument?")
            turns[i].choices = song.tracks.filter { !$0.isMuted && !NoteEditing.notes($0.notes, in: part).isEmpty }.map(\.id.title)
            turns[i].pending = unnamed
            turns[i].part = part
        } else if !whole.isEmpty {
            turns[i].question = L("That only works on the whole song. Change all of it?")
            turns[i].choices = [L("Whole Song"), L("Not Now")]
            turns[i].pending = whole
            turns[i].isWholeSongQuestion = true
        }
        turns[i].state = .answered
    }

    // MARK: One question

    /// Asks when the message is half a request: an instrument and nothing to do with it ("bass"),
    /// or something to do and no instrument ("softer").
    private func ask(_ i: Int, about message: String) -> Bool {
        guard let song = model?.project.currentSnapshot, model?.mixBlocker == nil else { return false }
        let changes = OfflineChat.changes(from: message)
        if changes == nil, let track = OfflineChat.onlyTrack(in: message), song.hasTrack(track) {
            turns[i].question = L("What should change? \(track.title):")
            turns[i].choices = [L("Louder"), L("Softer"), L("New notes")]
            turns[i].about = track
        } else if let changes, changes.allSatisfy(\.lacksTrack) {
            turns[i].question = L("Which instrument?")
            turns[i].choices = song.tracks.filter { !$0.isMuted }.map(\.id.title)
            turns[i].pending = changes
        } else { return false }
        turns[i].state = .answered
        return true
    }

    /// The answer to the last turn's question; anything else is a message of its own.
    private func answerTheQuestion(_ i: Int, with message: String) -> Bool {
        guard i > 0, turns[i - 1].question != nil else { return false }
        let asked = turns[i - 1]
        var changes: [ChatChange] = []
        if asked.isWholeSongQuestion {
            let text = OfflineIdeas.fold(message), answer = ChatFollowUp.byWords(message, after: .init(isAsked: true))
            if text == OfflineIdeas.fold(asked.choices[0]) || answer == .yes { finish(i, reply: ChatReply(reply: "", changes: asked.pending), keywords: false) }
            else if text == OfflineIdeas.fold(asked.choices[1]) || answer == .no { turns[i].reply = L("Nothing changed."); turns[i].state = .answered }
            else { return false }
            return true
        }
        if let part = asked.part {
            if !asked.pending.isEmpty, let track = OfflineChat.onlyTrack(in: message) {
                changes = asked.pending.map { var change = $0; change.track = track; return change }
            } else if OfflineIdeas.fold(message) == OfflineIdeas.fold(L("Silent")) {
                changes = [ChatChange(action: .mute, track: asked.about, direction: .off)]
            } else if ChatPlace.named(in: message) == nil, let found = OfflineChat.changes(from: message, about: asked.about), found.allSatisfy(\.worksInAPart),
                      found.allSatisfy({ $0.track == nil || $0.track == asked.about || asked.about == nil }) {
                changes = found
            }
            guard !changes.isEmpty else { return false }
            make(changes, in: part, i)
            return true
        }
        if !asked.pending.isEmpty, let track = OfflineChat.onlyTrack(in: message) {
            changes = asked.pending.map { var change = $0; change.track = track; return change }
        } else if let track = asked.about, let found = OfflineChat.changes(from: message, about: track), found != OfflineChat.changes(from: message) {
            changes = found
        }
        guard !changes.isEmpty else { return false }
        finish(i, reply: ChatReply(reply: "", changes: changes), keywords: false)
        return true
    }

    // MARK: Following up

    /// The turn a short remark is about: the last one that changed, planned or asked something.
    private func acting(before i: Int) -> Int? {
        turns[..<i].lastIndex { !$0.isRestored && !$0.isUndone && ($0.plan?.state == .offered || $0.outcome.confirmation != nil || !$0.outcome.realChanges.isEmpty) }
    }

    private func tracks(of turn: Int?) -> Set<TrackID> { Set(turn.map { turns[$0].outcome.realChanges.compactMap(\.track) } ?? []) }

    private func context(_ turn: Int?) -> ChatFollowUp.Context {
        guard let turn = turn.map({ turns[$0] }) else { return .init() }
        return .init(tracks: Set(turn.outcome.realChanges.compactMap(\.track)), hasChange: !turn.outcome.realChanges.isEmpty,
                     plan: turn.plan?.state == .offered ? turn.plan!.moves : [], hasWays: turn.plan?.ways.isEmpty == false, isAsked: turn.outcome.confirmation != nil)
    }

    /// Answers a remark about an earlier turn; false when it turns out not to be one.
    private func follow(_ followUp: ChatFollowUp, _ i: Int, after acted: Int?) -> Bool {
        guard let model else { return false }
        func says(_ text: String, chips: [String] = []) {
            turns[i].reply = text
            turns[i].suggestions = chips
            turns[i].state = .answered
        }
        switch followUp {
        case .unsure:
            if let acted, !turns[acted].outcome.realChanges.isEmpty { says(L("Keep it, or try one of these:"), chips: [L("A bit more"), L("Too much"), L("Put it back")]) }
            else { says(L("Take your time. You could start with one of these:"), chips: starterSuggestions) }
        case .whatChanged:
            let changes = changesSoFar
            says(changes.isEmpty ? L("Nothing in the song has changed in this chat.") : L("Changed since you opened the song: \(changes).") )
        case .why:
            guard let acted else { return false }
            explain(turns[acted], in: i)
        case .putBack:
            finish(i, reply: ChatReply(reply: "", changes: [ChatChange(action: .undo, direction: .set)]), keywords: false)
        case .yes:
            guard let acted else { return false }
            let id = turns[acted].id
            if let plan = turns[acted].plan, plan.state == .offered, plan.changes.isEmpty, !plan.ways.isEmpty {
                says(L("Which one?"), chips: ChatWay.allCases.map(\.title))
                return true
            }
            if turns[acted].outcome.confirmation != nil { confirm(id) } else { doPlan(id) }
            says(Self.summary(of: turns[acted].outcome))
        case .no:
            guard let acted else { return false }
            let id = turns[acted].id
            if turns[acted].outcome.confirmation != nil { notNow(id) } else { declinePlan(id) }
            says(L("Nothing changed."))
        case .pick(let steps, let keep):
            guard let acted, let plan = turns[acted].plan, plan.state == .offered else { return false }
            if !plan.ways.isEmpty {
                guard keep, steps.count == 1, let way = ChatWay(rawValue: steps[0]) else { return false }
                turns[acted].plan?.way = way
                doPlan(turns[acted].id)
                says(Self.summary(of: turns[acted].outcome))
                return true
            }
            pick(steps, keep: keep, of: plan, from: acted, in: i)
        case .more, .tooMuch, .same:
            guard let acted else { return false }
            let last = turns[acted].outcome.realChanges
            // A change to a part goes on in that part.
            let parts = last.compactMap(\.asked)
            if !parts.isEmpty {
                var changes: [ChatChange] = []
                for part in parts {
                    var change = part
                    switch followUp {
                    case .more(let little): if little { change.amount = .little }
                    case .tooMuch:
                        // Taken back, and made again smaller. Silence and new notes have no smaller.
                        guard part.action == .volume, part.amount != .little else { continue }
                        change.amount = part.amount == .lot ? .some : .little
                    case .same(let tracks):
                        changes += tracks.filter { $0 != part.track }.map { var change = part; change.track = $0; return change }
                        continue
                    default: break
                    }
                    changes.append(change)
                }
                if followUp == .tooMuch { changes.insert(ChatChange(action: .undo, direction: .set), at: 0) }
                finish(i, reply: ChatReply(reply: "", changes: changes), keywords: false)
                return true
            }
            guard let changes = ChatFollowUp.moves(followUp, after: last, in: model) else {
                // On or off: too much of it is undone.
                guard followUp == .tooMuch, turns[acted].canUndo else { return false }
                return follow(.putBack, i, after: acted)
            }
            finish(i, reply: ChatReply(reply: "", changes: changes), keywords: false)
            guard case .same = followUp else {
                // A run of steps remembers where it began.
                for c in turns[i].outcome.applied.indices {
                    let change = turns[i].outcome.applied[c]
                    if let origin = last.first(where: { $0.action == change.action && $0.track == change.track })?.steps?.origin {
                        turns[i].outcome.applied[c].steps?.origin = origin
                    }
                }
                return true
            }
        }
        return true
    }

    private func pick(_ steps: [Int], keep: Bool, of old: ChatPlan, from acted: Int, in i: Int) {
        guard let model else { return }
        if keep {
            turns[acted].plan?.skipped = Set(old.moves.indices.filter { !steps.contains($0) }.map { old.moves[$0].id })
            doPlan(turns[acted].id)
            turns[i].reply = Self.summary(of: turns[acted].outcome)
            turns[i].state = .answered
            return
        }
        let gone = steps.map { old.moves[$0] }
        var plan = old
        let other = MoveBook.instead(of: gone, in: old, for: model, offered: offeredMoves, writes: suggestsRewrites, taste: taste)
        plan.moves.removeAll { gone.contains($0) }
        if let other { plan.moves = (plan.moves + [other]).filter { !$0.writes } + (plan.moves + [other]).filter(\.writes) }
        model.hearInTalk(nil)
        turns[acted].plan?.state = .declined
        let line = L("Left out: \(gone.map(\.title).joined(separator: ", ")).") + (other.map { " " + L("Another idea: \($0.title).") } ?? "")
        turns[i].said = [.says(.producer, line)]
        turns[i].reply = line
        turns[i].plan = plan.moves.isEmpty ? nil : plan
        turns[i].state = .answered
    }

    /// Why a plan was offered, or a change made: from what was heard and asked, never made up.
    private func explain(_ turn: Turn, in i: Int) {
        if let plan = turn.plan, plan.state == .offered || turn.outcome.made.isEmpty == false {
            var lines: [String] = [], heard: [ChatBlock] = []
            for move in plan.moves {
                if let fact = move.fact, !heard.contains(ChatAnswers.line(fact)) { heard.append(ChatAnswers.line(fact)) }
                if move.isLiked { lines.append(L("\(move.title): you tend to keep this.")) }
                else if let theme = plan.themes.first(where: move.themes.contains) { lines.append(L("\(move.title): it fits “\(theme.title)”.")) }
                else if move.fact == nil { lines.append(L("\(move.title): a small change that is easy to take back.")) }
            }
            turns[i].said = (lines.isEmpty ? [] : [.says(.producer, lines.joined(separator: "\n"))]) + heard
            turns[i].reply = ChatAnswers.Answer(blocks: turns[i].said).spoken
        } else {
            let steps = Self.steps(turn.outcome.realChanges)
            turns[i].reply = turn.message.isEmpty || steps.isEmpty ? Self.summary(of: turn.outcome) : L("You asked for “\(turn.message)”. That is why: \(steps).")
        }
        turns[i].state = .answered
    }

    /// "Drums volume 80 → 60, Tempo 72 BPM → 80 BPM".
    static func steps(_ changes: [AppliedChange]) -> String {
        changes.map { c in
            guard let after = c.after else { return c.label }
            return c.label + " " + (c.before.map { "\($0) → " } ?? "") + after
        }.joined(separator: ", ")
    }

    /// Everything this chat changed that still stands, each knob once: where it was, where it is.
    private var changesSoFar: String {
        var out: [AppliedChange] = []
        for change in turns.filter({ !$0.isUndone }).flatMap(\.outcome.realChanges) {
            if change.kind != .writing, let i = out.firstIndex(where: { $0.label == change.label }) { out[i].after = change.after } else { out.append(change) }
        }
        return Self.steps(out.filter { $0.before == nil || $0.before != $0.after })
    }

    static func offlineReply(to message: String) -> ChatReply {
        guard let changes = OfflineChat.changes(from: message) else {
            return ChatReply(reply: L("Couldn’t match that. Try one of these:"))
        }
        return ChatReply(reply: "", changes: changes)
    }

    private func finish(_ i: Int, reply: ChatReply, keywords: Bool) {
        guard let model else { return }
        // "Undo" goes first, so anything else in the same message is made on the song as it was.
        let wantsUndo = reply.changes.contains { $0.action == .undo }
        let undid = wantsUndo && undoLastTurn(before: i)
        let before = model.chatRestorePoint
        let outcome = model.hearTalkChange { ChatApplier.apply(reply.changes.filter { $0.action != .undo }, to: model) }
        var turn = turns[i]
        turn.usedKeywords = keywords
        // The second half of a message joins the first: one card, one Undo.
        let isFirst = turn.outcome.applied.isEmpty
        turn.outcome = isFirst ? outcome : turn.outcome.joined(by: outcome)
        turn.tookBack = undid
        turn.question = reply.question
        turn.choices = reply.choices
        if turn.restorePoint == nil { turn.restorePoint = outcome.made.isEmpty ? nil : before }
        turn.suggestions = reply.suggestions.isEmpty && reply.changes.isEmpty && reply.question == nil
            ? starterSuggestions : Array(reply.suggestions.prefix(3))
        turn.state = .answered
        turn.waiting = nil

        let changesLeft = reply.changes.contains { $0.action != .undo }
        if wantsUndo, !changesLeft {
            turn.reply = undid ? L("Took back the last change.") : L("Nothing to take back.")
        } else if !changesLeft {
            turn.reply = reply.reply.isEmpty ? L("Couldn’t match that. Try one of these:") : reply.reply
        } else {
            // Written from what really happened: the model's own words can name a change it
            // didn't make (a rewrite read back as "Softened the bass").
            turn.reply = (undid ? L("Took back the last change.") + " " : "") + Self.summary(of: turn.outcome)
        }
        if outcome.made.contains(where: { $0.asked != nil }) { turn.madeVersion = model.project.currentVersionID }
        model.markTalkChange(outcome)
        if turn.suggestions.isEmpty, outcome.confirmation == nil, !outcome.applied.isEmpty, model.mixBlocker == nil, let song = model.project.currentSnapshot {
            turn.offered = MoveBook.next(after: turn.outcome.realChanges, for: model, offered: offeredMoves, taste: taste)
            turn.suggestions = [MoveBook.sameFor(turn.outcome.realChanges, before: turns[..<i].suffix(2).flatMap(\.outcome.realChanges), in: song)].compactMap { $0 } + turn.offered.map(\.title)
        }
        turns[i] = turn
        learn(from: i)
    }

    /// A plain line from what really happened, when the model's own words can't be used.
    static func summary(of outcome: ChatOutcome) -> String {
        let made = outcome.made
        if made.isEmpty {
            if let why = outcome.applied.first?.after { return L("Nothing changed: \(why).") }
            return outcome.confirmation == nil ? L("Nothing changed.") : ""
        }
        var line = L("Changed: \(made.map(\.label).joined(separator: ", ")).")
        if outcome.heardInNextTake { line += " " + L("Heard in the next take.") }
        return line
    }

    /// The last few turns for the model: what was asked and what changed.
    private func earlier() -> [String] {
        turns.dropLast().filter { !$0.isRestored && !$0.isPrivate && !$0.message.isEmpty }.suffix(3).map { turn in
            let changes = turn.outcome.made.map { "\($0.label) \($0.after ?? "")" }.joined(separator: ", ")
            return "They said \"\(turn.message)\"; " + (changes.isEmpty ? "nothing changed." : "changed \(changes)\(turn.isUndone ? ", then undone." : ".")")
        }
    }

    // MARK: Band Meeting

    /// False when there is nothing to hold one about: the usual plan answers then.
    private func startMeeting(_ i: Int) -> Bool {
        guard let model, let song = model.project.currentSnapshot, model.mixBlocker == nil, !model.isGenerating else { return false }
        let stops = BandMeeting(SongEars(song, key: model.displayedKey, tempo: model.displayedTempo)).stops
        guard !stops.isEmpty else { return false }
        let id = turns[i].id
        turns[i].said = [.says(.producer, L("Band meeting. Everyone listens, whoever has something says it."))]
        turns[i].reply = ChatAnswers.Answer(blocks: turns[i].said).spoken
        turns[i].state = .answered
        meeting = id
        meetingTask = Task { [weak self] in await self?.hold(stops, in: id) }
        return true
    }

    private func hold(_ stops: [BandMeeting.Stop], in id: Turn.ID) async {
        guard let model else { return }
        let (home, wasLooping) = (model.position, model.isLoopEnabled)
        model.isLoopEnabled = false
        // Also when it is ended by hand.
        defer { model.isLoopEnabled = wasLooping }
        /// False once the meeting is over: ended, or the person paused the song.
        func wait(_ seconds: Double) async -> Bool {
            var left = seconds * meetingPace
            while left > 0 {
                try? await Task.sleep(for: .seconds(min(left, 0.2)))
                left -= 0.2
                if Task.isCancelled || !model.isPlaying { return false }
            }
            return !Task.isCancelled && meeting == id
        }
        for stop in stops {
            model.hearInTalk(nil)
            model.spotlight = nil
            model.seek(to: max(stop.at - BandMeeting.lead, 0))
            if !model.isPlaying { model.play() }
            guard await wait(min(stop.at, BandMeeting.lead)) else { break }
            guard let song = model.project.currentSnapshot, let i = turns.firstIndex(where: { $0.id == id }) else { break }
            model.spotlight = stop.track
            model.hearInTalk(BandMeeting.mix(song, front: stop.track))
            turns[i].said.append(ChatAnswers.line(stop.fact, by: stop.track))
            guard await wait(BandMeeting.stay) else { break }
        }
        guard meeting == id else { return }   // ended by hand: `endMeeting` has tidied up
        let wasPlaying = model.isPlaying
        endMeeting()
        if wasPlaying { model.pause(); model.seek(to: home) }
    }

    /// Ends the meeting, early or at its end: what was said stays, and the plan follows.
    func endMeeting() {
        guard let id = meeting else { return }
        meeting = nil
        meetingTask?.cancel()
        model?.spotlight = nil
        model?.hearInTalk(nil)
        defer { save() }
        guard let model, let i = turns.firstIndex(where: { $0.id == id }),
              let plan = MoveBook.propose([], for: model, offered: offeredMoves, writes: suggestsRewrites, taste: taste).plan else { return }
        turns[i].said.append(.says(.producer, L("That is what the band hears. Here is what could change.")))
        turns[i].plan = plan
    }

    // MARK: Plans

    private func plan(_ i: Int, for wish: String) async {
        guard let model else { return }
        var themes = ChatTheme.named(in: wish)
        if themes.isEmpty, let responder, modelReady(), let theme = await responder.theme(of: wish) { themes = [theme] }
        if MoveBook.isFeeling(wish), let ways = MoveBook.ways(to: wish, themes, for: model, offered: offeredMoves, taste: taste) {
            turns[i].reply = L("Three ways to get there. Switch while the song plays.")
            turns[i].said = [.says(.producer, turns[i].reply)]
            turns[i].plan = ways
            turns[i].state = .answered
            return
        }
        offerPlan(i, for: themes)
    }

    private func offerPlan(_ i: Int, for themes: [ChatTheme]) {
        guard let model else { return }
        let proposal = MoveBook.propose(themes, for: model, offered: offeredMoves, writes: suggestsRewrites, taste: taste)
        turns[i].said = proposal.said
        turns[i].reply = ChatAnswers.Answer(blocks: proposal.said).spoken
        turns[i].plan = proposal.plan
        turns[i].state = .answered
    }

    func toggle(_ move: ChatMove.ID, in id: Turn.ID) {
        guard let i = turns.firstIndex(where: { $0.id == id }), var plan = turns[i].plan, plan.state == .offered else { return }
        if plan.skipped.remove(move) == nil { plan.skipped.insert(move) }
        turns[i].plan = plan
        // Heard with the new choice, while it is being heard.
        if let model, model.talkMix != nil, let song = model.displayedSnapshot { model.hearInTalk(MoveBook.mix(after: plan.chosen, of: song)) }
    }

    /// Plays the song one of the three ways, or as it is; nothing is changed.
    func hear(_ way: ChatWay?, in id: Turn.ID) {
        guard let model, let song = model.displayedSnapshot, let i = turns.firstIndex(where: { $0.id == id }), let plan = turns[i].plan,
              plan.state == .offered, !plan.ways.isEmpty else { return }
        turns[i].plan?.way = way
        let own = MixState(song)
        model.listen(toMix: way.map { MoveBook.mix(after: plan.changes($0), of: song) } ?? own, own: own)
    }

    /// Does the ticked moves, or the way being heard, as one change with one Undo.
    func doPlan(_ id: Turn.ID) {
        guard let model, let i = turns.firstIndex(where: { $0.id == id }), let plan = turns[i].plan, plan.state == .offered,
              !plan.changes.isEmpty else { return }
        model.hearInTalk(nil)
        let before = model.chatRestorePoint
        // Ticking the steps and tapping is the go-ahead, so nothing asks again.
        let outcome = model.hearTalkChange { ChatApplier.apply(plan.changes, to: model, confirmed: true) }
        turns[i].plan?.state = .done
        turns[i].outcome = outcome
        turns[i].restorePoint = outcome.made.isEmpty ? nil : before
        learn(from: i)
        save()
    }

    func declinePlan(_ id: Turn.ID) {
        guard let i = turns.firstIndex(where: { $0.id == id }), turns[i].plan?.state == .offered else { return }
        model?.hearInTalk(nil)
        turns[i].plan?.state = .declined
        turns[i].declined = true
    }

    // MARK: Less and more

    /// The newest card's Less and More: the same change made smaller or bigger, still one change.
    func adjust(_ id: Turn.ID, _ nudge: ChatNudge) {
        guard let model, let i = turns.firstIndex(where: { $0.id == id }), i == turns.count - 1 else { return }
        let steps = steps(nudge, of: turns[i])
        guard !steps.isEmpty else { return }
        model.hearInTalk(nil)
        for k in steps {
            var change = turns[i].outcome.applied[k]
            if let amount = change.amount(after: nudge) {
                guard let old = turns[i].restorePoint?.currentSnapshot, ChatApplier.remake(&change, amount, from: old, in: model) else { continue }
                turns[i].madeVersion = model.project.currentVersionID
            } else {
                guard let now = ChatApplier.value(of: change.action, on: change.track, in: model), let new = change.value(after: nudge, now: now) else { continue }
                let done = model.hearTalkChange { ChatApplier.apply([change.action.set(change.track, to: new)], to: model) }
                guard let made = done.made.first else { continue }
                change.after = made.after
                change.steps?.to = made.steps?.to ?? new
            }
            turns[i].outcome.applied[k] = change
        }
        turns[i].reply = Self.summary(of: turns[i].outcome)
        model.markTalkChange(turns[i].outcome)
        save()
    }

    // MARK: Confirming

    /// The big changes a turn asked about: done now.
    func confirm(_ id: Turn.ID) {
        guard let model, let i = turns.firstIndex(where: { $0.id == id }), let waiting = turns[i].outcome.confirmation else { return }
        let before = model.chatRestorePoint
        let done = ChatApplier.apply(waiting.changes, to: model, confirmed: true)
        turns[i].outcome.confirmation = nil
        turns[i].outcome.applied += done.applied
        turns[i].outcome.rewrites.formUnion(done.rewrites)
        turns[i].outcome.startedTake = turns[i].outcome.startedTake || done.startedTake
        if turns[i].restorePoint == nil, !done.made.isEmpty { turns[i].restorePoint = before }
        learn(from: i)
        save()
    }

    func notNow(_ id: Turn.ID) {
        guard let i = turns.firstIndex(where: { $0.id == id }) else { return }
        turns[i].outcome.confirmation = nil
        turns[i].declined = true
    }

    /// Writes a new take, for settings that are heard only in one.
    func writeNewTake() { model?.askedInTalk { model?.generate() } }

    // MARK: Undo

    /// Takes a turn back, and every turn after it (they were made on top of it).
    func undo(_ id: Turn.ID) {
        guard let model, let i = turns.firstIndex(where: { $0.id == id }), turns[i].canUndo, let point = turns[i].restorePoint else { return }
        var rewrites: Set<TrackID> = []
        var takes = false
        for j in i..<turns.count where !turns[j].isUndone {
            rewrites.formUnion(turns[j].outcome.rewrites)
            takes = takes || turns[j].outcome.startedTake
            guard turns[j].restorePoint != nil else { continue }
            turns[j].isUndone = true
            // Only the one that was taken back, not those that went with it.
            if j == i { taste.tookBack(turns[j].learned) }
        }
        model.dequeueRewrites(of: rewrites)
        if let writing = model.rewritingTrack, rewrites.contains(writing) { model.cancelGenerate() }
        else if takes, model.isGenerating || model.isQueued { model.cancelGenerate() }
        model.restore(chatPoint: point)
        model.markTalkChange(nil)
        save()
    }

    @discardableResult
    private func undoLastTurn(before index: Int) -> Bool {
        guard let last = turns[..<index].last(where: \.canUndo) else { return false }
        undo(last.id)
        return true
    }
}
