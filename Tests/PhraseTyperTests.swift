import Testing
@testable import Murmur

@MainActor
final class FakeField: TypingTarget {
    var text: String
    var deletes = 0
    var shows: Int?
    var selection = ""

    init(_ text: String = "") {
        self.text = text
    }

    var textBefore: String { shows.map { String(text.suffix($0)) } ?? text }

    func type(_ typed: String) {
        selection = ""
        text += typed
    }

    func deleteBackward() {
        deletes += 1
        text.removeLast()
    }
}

@MainActor
struct PhraseTyperTests {
    @Test func typesOnlyWordsTwoGuessesAgreeOn() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("Deploy the next", final: false, in: field)
        #expect(field.text == "")
        typer.show("Deploy the Next.js app", final: false, in: field)
        #expect(field.text == "Deploy the")
        typer.show("Deploy the Next.js app to", final: false, in: field)
        #expect(field.text == "Deploy the Next.js app")
        typer.show("Deploy the Next.js app to Vercel.", final: true, in: field)
        #expect(field.text == "Deploy the Next.js app to Vercel.")
        #expect(field.deletes == 0)
    }

    @Test func keepsTypedWordsWhileLaterGuessesStillStartWithThem() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("run the", final: false, in: field)
        typer.show("run the tests", final: false, in: field)
        typer.show("run the test suite", final: false, in: field)
        #expect(field.text == "Run the")
        typer.show("run then", final: false, in: field)
        #expect(field.text == "Run")
    }

    @Test func spacesAndCapitalizesEachPhraseFromWhatIsBeforeIt() {
        let field = FakeField("Ship it.")
        var typer = PhraseTyper()
        typer.show("run the tests", final: true, in: field)
        typer.show("then merge", final: true, in: field)
        #expect(field.text == "Ship it. Run the tests then merge")
    }

    @Test func aPhraseThatCarriesOnTheSentenceTakesBackThePeriod() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("We need 280.", final: true, in: field)
        typer.show("units.", final: true, in: field)
        #expect(field.text == "We need 280 units.")
        typer.show("Thanks.", final: true, in: field)
        #expect(field.text == "We need 280 units. Thanks.")
    }

    @Test func aQuestionCutByAPauseKeepsItsQuestionMark() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Can you set the thermostat?", final: true, in: field)
        typer.show("to 72 degrees.", final: true, in: field)
        #expect(field.text == "Can you set the thermostat to 72 degrees?")
        typer.show("please check it.", final: true, in: field)
        #expect(field.text == "Can you set the thermostat to 72 degrees? Please check it.")
    }

    @Test func aCapitalizedContinuationCarriesAQuestionAcrossAPause() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Can you set the thermostat?", final: true, in: field)
        typer.show("To 72 degrees.", final: true, in: field)
        #expect(field.text == "Can you set the thermostat to 72 degrees?")
        typer.show("No, wait.", final: true, in: field)
        #expect(field.text == "Can you set the thermostat to 72 degrees? No, wait.")
    }

    @Test func aRejectedPartialContinuationRestoresThePreviousMark() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Can you set the thermostat?", final: true, in: field)
        typer.show("to 72 degrees", final: false, in: field)
        typer.show("to 72 degrees", final: false, in: field)
        #expect(field.text == "Can you set the thermostat to 72 degrees")
        typer.show("", final: true, in: field)
        #expect(field.text == "Can you set the thermostat?")
    }

    @Test func aQuestionFinishedInTheNextPhraseEndsWithAQuestionMark() {
        let field = FakeField("Hi.")
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Do you know if she'd like a ride", final: true, in: field)
        typer.show("home.", final: true, in: field)
        #expect(field.text == "Hi. Do you know if she'd like a ride home?")
    }

    @Test func aSpokenNewLineStartsACapitalizedLine() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Groceries", final: true, in: field)
        typer.show(SpokenText.format("New line."), final: true, in: field)
        typer.show("The eggs.", final: true, in: field)
        #expect(field.text == "Groceries\nThe eggs.")
    }

    @Test func aShortListLineLosesItsPeriodWhenTheNextPhraseStartsANewLine() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show(SpokenText.format("Groceries, new line eggs."), final: true, in: field)
        typer.show(SpokenText.format("New line milk."), final: true, in: field)
        #expect(field.text == "Groceries\nEggs\nMilk.")
    }

    @Test func aBulletSaidAfterAPauseOnANewLineStartsABulletedLine() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show(SpokenText.format("Tomorrow new line bullet call the vet new line."), final: true, in: field)
        typer.show("bullet pick up cat food.", final: true, in: field)
        #expect(field.text == "Tomorrow\n- Call the vet\n- Pick up cat food")
    }

    @Test func aPhraseCutMidSentenceDoesNotStartWithACapital() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("The animation is still", final: true, in: field)
        typer.show("A little bit finicky.", final: true, in: field)
        typer.show("Tell", final: true, in: field)
        typer.show("Sarah I said hi.", final: true, in: field)
        #expect(field.text == "The animation is still a little bit finicky. Tell Sarah I said hi.")
    }

    @Test func keepsTheUsersEditAndAddsTheWordsSpokenAfterIt() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("Hello word", final: true, in: field)
        typer.show("again", final: false, in: field)
        typer.show("again", final: false, in: field)
        field.text += "!"
        typer.show("again and", final: true, in: field)
        #expect(field.text == "Hello word again! And")
        typer.show("next", final: true, in: field)
        #expect(field.text == "Hello word again! And next")
    }

    @Test func aKeyPressMidPhraseTypesTheGuessThenAddsTheRestAfterIt() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("ship the", final: false, in: field)
        typer.show("ship the build", final: false, in: field)
        typer.flush(in: field, typingGuess: true)
        field.text += "!"
        #expect(field.text == "Ship the build!")
        typer.show("ship the build now", final: false, in: field)
        #expect(field.text == "Ship the build!")
        typer.show("ship the build now please", final: true, in: field)
        #expect(field.text == "Ship the build! Now please")
        typer.show("done", final: true, in: field)
        #expect(field.text == "Ship the build! Now please done")
    }

    @Test func aKeyPressMidPhraseFindsWhereItsWordsEndWhenTheFinalRegroupsThem() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("refactor the use effect hook", final: false, in: field)
        typer.show("refactor the use effect hook so", final: false, in: field)
        typer.flush(in: field, typingGuess: false)
        field.text += " "
        typer.show("refactor the useEffect hook so it stops", final: true, in: field)
        #expect(field.text == "Refactor the use effect hook so it stops")
    }

    @Test func aKeyPressBeforeTheFinalMergesTwoTypedWordsKeepsTheRest() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("refactor the use effect", final: false, in: field)
        typer.show("refactor the use effect", final: false, in: field)
        typer.flush(in: field, typingGuess: true)
        field.text += "\n"
        typer.show("refactor the useEffect hook so it stops", final: true, in: field)
        #expect(field.text == "Refactor the use effect\nHook so it stops")
    }

    @Test func aKeyPressThenAnEmptyOrShortFinalKeepsTheField() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("one two three four five", final: false, in: field)
        typer.show("one two three four five", final: false, in: field)
        typer.flush(in: field, typingGuess: true)
        typer.show("", final: true, in: field)
        #expect(field.text == "One two three four five")
        typer.show("one two three four five", final: false, in: field)
        typer.show("one two three four five", final: false, in: field)
        typer.flush(in: field, typingGuess: true)
        typer.show("one", final: true, in: field)
        #expect(field.text == "One two three four five one two three four five")
    }

    @Test func editingATypedWordKeepsTheRestOfThePhrase() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("send it by friday", final: false, in: field)
        typer.show("send it by friday and", final: false, in: field)
        field.text = "Send it by Friday"
        typer.show("send it by friday and copy alex", final: false, in: field)
        typer.show("send it by friday and copy alex", final: true, in: field)
        #expect(field.text == "Send it by Friday and copy alex")
    }

    @Test func aCorrectionJustBeforeTheFinalKeepsTheRestOfThePhrase() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("send it by friday", final: false, in: field)
        typer.show("send it by friday and", final: false, in: field)
        field.text = "Send it by Monday"
        typer.show("send it by friday and copy alex", final: true, in: field)
        #expect(field.text == "Send it by Monday and copy alex")
    }

    @Test func aCorrectionThenSpaceKeepsEveryWordAfterIt() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("send it by friday", final: false, in: field)
        typer.show("send it by friday and", final: false, in: field)
        field.text = "Send it by Monday"
        typer.flush(in: field, typingGuess: true)
        field.text += " "
        typer.show("send it by friday and copy alex", final: true, in: field)
        #expect(field.text == "Send it by Monday and copy alex")
    }

    @Test func dictatingOverASelectionReplacesIt() {
        let field = FakeField("Hi ")
        field.selection = "old text"
        var typer = PhraseTyper()
        typer.show("new words", final: true, in: field)
        #expect(field.text == "Hi new words")
        #expect(field.selection.isEmpty)
    }

    @Test func cancelAfterReplacingASelectionPutsItBack() {
        let field = FakeField("Hi ")
        field.selection = "old text"
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("new words", final: true, in: field)
        typer.discardRecording(in: field)
        #expect(field.text == "Hi old text")
    }

    @Test func cancelAfterSeveralPhrasesOverASelectionPutsItBack() {
        let field = FakeField("Hi ")
        field.selection = "old text"
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("new words", final: true, in: field)
        typer.show("and more", final: true, in: field)
        #expect(field.text == "Hi new words and more")
        typer.discardRecording(in: field)
        #expect(field.text == "Hi old text")
    }

    @Test func anEmptyFinalAfterReplacingASelectionPutsItBack() {
        let field = FakeField("Hi ")
        field.selection = "old"
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("new words", final: false, in: field)
        typer.show("new words", final: false, in: field)
        #expect(field.text == "Hi new words")
        typer.show("", final: true, in: field)
        #expect(field.text == "Hi old")
    }

    @Test func aSelectionMadeMidRecordingIsLeftAlone() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("first part", final: true, in: field)
        field.selection = "part"
        typer.show("second", final: true, in: field)
        #expect(field.text == "First part")
        #expect(field.selection == "part")
    }

    @Test func anEarlyCorrectionStillLetsLaterWordsType() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("please send the report to the team by", final: false, in: field)
        typer.show("please send the report to the team by", final: false, in: field)
        typer.show("please send that report to the team by friday", final: false, in: field)
        typer.show("please send that report to the team by friday noon", final: false, in: field)
        #expect(field.text == "Please send the report to the team by friday")
    }

    @Test func deleteMidPhraseRemovesFromWhatIsShownNotFromTheGuess() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("ship the", final: false, in: field)
        typer.show("ship the build", final: false, in: field)
        typer.flush(in: field, typingGuess: false)
        field.text.removeLast()
        #expect(field.text == "Ship th")
    }

    @Test func liveGuessesNeverRewriteMoreThanTheLastFewWords() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("please send the report to the team by friday", final: false, in: field)
        typer.show("please send the report to the team by friday noon", final: false, in: field)
        #expect(field.text == "Please send the report to the team by friday")
        typer.show("please send that report to the team by friday noon", final: false, in: field)
        #expect(field.text == "Please send the report to the team by friday")
        typer.show("please send that report to the team by friday noon.", final: true, in: field)
        #expect(field.text == "Please send that report to the team by friday noon.")
    }

    @Test func cancelLeavesASelectionAlone() {
        let field = FakeField("Draft ")
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("more words", final: true, in: field)
        field.selection = "words"
        typer.discardRecording(in: field)
        #expect(field.text == "Draft more words")
    }

    @Test func leavesMixedCaseWordsAloneAtTheStartOfASentence() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("iOS builds are green.", final: true, in: field)
        #expect(field.text == "iOS builds are green.")
    }

    @Test func aKeyPressBetweenRecordingsLeavesTheNextOneTyping() {
        let field = FakeField("Hi.")
        var typer = PhraseTyper()
        typer.flush(in: field, typingGuess: true)
        field.text += " "
        typer.show("see you soon", final: true, in: field)
        #expect(field.text == "Hi. See you soon")
    }

    @Test func cancelRemovesEverythingThisRecordingTyped() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.show("Ship it.", final: true, in: field)
        typer.startRecording()
        typer.show("Then test it.", final: true, in: field)
        typer.show("And then", final: false, in: field)
        typer.show("And then some", final: false, in: field)
        #expect(field.text == "Ship it. Then test it. And then")
        typer.discardRecording(in: field)
        #expect(field.text == "Ship it.")
        typer.show("Done.", final: true, in: field)
        #expect(field.text == "Ship it. Done.")
    }

    @Test func cancelWorksWhenTheAppShowsOnlyTheEndOfTheText() {
        let field = FakeField("Notes: ")
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("The first long sentence goes here.", final: true, in: field)
        typer.show("And a second one follows it.", final: true, in: field)
        field.shows = 12
        typer.discardRecording(in: field)
        #expect(field.text == "Notes: ")
    }

    @Test func removesAGuessTheFinalReadDropped() {
        let field = FakeField("Hi ")
        var typer = PhraseTyper()
        typer.show("um", final: false, in: field)
        typer.show("um", final: false, in: field)
        #expect(field.text == "Hi um")
        typer.show("", final: true, in: field)
        #expect(field.text == "Hi ")
    }

    @Test func polishReplacesOnlyTheChangedSuffixAndPreservesLeadingSpace() {
        let field = FakeField("Hey.")
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("I think there were grammarical Grammatical mistakes.", final: true, in: field)
        #expect(field.text == "Hey. I think there were grammarical Grammatical mistakes.")
        #expect(typer.contextBeforeRecording == "Hey.")
        let deletesBefore = field.deletes
        let applied = typer.replaceRecording(with: "I think there were grammatical mistakes.", in: field)
        #expect(applied)
        #expect(field.text == "Hey. I think there were grammatical mistakes.")
        #expect(field.deletes - deletesBefore == "rical Grammatical mistakes.".count)
    }

    @Test func polishSkipsIfTheUserEditedTheField() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Do you think it's worth having the alumn cleanup?", final: true, in: field)
        field.text += " Wait"
        let applied = typer.replaceRecording(with: "Do you think it's worth having the LLM cleanup?", in: field)
        #expect(!applied)
        #expect(field.text == "Do you think it's worth having the alumn cleanup? Wait")
    }

    @Test func polishSkipsWhenSelectionIsActiveOrNothingWasRecorded() {
        let field = FakeField("Existing ")
        var typer = PhraseTyper()
        typer.startRecording()
        let emptyApplied = typer.replaceRecording(with: "Something", in: field)
        #expect(!emptyApplied)
        typer.show("hello world.", final: true, in: field)
        field.selection = "world"
        let selectedApplied = typer.replaceRecording(with: "Hello, world.", in: field)
        #expect(!selectedApplied)
        #expect(field.text == "Existing hello world.")
    }

    @Test func polishFormatsMultiLineNumberedListInPlace() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("For example one test lists two check punctuation.", final: true, in: field)
        let polished = "For example:\n\n1. Test lists.\n2. Check punctuation."
        let applied = typer.replaceRecording(with: polished, in: field)
        #expect(applied)
        #expect(field.text == polished)
    }

    @Test func incrementalSegmentPolishUpdatesSentenceInPlaceAndAdvancesCursorForTail() {
        let field = FakeField("Hey.")
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("Do you think it's worth having the alumn cleanup?", final: true, in: field)
        let first = typer.unpolishedForPolish
        #expect(first.raw == "Do you think it's worth having the alumn cleanup?")
        #expect(first.context == "Hey.")

        let appliedFirst = typer.applySegmentPolish(
            rawSegment: first.raw,
            polished: "Do you think it's worth having the LLM cleanup?",
            in: field
        )
        #expect(appliedFirst)
        #expect(field.text == "Hey. Do you think it's worth having the LLM cleanup?")
        #expect(typer.unpolishedForPolish.raw.isEmpty)

        typer.show("I don't know what WhisperKit Cloe does.", final: true, in: field)
        let tail = typer.unpolishedForPolish
        #expect(tail.raw == "I don't know what WhisperKit Cloe does.")
        #expect(tail.context.contains("LLM cleanup?"))

        let appliedTail = typer.applySegmentPolish(
            rawSegment: tail.raw,
            polished: "I don't know what Wispr Flow does.",
            in: field
        )
        #expect(appliedTail)
        #expect(field.text == "Hey. Do you think it's worth having the LLM cleanup? I don't know what Wispr Flow does.")
        #expect(typer.unpolishedForPolish.raw.isEmpty)
    }

    @Test func incrementalSegmentPolishSkipsWhileLiveGuessIsBeingTypedAndCachesCleanly() {
        let field = FakeField()
        var typer = PhraseTyper()
        typer.startRecording()
        typer.show("First sentence with alumn cleanup.", final: true, in: field)
        let first = typer.unpolishedForPolish
        // User starts speaking next sentence before background polish finishes
        typer.show("Second sentence", final: false, in: field)
        typer.show("Second sentence here", final: false, in: field)
        let blocked = typer.applySegmentPolish(
            rawSegment: first.raw,
            polished: "First sentence with LLM cleanup.",
            in: field
        )
        #expect(!blocked)
        #expect(field.text == "First sentence with alumn cleanup. Second sentence")

        typer.show("Second sentence here.", final: true, in: field)
        let fullUnpolished = typer.unpolishedForPolish.raw
        let consumed = LiveDictation.consumeCached(
            from: fullUnpolished,
            segments: [(raw: first.raw, polished: "First sentence with LLM cleanup.")]
        )
        #expect(consumed.prefix == "First sentence with LLM cleanup.")
        #expect(consumed.remaining == "Second sentence here.")

        let appliedAtStop = typer.applySegmentPolish(
            rawSegment: fullUnpolished,
            polished: consumed.prefix + " " + consumed.remaining,
            in: field
        )
        #expect(appliedAtStop)
        #expect(field.text == "First sentence with LLM cleanup. Second sentence here.")
    }
}
