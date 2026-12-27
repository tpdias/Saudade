import XCTest
@testable import LofiBossa

/// Which bubbles an answer in Talk is made of, and their order.
@MainActor
final class ChatBlockTests: XCTestCase {
    private func turn(_ kinds: [AppliedChange.Kind] = [], edit: (inout SongChat.Turn) -> Void = { _ in }) -> SongChat.Turn {
        var t = SongChat.Turn(message: "x")
        t.state = .answered
        t.reply = "Words"
        t.outcome.applied = kinds.map { AppliedChange(action: .tempo, kind: $0, label: "Tempo", after: "80 BPM") }
        edit(&t)
        return t
    }

    func testNothingIsShownUntilThereIsAnAnswer() {
        XCTAssertEqual(turn { $0.state = .thinking }.blocks, [])
        XCTAssertEqual(turn { $0.state = .failed("No") }.blocks, [])
    }

    func testWordsAloneThenWhatToTry() {
        XCTAssertEqual(turn { $0.suggestions = ["Add rain"] }.blocks, [.says(.producer, "Words"), .suggestions(["Add rain"])])
        XCTAssertEqual(turn { $0.reply = "" }.blocks, [])
    }

    func testACardStandsInForTheWords() {
        XCTAssertEqual(turn([.skipped]).blocks, [.changes])
        let asks = turn { $0.outcome.confirmation = ChatConfirmation(question: "Sure?", button: "Yes", changes: []) }
        XCTAssertEqual(asks.blocks, [.changes])
    }

    func testASettingOffersANewTakeUntilItIsUndone() {
        XCTAssertEqual(turn([.setting]).blocks, [.changes, .nextTakeNote, .newTake])
        XCTAssertEqual(turn([.setting]) { $0.isUndone = true }.blocks, [.changes])
        // Not while the turn still asks about something bigger.
        let asks = turn([.setting]) { $0.outcome.confirmation = ChatConfirmation(question: "Sure?", button: "Yes", changes: []) }
        XCTAssertEqual(asks.blocks, [.changes, .nextTakeNote])
    }

    func testAQuestionComesBeforeTheNewTakeAndReplacesSuggestions() {
        let asks = turn([.setting]) { $0.question = "Which?"; $0.choices = ["Piano"]; $0.suggestions = ["Add rain"] }
        XCTAssertEqual(asks.blocks, [.changes, .nextTakeNote, .question("Which?", choices: ["Piano"]), .newTake])
    }
}
