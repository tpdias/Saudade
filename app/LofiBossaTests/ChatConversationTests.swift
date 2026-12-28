import XCTest
@testable import LofiBossa

/// Whole conversations with Talk and the real on-device model: 66 messages in the app's seven
/// languages. At least 90% must do what was asked, and "put it back" and "too much" always.
/// Not in the Quick plan: it needs Apple Intelligence and takes about a minute.
@MainActor
final class ChatConversationTests: XCTestCase {
    private enum Want {
        case less(ChatAction, TrackID?), more(ChatAction, TrackID?)
        /// Halfway back, or all the way.
        case tooMuch, back
        /// A question first, nothing changed.
        case asks
        /// Told something, nothing changed.
        case answers
        /// Done to a part of the song.
        case part(ChatAction, TrackID?)
        case offers
    }
    private typealias Step = (say: String, want: Want)

    private let conversations: [(name: String, steps: [Step])] = [
        ("en, follow-ups", [("make the drums softer", .less(.volume, .drums)), ("a bit more", .less(.volume, .drums)), ("no, too much", .tooMuch), ("do the same to the bass", .less(.volume, .bass)), ("put it back", .back)]),
        ("en, places", [("make the ending calmer", .part(.volume, nil)), ("mute the guitar in the first half", .part(.mute, .guitar)), ("the part at 0:20 is too busy", .asks), ("more reverb at the end", .asks), ("put it back", .back)]),
        ("en, limits", [("add a saxophone", .answers), ("can you add vocals?", .answers), ("how do I export this?", .answers), ("add a drum fill before the chorus", .answers), ("is this song good?", .answers), ("bass", .asks)]),
        ("en, wishes", [("make it feel like a rainy night in Lisbon", .offers), ("something is missing", .offers), ("give it a dreamy feeling", .offers), ("what key is this in?", .answers), ("louder guitar and add rain", .more(.volume, .guitar)), ("I had a rough day", .answers), ("turn the vinyl down", .less(.vinyl, nil))]),
        ("en, halves", [("softer drums and make the guitar sound far away", .less(.volume, .drums)), ("add rain, and give the piano a dreamier sound", .more(.reverb, .piano)), ("softer drums and bass", .less(.volume, .bass))]),
        ("de", [("Schlagzeug leiser", .less(.volume, .drums)), ("noch etwas mehr", .less(.volume, .drums)), ("zu viel", .tooMuch), ("wie vorher", .back), ("am Ende ruhiger", .part(.volume, nil)), ("füg ein Saxophon hinzu", .answers)]),
        ("es", [("batería más suave", .less(.volume, .drums)), ("un poco más", .less(.volume, .drums)), ("demasiado", .tooMuch), ("como estaba", .back), ("el final más tranquilo", .part(.volume, nil)), ("añade una trompeta", .answers)]),
        ("fr", [("batterie plus douce", .less(.volume, .drums)), ("encore un peu", .less(.volume, .drums)), ("c'est trop", .tooMuch), ("comme avant", .back), ("la fin plus calme", .part(.volume, nil)), ("ajoute un violon", .answers)]),
        ("it", [("batteria più piano", .less(.volume, .drums)), ("ancora un po'", .less(.volume, .drums)), ("troppo", .tooMuch), ("come prima", .back), ("il finale più calmo", .part(.volume, nil)), ("aggiungi un flauto", .answers)]),
        ("pt-BR", [("bateria mais baixo", .less(.volume, .drums)), ("um pouco mais", .less(.volume, .drums)), ("demais", .tooMuch), ("como antes", .back), ("o final mais calmo", .part(.volume, nil)), ("põe um saxofone", .answers), ("tira o vinil", .less(.vinyl, nil)), ("como eu exporto?", .answers)]),
        ("zh-Hans", [("鼓小声一点", .less(.volume, .drums)), ("再多一点", .less(.volume, .drums)), ("太多了", .tooMuch), ("恢复原样", .back), ("结尾安静一点", .part(.volume, nil)), ("加一段萨克斯", .answers), ("怎么导出？", .answers), ("前半段吉他静音", .part(.mute, .guitar))]),
    ]

    private func isRight(_ turn: SongChat.Turn, _ want: Want) -> Bool {
        let made = turn.outcome.realChanges
        func moved(_ action: ChatAction, _ track: TrackID?, _ isRight: (Double) -> Bool) -> Bool {
            made.contains { c in c.asked == nil && c.action == action && c.track == track && c.steps.map { isRight($0.to - $0.from) } == true }
        }
        switch want {
        case .less(let action, let track): return moved(action, track) { $0 < 0 }
        case .more(let action, let track): return moved(action, track) { $0 > 0 }
        case .tooMuch: return moved(.volume, .drums) { $0 > 0 } || turn.tookBack
        case .back: return turn.tookBack
        case .asks: return made.isEmpty && turn.question != nil
        case .answers: return made.isEmpty && turn.question == nil && turn.outcome.confirmation == nil && !(turn.reply + turn.said.description).isEmpty
        case .part(let action, let track): return made.count == 1 && made[0].asked?.action == action && made[0].track == track
        case .offers: return made.isEmpty && turn.plan != nil
        }
    }

    func testConversations() async throws {
        try XCTSkipUnless(SongIdeaModel.unavailableReason == nil, "needs Apple Intelligence")
        var right = 0, all = 0, wrong: [String] = [], times: [(Duration, String)] = []
        for conversation in conversations {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-talk-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = ProjectStore(root: folder)
            var project = store.create(style: .lofi)
            let version = Version(number: 1, createdAt: .now, kind: .newTake(seed: 17), changedTracks: [], snapshot: try XCTUnwrap(DemoSongs.tutorialSong))
            project.versions = [version]
            project.currentVersionID = version.id
            store.update(project)
            let model = ProjectViewModel(project: project, store: store, generator: FakeGeneratorClient())
            defer { model.teardown() }
            let chat = SongChat(model: model, responder: ModelChatResponder(), taste: TalkTaste(defaults: nil))
            for step in conversation.steps {
                let clock = ContinuousClock.now
                await chat.send(step.say)
                times.append((clock.duration(to: .now), step.say))
                let turn = try XCTUnwrap(chat.turns.last)
                all += 1
                if isRight(turn, step.want) { right += 1; continue }
                wrong.append("\(conversation.name): “\(step.say)” → \(turn.question ?? turn.reply)")
                switch step.want {
                case .tooMuch, .back: XCTFail("must always work: \(wrong.last!)")
                default: break
                }
            }
        }
        let slow = times.filter { $0.0 > .milliseconds(200) }.sorted { $0.0 > $1.0 }
        print("TALK TIMES \(times.count - slow.count) at once; " + slow.map { "\($0.0.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))) \($0.1)" }.joined(separator: "; "))
        print("TALK CHECK \(right)/\(all)\n" + wrong.joined(separator: "\n"))
        XCTAssertGreaterThanOrEqual(Double(right) / Double(all), 0.9, wrong.joined(separator: "\n"))
    }
}
