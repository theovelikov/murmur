import Testing
@testable import Murmur

struct TermCasingTests {
    @Test func writesMixedCaseTermsTheWayTheListDoes() {
        let casing = TermCasing(["useEffect", "GitHub Actions", "iOS", "Zod", "pull request"])
        #expect(casing.apply(to: "Refactor the UseEffect hook, then run github actions on IOS.") == "Refactor the useEffect hook, then run GitHub Actions on iOS.")
        #expect(casing.apply(to: "Pull request for zod") == "Pull request for zod")
        #expect(casing.apply(to: "a useEffects call") == "a useEffects call")
    }

    @Test func developerGlossaryFixesAcronymsWithoutCorruptingEverydayWords() {
        let casing = TermCasing(Preferences.developerTerms, brands: Preferences.brandTerms)
        #expect(casing.apply(to: "Does T three code use an LM over M C P?") == "Does T3 Code use an LLM over MCP?")
        #expect(casing.apply(to: "move the cursor in a linear whisper") == "move the cursor in a linear whisper")
        #expect(casing.apply(to: "check youtube, github, airbnb, spotify, and 1password on my iphone.") == "check YouTube, GitHub, Airbnb, Spotify, and 1Password on my iPhone.")
        #expect(Preferences.brandTerms.count > 1000)
    }
}
