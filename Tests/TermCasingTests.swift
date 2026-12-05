import Testing
@testable import Murmur

struct TermCasingTests {
    @Test func writesMixedCaseTermsTheWayTheListDoes() {
        let casing = TermCasing(["useEffect", "GitHub Actions", "iOS", "Zod", "pull request"])
        #expect(casing.apply(to: "Refactor the UseEffect hook, then run github actions on IOS.") == "Refactor the useEffect hook, then run GitHub Actions on iOS.")
        #expect(casing.apply(to: "Pull request for zod") == "Pull request for zod")
        #expect(casing.apply(to: "a useEffects call") == "a useEffects call")
    }
}
