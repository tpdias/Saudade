import XCTest
import CoreGraphics
import ImageIO
@testable import LofiBossa

/// "Start from a picture or words": the blender's rules, the keyword fallback, the fallbacks when
/// the model can't help, and (where Apple Intelligence is on) the real model.
@MainActor
final class InspireTests: XCTestCase {
    private func blend(photo: SongIdea?, words: SongIdea?, share: Double = 0.5) -> BlendedIdea? {
        var rng = Tidy.SeededRandom(seed: 1)
        return IdeaBlender.blend(photo: photo, words: words, photoShare: share, length: 60, using: &rng)
    }

    private let beachPhoto = SongIdea(style: .bossa, nearestMood: "Beach sunset", energy: .calm, brightness: .bright,
                                      density: .sparse, noteFeel: .long, texture: .clean, place: .ocean,
                                      title: "Pier Glow", why: "Warm light over slow waves.", confidence: .high)
    private let rainyWords = SongIdea(style: .lofi, nearestMood: "Rainy study", energy: .calm, brightness: .dark,
                                      density: .sparse, noteFeel: .long, texture: .dusty, place: .rain,
                                      title: "Wet Margins", why: "Rain and study.", explicit: [.style, .place],
                                      confidence: .high)

    // MARK: Blender

    func testNothingGivenIsNoIdea() {
        XCTAssertNil(blend(photo: nil, words: nil))
    }

    func testOneInputDecidesEverything() throws {
        let idea = try XCTUnwrap(blend(photo: beachPhoto, words: nil, share: 0))   // the slider doesn't matter alone
        XCTAssertEqual(idea.draft.style, .bossa)
        XCTAssertEqual(idea.mood.name, "Beach sunset")
        XCTAssertEqual(idea.draft.background.ambience, .ocean)
        XCTAssertEqual(idea.draft.key, "F major")          // the mood's key, already major
        XCTAssertEqual(idea.title, "Pier Glow")
        XCTAssertEqual(idea.draft.name, "Pier Glow")
        XCTAssertTrue(idea.decided.values.allSatisfy { $0 == .photo })
        XCTAssertEqual(idea.draft.length, 60)
        XCTAssertEqual(idea.draft.effects?.background, idea.draft.background)
    }

    func testWordsStatedOutrightWinOverThePicture() throws {
        // The slider leans all the way to the picture, but the words asked for lo-fi and rain.
        let idea = try XCTUnwrap(blend(photo: beachPhoto, words: rainyWords, share: 1))
        XCTAssertEqual(idea.draft.style, .lofi)
        XCTAssertEqual(idea.draft.background.ambience, .rain)
        XCTAssertEqual(idea.decided[.style], .words)
        XCTAssertEqual(idea.decided[.place], .words)
        XCTAssertEqual(Set(idea.overridden), [.style, .place])
        XCTAssertEqual(idea.mood.style, .lofi, "the mood to start from is one of the chosen style")
        // Not stated outright: the picture's brightness wins at share 1.
        XCTAssertEqual(idea.decided[.brightness], .photo)
        XCTAssertEqual(idea.draft.key.map { $0.hasSuffix("major") }, true)
    }

    func testTheSliderWeighsWhatWasNotStated() throws {
        var photo = beachPhoto
        photo.energy = .lively
        var words = rainyWords
        words.explicit = []
        words.energy = .veryCalm
        let towardPicture = try XCTUnwrap(blend(photo: photo, words: words, share: 0.9))
        let towardWords = try XCTUnwrap(blend(photo: photo, words: words, share: 0.1))
        XCTAssertGreaterThan(towardPicture.draft.busyness, towardWords.draft.busyness)
        XCTAssertEqual(towardPicture.draft.style, .bossa)
        XCTAssertEqual(towardWords.draft.style, .lofi)
    }

    func testConfidenceWeighsIn() throws {
        var photo = beachPhoto
        photo.confidence = .low
        var words = rainyWords
        words.explicit = []
        words.confidence = .high
        // Even weights on the slider, but the words are surer: their style wins.
        let idea = try XCTUnwrap(blend(photo: photo, words: words, share: 0.5))
        XCTAssertEqual(idea.draft.style, .lofi)
    }

    func testATieGoesToTheWords() throws {
        var words = rainyWords
        words.explicit = []
        let idea = try XCTUnwrap(blend(photo: beachPhoto, words: words, share: 0.5))
        XCTAssertEqual(idea.decided[.style], .words)
        XCTAssertEqual(idea.draft.style, .lofi)
    }

    func testEitherStyleLeavesItToTheMood() throws {
        let idea = try XCTUnwrap(blend(photo: SongIdea(style: .either, nearestMood: "Morning coffee"), words: nil))
        XCTAssertEqual(idea.draft.style, .bossa)
        XCTAssertEqual(idea.mood.name, "Morning coffee")
    }

    func testValuesStayInRange() throws {
        for energy in IdeaEnergy.allCases {
            for style in [IdeaStyle.lofi, .bossa] {
                let idea = try XCTUnwrap(blend(photo: SongIdea(style: style, energy: energy, density: .full), words: nil))
                XCTAssertTrue(Project.tempoRange.contains(idea.draft.tempo ?? 0))
                for value in [idea.draft.busyness, idea.draft.dynamics, idea.draft.groove, idea.draft.noteLength,
                              idea.effects.warmth, idea.effects.vinyl, idea.effects.tape, idea.effects.wobble, idea.effects.pump] {
                    XCTAssertTrue((0...1).contains(value), "\(value)")
                }
            }
        }
    }

    func testLivelierIsFasterAndBusier() throws {
        let calm = try XCTUnwrap(blend(photo: SongIdea(style: .lofi, energy: .veryCalm), words: nil))
        let lively = try XCTUnwrap(blend(photo: SongIdea(style: .lofi, energy: .lively), words: nil))
        XCTAssertLessThan(calm.draft.tempo ?? 0, lively.draft.tempo ?? 0)
        XCTAssertLessThan(calm.draft.busyness, lively.draft.busyness)
        XCTAssertEqual(calm.effects.pump, 0)
    }

    func testDarkOrBrightMovesToTheRelativeKey() {
        XCTAssertEqual(IdeaBlender.relative("A minor", mode: "major"), "C major")
        XCTAssertEqual(IdeaBlender.relative("C major", mode: "minor"), "A minor")
        XCTAssertEqual(IdeaBlender.relative("F major", mode: "minor"), "D minor")
        XCTAssertEqual(IdeaBlender.relative("E minor", mode: "minor"), "E minor")
        XCTAssertEqual(IdeaBlender.relative("weird", mode: "major"), "weird")
    }

    func testABadOrTakenTitleIsReplaced() {
        var rng = Tidy.SeededRandom(seed: 3)
        let mood = ScenePreset.all[0]
        XCTAssertEqual(IdeaBlender.title(["Lo-Fi Song In A Minor", "Wet Margins"], mood: mood, avoiding: [], using: &rng),
                       "Wet Margins")
        let fallback = IdeaBlender.title(["Wet Margins"], mood: mood, avoiding: ["wet margins"], using: &rng)
        XCTAssertNotEqual(fallback.lowercased(), "wet margins")
        XCTAssertFalse(fallback.isEmpty)
    }

    func testCleanIdeaIsLessWornThanATape() throws {
        let clean = try XCTUnwrap(blend(photo: SongIdea(style: .lofi, texture: .clean), words: nil))
        let worn = try XCTUnwrap(blend(photo: SongIdea(style: .lofi, texture: .wornTape), words: nil))
        XCTAssertLessThan(clean.effects.vinyl, worn.effects.vinyl)
        XCTAssertLessThan(clean.effects.tape, worn.effects.tape)
        XCTAssertLessThan(clean.effects.wobble, worn.effects.wobble)
    }

    // MARK: Offline keywords

    func testKeywordsInEveryLanguage() {
        let cases: [(String, IdeaPlace, IdeaStyle)] = [
            ("rainy lo-fi for studying", .rain, .lofi),
            ("Regen und Lo-Fi zum Lernen", .rain, .lofi),
            ("bossa en la playa al atardecer", .ocean, .bossa),
            ("bossa nova sous la pluie", .rain, .bossa),
            ("bossa nova in spiaggia", .ocean, .bossa),
            ("bossa nova na praia, pôr do sol", .ocean, .bossa),
            ("下雨天的低保真", .rain, .lofi),
        ]
        for (text, place, style) in cases {
            let idea = OfflineIdeas.idea(from: text)
            XCTAssertEqual(idea?.place, place, text)
            XCTAssertEqual(idea?.style, style, text)
            XCTAssertEqual(idea?.explicit.contains(.style), true, text)
        }
    }

    func testKeywordsFindScenes() {
        XCTAssertEqual(OfflineIdeas.idea(from: "a coffee in the morning")?.nearestMood, "Morning coffee")
        XCTAssertEqual(OfflineIdeas.idea(from: "neon highway at 3am")?.nearestMood, "Late night drive")
        XCTAssertEqual(OfflineIdeas.idea(from: "by the fireplace in winter")?.nearestMood, "Cozy fireplace")
        XCTAssertEqual(OfflineIdeas.idea(from: "no rain please, just lo-fi")?.place, IdeaPlace.none)
    }

    func testOnlyWhatTheWordsNameCountsAsOutright() {
        var idea = rainyWords
        idea.explicit = Set(IdeaField.allCases)   // what the model tends to answer
        let grounded = DescriptionInterpreter.grounded(idea, in: "rainy lo-fi for studying")
        XCTAssertEqual(grounded.explicit, [.style, .place])
        XCTAssertEqual(DescriptionInterpreter.grounded(idea, in: "something nice").explicit, [])
    }

    func testNothingRecognizedIsNoIdea() {
        XCTAssertNil(OfflineIdeas.idea(from: "🙂🙂🙂"))
        XCTAssertNil(OfflineIdeas.idea(from: "   "))
        XCTAssertNil(OfflineIdeas.idea(from: "xqzv plorb"))
    }

    func testPhotoLabelsAndLight() {
        let beach = OfflineIdeas.idea(fromLabels: ["beach", "sky", "sunset"], brightness: 0.7, warmth: 0.8)
        XCTAssertEqual(beach?.place, .ocean)
        XCTAssertEqual(beach?.brightness, .bright)
        XCTAssertTrue(beach?.explicit.isEmpty ?? false, "a picture states nothing outright")
        let dark = OfflineIdeas.idea(fromLabels: ["road"], brightness: 0.1, warmth: 0.3)
        XCTAssertEqual(dark?.nearestMood, "Late night drive")
        XCTAssertNil(OfflineIdeas.idea(fromLabels: [], brightness: 0.5, warmth: 0.5))
    }

    // MARK: Fallbacks

    private struct Fails: SongIdeaInterpreting {
        let problem: InterpretProblem
        func idea(temperature: Double) async throws -> SongIdea { throw problem }
    }

    private struct Answers: SongIdeaInterpreting {
        let answer: SongIdea
        func idea(temperature: Double) async throws -> SongIdea { answer }
    }

    private func picture() -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0.6, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    func testUnavailableModelFallsBackToKeywords() async {
        let model = InspireModel()
        model.makeWordsReader = { _ in Fails(problem: .modelUnavailable) }
        let reading = await model.readWords("rainy lo-fi", temperature: 0.4)
        XCTAssertEqual(reading.idea?.place, .rain)
        XCTAssertNotNil(reading.note)
    }

    func testDeclinedWordsAreLeftOut() async {
        let model = InspireModel()
        model.makeWordsReader = { _ in Fails(problem: .declined) }
        let reading = await model.readWords("rainy lo-fi", temperature: 0.4)
        XCTAssertNil(reading.idea)
        XCTAssertNotNil(reading.note)
    }

    func testEveryOtherProblemFallsBackToKeywords() async {
        for problem in [InterpretProblem.unsupportedLanguage, .tooSlow, .unreadable, .failed] {
            let model = InspireModel()
            model.makeWordsReader = { _ in Fails(problem: problem) }
            let reading = await model.readWords("beach sunset bossa", temperature: 0.4)
            XCTAssertEqual(reading.idea?.style, .bossa, "\(problem)")
        }
    }

    func testAPictureTheModelCantReadUsesWhatVisionSees() async {
        let model = InspireModel()
        model.makePhotoReader = { _ in Fails(problem: .failed) }
        model.readFacts = { _ in PhotoFacts(labels: ["beach", "sea"], brightness: 0.7, warmth: 0.8) }
        let reading = await model.readPicture(picture(), temperature: 0.4)
        XCTAssertEqual(reading.idea?.place, .ocean)
    }

    func testADeclinedPictureWithWordsStillMakesAnIdea() async throws {
        let model = InspireModel()
        model.makePhotoReader = { _ in Fails(problem: .declined) }
        model.makeWordsReader = { _ in Answers(answer: self.rainyWords) }
        model.text = "rainy lo-fi"
        XCTAssertTrue(model.setPicture(try XCTUnwrap(pngData(picture()))))
        await model.readNow(length: 60, avoidingTitles: [])
        let idea = try XCTUnwrap(model.idea)
        XCTAssertEqual(idea.draft.style, .lofi)
        XCTAssertTrue(idea.decided.values.allSatisfy { $0 == .words })
        XCTAssertEqual(model.notes.count, 1)
    }

    func testBothDeclinedFails() async {
        let model = InspireModel()
        model.makeWordsReader = { _ in Fails(problem: .declined) }
        model.text = "something"
        await model.readNow(length: 60, avoidingTitles: [])
        guard case .failed = model.state else { return XCTFail("\(model.state)") }
    }

    func testOfflineOnlyNeverAsksTheModel() async throws {
        let model = InspireModel()
        model.offlineOnly = true
        model.makeWordsReader = { _ in XCTFail("asked the model"); return Fails(problem: .failed) }
        model.text = "cozy fireplace, snow"
        await model.readNow(length: 60, avoidingTitles: [])
        XCTAssertEqual(try XCTUnwrap(model.idea).mood.name, "Cozy fireplace")
    }

    func testAFileThatIsntAPictureIsRefused() {
        let model = InspireModel()
        XCTAssertFalse(model.setPicture(Data("not a picture".utf8)))
        XCTAssertFalse(model.hasPicture)
        XCTAssertFalse(model.canRead)
    }

    func testAPictureIsKeptSmallAndUpright() throws {
        let big = CGContext(data: nil, width: 3000, height: 1000, bitsPerComponent: 8, bytesPerRow: 12000,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let data = try XCTUnwrap(pngData(try XCTUnwrap(big.makeImage())))
        let image = try XCTUnwrap(PhotoInterpreter.image(from: data))
        XCTAssertEqual(max(image.width, image.height), 768)
    }

    // MARK: Projects

    func testThePictureAndMixGoWithTheNewSong() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lfb-inspire-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(root: folder)
        var draft = try XCTUnwrap(blend(photo: beachPhoto, words: nil)).draft
        draft.picture = try XCTUnwrap(pngData(picture()))
        let project = store.create(from: draft)
        XCTAssertNotNil(project.sleeveImage)
        XCTAssertNil(project.coverImage, "one picture: no photo behind the band")
        XCTAssertEqual(project.startingEffects, draft.effects)
        XCTAssertEqual(project.name, "Pier Glow")
    }

    func testAMoodsMixGoesWithTheNewSong() {
        var draft = ProjectDraft()
        draft.apply(ScenePreset.all[0])
        XCTAssertEqual(draft.effects, ScenePreset.all[0].effects)
    }

    // MARK: The real model (only where Apple Intelligence is on)

    func testTheRealModelReadsWordsAndAPicture() async throws {
        try XCTSkipUnless(SongIdeaModel.isAvailable, "Apple Intelligence isn't available here")
        let words = try await DescriptionInterpreter(text: "rainy lo-fi for studying late at night").idea(temperature: 0.3)
        keep("words: \(words)")
        XCTAssertNotEqual(words.style, .bossa)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets.xcassets/Covers/mood-beach-sunset-1.imageset/mood-beach-sunset-1.jpg")
        let image = try XCTUnwrap(PhotoInterpreter.image(from: try Data(contentsOf: url)))
        let photo = try await PhotoInterpreter(image: image).idea(temperature: 0.3)
        keep("picture (sees: \(SongIdeaModel.canSee)): \(photo)")
        let idea = try XCTUnwrap(blend(photo: photo, words: words))
        keep("blend: \(idea.title), \(idea.draft.style), \(idea.draft.tempo ?? 0), \(idea.draft.key ?? ""), \(idea.draft.background.ambience), why: \(idea.why)")
    }
}

extension XCTestCase {
    /// Kept in the result bundle even when the test passes (the live model's answers).
    func keep(_ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private func pngData(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
}
