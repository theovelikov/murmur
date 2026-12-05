import Testing
@testable import Murmur

struct SpokenTextTests {
    @Test(arguments: [
        ("So uhm I was thinking uh about this", "So I was thinking about this"),
        ("I was, um wondering if you're free.", "I was wondering if you're free."),
        ("UHM this is UH a test", "This is a test"),
        ("Well, uhm, I think, uh. that's right", "Well, I think, that's right"),
        ("Hello    world   test", "Hello, world test"),
        ("  Hello world  ", "Hello, world"),
        ("  Uhm, so I was, uh, thinking about this  ", "So I was thinking about this"),
        ("I was, um, wondering if you're free.", "I was wondering if you're free."),
        ("So, uh, the meeting is at noon.", "So the meeting is at noon."),
        ("Uh, yeah, that sounds good.", "Yeah, that sounds good."),
        ("Um, so I think we should ship it.", "So I think we should ship it."),
        ("That works. Um, let me check.", "That works. Let me check."),
        ("He said, Um, not today.", "He said, not today."),
        ("This is a completely normal sentence.", "This is a completely normal sentence."),
        ("I think so, um.", "I think so."),
        ("Um.", ""),
        ("Ah, yeah, that sounds good.", "Yeah, that sounds good."),
    ])
    func removesFillers(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("w wh wh wh wh wh wh wh wh wh why", "w wh why"),
        ("I I I I think so so so so", "I think so"),
        ("Check data doc doc doc doc documentation.", "Check data doc documentation."),
        ("No NO no NO no", "No"),
        ("no no is fine", "no no is fine"),
        ("I I think the the plan works.", "I think the plan works."),
        ("I, I think we should leave.", "I think we should leave."),
        ("I know that that is true.", "I know that that is true."),
        ("Bye bye.", "Bye bye."),
    ])
    func collapsesStutters(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("Two eighty works.", "280 works."),
        ("We need two hundred and eighty units.", "We need 280 units."),
        ("We need two hundred eighty units.", "We need 280 units."),
        ("It was one hundred and twelve degrees.", "It was 112 degrees."),
        ("Room four hundred four.", "Room 404."),
        ("Room four oh four.", "Room 404."),
        ("Nine eleven", "911"),
        ("Give me ten minutes.", "Give me 10 minutes."),
        ("Twenty or thirty people", "20 or 30 people"),
        ("twenty-five people", "25 people"),
        ("a hundred people", "100 people"),
        ("Three thousand five hundred", "3,500"),
        ("ten thousand steps", "10,000 steps"),
        ("fifteen hundred", "1500"),
        ("five million users", "5 million users"),
        ("two point five million users", "2.5 million users"),
        ("Version two point five is out.", "Version 2.5 is out."),
        ("pi is three point one four", "pi is 3.14"),
        ("It shipped in twenty twenty six.", "It shipped in 2026."),
        ("It shipped in two thousand twenty six.", "It shipped in 2026."),
        ("nineteen ninety nine.", "1999."),
        ("Back in nineteen oh five.", "Back in 1905."),
        ("The twenty first of May.", "The 21st of May."),
        ("on the tenth", "on the 10th"),
        ("the hundred and first time", "the hundred and first time"),
    ])
    func writesNumbersAsDigits(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("I have three kids.", "I have three kids."),
        ("One of them is late.", "One of them is late."),
        ("Call me at nine.", "Call me at nine."),
        ("Wait one second.", "Wait one second."),
        ("two or three", "two or three"),
        ("At one point he left.", "At one point he left."),
        ("I came in first.", "I came in first."),
        ("between five and six", "between five and six"),
        ("ten four", "ten four"),
        ("a million thanks", "a million thanks"),
    ])
    func keepsWordsThatReadBetterSpelledOut(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("It costs twenty five dollars.", "It costs $25."),
        ("It costs five dollars.", "It costs $5."),
        ("Three thousand five hundred dollars.", "$3,500."),
        ("five million dollars", "$5 million"),
        ("About fifty percent done.", "About 50% done."),
        ("a hundred percent", "100%"),
        ("five percent", "5%"),
        ("about twenty per cent over", "about 20% over"),
        ("It costs 25 dollars.", "It costs $25."),
        ("They priced it at two fifty dollars.", "They priced it at $250."),
        ("We're at 40 percent.", "We're at 40%."),
        ("I have 3 kids.", "I have 3 kids."),
        ("Meet at three 30 PM.", "Meet at 3:30 PM."),
        ("Meet at three thirty PM.", "Meet at 3:30 PM."),
        ("Meet at three thirty p.m.", "Meet at 3:30 PM."),
        ("Meet at three PM.", "Meet at 3 PM."),
        ("Are we still on for seven p.m.?", "Are we still on for 7 PM?"),
        ("Lunch at twelve fifteen.", "Lunch at 12:15."),
        ("Leave at seven oh five a.m.", "Leave at 7:05 AM."),
        ("I'll leave at seven o 5 AM.", "I'll leave at 7:05 AM."),
        ("Let's meet at 330 in the afternoon.", "Let's meet at 3:30 in the afternoon."),
        ("I leave at 705 AM.", "I leave at 7:05 AM."),
        ("Dinner at 7 p.m.?", "Dinner at 7 PM?"),
        ("Dinner at 730 tonight?", "Dinner at 7:30 tonight?"),
        ("The stock is at 330 today.", "The stock is at 330 today."),
        ("We need 280 units.", "We need 280 units."),
        ("Room 404 at 405.", "Room 404 at 405."),
        ("My number is five, five, five, one, two, three, four, five, six, seven.", "My number is 555-123-4567."),
        ("five five five one two three four", "555-1234"),
        ("one, two, three, go", "one, two, three, go"),
    ])
    func formatsMoneyPercentTimeAndPhoneNumbers(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("Hi sorry yeah two eighty works.", "Hi, sorry, yeah, 280 works."),
        ("Hi Sorry yeah two eighty works.", "Hi, sorry, yeah, 280 works."),
        ("Yeah that works.", "Yeah, that works."),
        ("Okay cool see you then.", "Okay, cool, see you then."),
        ("Yes please.", "Yes, please."),
        ("Yeah I know.", "Yeah, I know."),
        ("Sure I'll be there.", "Sure, I'll be there."),
        ("Okay great thanks.", "Okay, great, thanks."),
        ("That works. Yeah sure.", "That works. Yeah, sure."),
        ("Yeah, that works.", "Yeah, that works."),
        ("Hi Sarah how are you?", "Hi Sarah how are you?"),
        ("Hi there.", "Hi there."),
        ("Sure thing.", "Sure thing."),
        ("Okay then.", "Okay then."),
        ("No problem.", "No problem."),
        ("Sorry I'm late.", "Sorry I'm late."),
        ("Thanks for coming.", "Thanks for coming."),
        ("Great job.", "Great job."),
        ("I said yeah that works.", "I said yeah that works."),
        ("Sure.", "Sure."),
        ("Hi sorry ya two eighty works.", "Hi, sorry, yeah, 280 works."),
        ("Ya.", "Yeah."),
        ("See ya.", "See ya."),
    ])
    func addsCommasAfterInterjections(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("Groceries new line eggs new line milk", "Groceries\nEggs\nMilk"),
        ("Thanks. New paragraph. See you soon.", "Thanks.\n\nSee you soon."),
        ("I need a new linen shirt.", "I need a new linen shirt."),
    ])
    func breaksLinesWhenAsked(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test func theLastPhraseEndsWithAPeriod() {
        #expect(SpokenText.ending("On my way") == "On my way.")
        #expect(SpokenText.ending("My number is 415-239-8612") == "My number is 415-239-8612.")
        #expect(SpokenText.ending("Are you free?") == "Are you free?")
        #expect(SpokenText.ending("") == "")
    }
}
