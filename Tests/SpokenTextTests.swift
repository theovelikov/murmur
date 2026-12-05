import Testing
@testable import Murmur

struct SpokenTextTests {
    @Test(arguments: [
        ("So uhm I was thinking uh about this", "So I was thinking about this"),
        ("Hum, let me check.", "Let me check."),
        ("I like to hum, sometimes.", "I like to hum, sometimes."),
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
        ("Are we still on for dinner at seven P, M?", "Are we still on for dinner at 7 PM?"),
        ("Are we still on for dinner at seven P? M?", "Are we still on for dinner at 7 PM?"),
        ("Are we still on for dinner at seven P M", "Are we still on for dinner at 7 PM"),
        ("Are we still on for dinner at seven P?", "Are we still on for dinner at 7 PM?"),
        ("I'll leave at seven oh five A m.", "I'll leave at 7:05 AM."),
        ("I'll leave at seven hundred five A M.", "I'll leave at 7:05 AM."),
        ("Grade seven A was great.", "Grade seven A was great."),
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
        ("Hi Sarah how are you?", "Hi Sarah, how are you?"),
        ("Hey Maya can you buzz me in?", "Hey Maya, can you buzz me in?"),
        ("Oh I left it in your car.", "Oh, I left it in your car."),
        ("No worries I'll ask my sister.", "No worries, I'll ask my sister."),
        ("Yep I can grab it.", "Yep, I can grab it."),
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

    @Test(arguments: [
        ("Send the receipt to billing at example dot com.", "Send the receipt to billing@example.com."),
        ("My email is sam dot lee at example dot org.", "My email is sam.lee@example.org."),
        ("Send it to orders plus receipts at example dot net.", "Send it to orders+receipts@example.net."),
        ("Can you open example dot com slash docs?", "Can you open example.com/docs?"),
        ("The schedule is at dub dub dub dot example dot org.", "The schedule is at www.example.org."),
        ("Open package dot Jason first.", "Open package.json first."),
        ("I'll meet you at Google dot com.", "I'll meet you at google.com."),
        ("We got the apartment exclamation point.", "We got the apartment!"),
        ("Alex texted open quote leave the gate open close quote.", "Alex texted, \"Leave the gate open.\""),
        ("She said open quote are you there question mark close quote.", "She said, \"Are you there?\""),
        ("Tomorrow new line bullet call the vet new line bullet pick up cat food", "Tomorrow\n- Call the vet\n- Pick up cat food"),
        ("They're opening a new line of credit.", "They're opening a new line of credit."),
        ("Wait, did she, like, actually quit?", "Wait, did she actually quit?"),
        ("I just, you know, forgot to hit send.", "I just forgot to hit send."),
        ("Do you know if she'd like a ride?", "Do you know if she'd like a ride?"),
        ("Open package. JSON and check it.", "Open package.json and check it."),
        ("Send it to billing at example. com.", "Send it to billing@example.com."),
        ("I went home. Com is fine.", "I went home. Com is fine."),
        ("Wait, did she like actually quit?", "Wait, did she actually quit?"),
        ("Groceries, new line eggs, new line milk.", "Groceries\nEggs\nMilk."),
        ("First, turn the water off, second check the sink.", "First, turn the water off. Second, check the sink."),
        ("First time I saw it, second guessing myself.", "First time I saw it, second guessing myself."),
        ("We saw Doctor, Patel today.", "We saw Dr. Patel today."),
        ("Did you say, say we need towels?", "Did you say we need towels?"),
        ("That's very, very different.", "That's very, very different."),
        ("Are we still on for dinner at seven P, M.", "Are we still on for dinner at 7 PM?"),
        ("Any chance you still have it.", "Any chance you still have it?"),
        ("Do not touch that.", "Do not touch that."),
        ("Ok, so it re runs.", "Okay, so it reruns."),
        ("I need the van tomorrow, would you mind taking the hatchback?", "I need the van tomorrow. Would you mind taking the hatchback?"),
        ("We can take my car, um, there's room for the stroller.", "We can take my car. There's room for the stroller."),
        ("First turn the water off.", "First, turn the water off."),
        ("Finally we made it.", "Finally, we made it."),
        ("About three quarters of the colour is gone.", "About three-quarters of the color is gone."),
        ("The labour costs went up.", "The labor costs went up."),
        ("Tomorrow New Line Bullet call The Vet New Line Bullet Pick Up Cat Food.", "Tomorrow\n- Call the vet\n- Pick up cat food"),
        ("Meet me at the corner of fifth Avenue, and West twenty third Street.", "Meet me at the corner of Fifth Avenue and West 23rd Street."),
        ("Take the second street on the left, and park.", "Take the second street on the left, and park."),
        ("It's eighty six pine street, Apartment four B.", "It's 86 Pine Street, apartment 4B."),
        ("The warehouse is at fourteen oh eight, Cedar Lane.", "The warehouse is at 1408 Cedar Lane."),
        ("We drove ten minutes down the road.", "We drove 10 minutes down the road."),
        ("Wait did she like actually quit.", "Wait, did she actually quit?"),
        ("She'd had had enough by then.", "She'd had enough by then."),
        ("Tell Sarah, I said hi.", "Tell Sarah I said hi."),
        ("Run npm, install first.", "Run npm install first."),
        ("The meeting moved to Thursday Let me know if that works.", "The meeting moved to Thursday. Let me know if that works."),
        ("I need the van tomorrow would you mind taking the hatchback?", "I need the van tomorrow. Would you mind taking the hatchback?"),
        ("What kind of food do you like?", "What kind of food do you like?"),
        ("Groceries, new line eggs. New line milk.", "Groceries\nEggs\nMilk."),
        ("Drop it off in Sweet one hundred six.", "Drop it off in suite 106."),
        ("Let's meet Tuesday, No Wednesday.", "Let's meet Wednesday."),
        ("Are you already their?", "Are you already there?"),
        ("Their is no way.", "There is no way."),
        ("Their plan is fine.", "Their plan is fine."),
        ("Try running npm test from the project route.", "Try running npm test from the project root."),
        ("Is check out at midnight?", "Is checkout at midnight?"),
        ("Can you check out the new menu?", "Can you check out the new menu?"),
        ("Cut the board to three and a half inch.", "Cut the board to 3.5 inches."),
        ("It's a three inch screen.", "It's a 3 inch screen."),
        ("Can we move it from eight forty five A N to ten A N?", "Can we move it from 8:45 AM to 10 AM?"),
        ("I have to go now, I'll call you later.", "I have to go now. I'll call you later."),
        ("We can take my car, there's room for the stroller.", "We can take my car. There's room for the stroller."),
        ("Call me tomorrow, I can pick you up then.", "Call me tomorrow. I can pick you up then."),
        ("Have a good day.", "Have a good day."),
        ("Do your best.", "Do your best."),
        ("May 12th is fine.", "May 12th is fine."),
        ("Have you eaten yet.", "Have you eaten yet?"),
        ("Do you want coffee.", "Do you want coffee?"),
        ("All things considered, we should go.", "All things considered, we should go."),
        ("Similarly, by using it, you save time.", "Similarly, by using it, you save time."),
        ("My email is Sam. Lee at example dot org.", "My email is sam.lee@example.org."),
        ("The schedule is at w dot example dot org.", "The schedule is at www.example.org."),
        ("I moved our reservation to eight fifteen p, we still have the patio table.", "I moved our reservation to 8:15 PM. We still have the patio table."),
        ("We can take my car uh there's room for the stroller.", "We can take my car. There's room for the stroller."),
        ("As I continue to use it, are you able to see the logs.", "As I continue to use it, are you able to see the logs?"),
        ("If you have time, can you check it.", "If you have time, can you check it?"),
        ("When I got home, it rained.", "When I got home, it rained."),
    ])
    func writesAddressesPunctuationAndLists(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("Let's meet Tuesday, no, Wednesday.", "Let's meet Wednesday."),
        ("Pick up two bags of ice, sorry, make that three bags.", "Pick up three bags of ice."),
        ("Send the invite to Nina, actually, I mean to Nora.", "Send the invite to Nora."),
        ("Please transfer fifteen dollars, sorry, I mean fifty dollars.", "Please transfer $50."),
        ("Please transfer fifteen dollars, sorry. I mean fifty dollars.", "Please transfer $50."),
        ("Let's meet Tuesday, no Wednesday.", "Let's meet Wednesday."),
        ("Send the invite to Nina actually, I mean to Nora.", "Send the invite to Nora."),
        ("It's Friday, no school today.", "It's Friday, no school today."),
        ("No, I don't think so.", "No, I don't think so."),
        ("I said no, I'm not going.", "I said no, I'm not going."),
    ])
    func keepsOnlyTheCorrection(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test(arguments: [
        ("The fries were four dollars and ninety nine cents.", "The fries were $4.99."),
        ("Send me eighteen dollars and five cents.", "Send me $18.05."),
        ("They quoted me twelve hundred dollars.", "They quoted me $1,200."),
        ("I'll need five to ten minutes.", "I'll need 5 to 10 minutes."),
        ("The front desk is open nine to five.", "The front desk is open 9 to 5."),
        ("one to one", "one to one"),
        ("Cut the board to three and a half inches.", "Cut the board to 3.5 inches."),
        ("I ran five kilometers.", "I ran 5 kilometers."),
        ("The dentist moved us to March third.", "The dentist moved us to March 3rd."),
        ("Save the date for June sixth, twenty twenty six.", "Save the date for June 6th, 2026."),
        ("I may first check.", "I may first check."),
        ("It's eighty six Pine Street, apartment four B.", "It's 86 Pine Street, apartment 4B."),
        ("The office is two one two, triple five, zero one nine nine.", "The office is 212-555-0199."),
        ("Use plus one, four zero eight, five five five, zero one three two.", "Use +1 408-555-0132."),
        ("Dial six four six, five five five, oh one two four, extension nine.", "Dial 646-555-0124, extension 9."),
        ("Set the threshold to zero point oh five.", "Set the threshold to 0.05."),
        ("Dial six forty six five five five zero one two four extension nine.", "Dial 646-555-0124, extension 9."),
        ("Use plus one four zero eight five five five zero one three two", "Use +1 408-555-0132"),
        ("The local line is five five five zero one seventy six.", "The local line is 555-0176."),
        ("Is checkout at midnight or eleven A M", "Is checkout at midnight or 11 AM"),
        ("The fries were four dollars, and ninety nine cents.", "The fries were $4.99."),
        ("The dentist moved us to march third.", "The dentist moved us to March 3rd."),
        ("just under fourty thousand", "just under 40,000"),
        ("Save the date for Saturday June sixth, twenty twenty six.", "Save the date for Saturday, June 6th, 2026."),
    ])
    func writesMoneyRangesUnitsDatesAndPhoneStyles(spoken: String, written: String) {
        #expect(SpokenText.format(spoken) == written)
    }

    @Test func soundAlikesTypeTheTerm() {
        let casing = TermCasing(["GitHub = get hub | git hub", "useEffect"])
        #expect(casing.apply(to: "Push the fix to get hub.") == "Push the fix to GitHub.")
        #expect(casing.apply(to: "The UseEffect hook.") == "The useEffect hook.")
        #expect(casing.apply(to: "Go get hubcaps.") == "Go get hubcaps.")
    }

    @Test func putsBackDigitsTheDecoderSkipped() {
        func word(_ text: String, _ start: Double) -> TimedWord { TimedWord(text: text, start: start, end: start + 0.1) }
        let decoded = [word("is", 1.7), word("five", 1.9), word("zero", 2.8), word("one", 3.0)]
        let ctc = [word("is", 1.7), word("five", 1.95), word("five", 2.2), word("five", 2.6), word("z", 2.8), word("one", 3.0)]
        #expect(DigitRepair.repair("is five zero one.", words: decoded, heard: ctc) == "is five five five zero one.")
        let skipped = [word("four,", 1.0), word("five,", 1.6)]
        let heard = [word("four", 1.0), word("one", 1.3), word("five", 1.6)]
        #expect(DigitRepair.repair("four, five,", words: skipped, heard: heard) == "four one, five,")
        #expect(DigitRepair.repair("is five zero one.", words: decoded, heard: decoded) == "is five zero one.")
        #expect(!DigitRepair.needed("I have three kids."))
    }

    @Test func theLastPhraseEndsWithAPeriod() {
        #expect(SpokenText.ending("On my way") == "On my way.")
        #expect(SpokenText.ending("My number is 415-239-8612") == "My number is 415-239-8612.")
        #expect(SpokenText.ending("Are you free?") == "Are you free?")
        #expect(SpokenText.ending("Can you send it") == "Can you send it?")
        #expect(SpokenText.ending("Tomorrow\n- Call the vet") == "Tomorrow\n- Call the vet")
        #expect(SpokenText.ending("") == "")
        #expect(SpokenText.ending("Set a timer for 20 minutes,") == "Set a timer for 20 minutes.")
    }
}
