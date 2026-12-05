import XCTest

final class EvalTests: XCTestCase {
    private let app = XCUIApplication()
    private let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
    private let clip = "clip.wav"

    private var output: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["EVAL_OUT"] ?? NSTemporaryDirectory())
    }

    override func setUp() {
        continueAfterFailure = false
    }

    func testAppScreens() throws {
        app.launch()
        Thread.sleep(forTimeInterval: 4)
        app.terminate()
        app.launchArguments = ["-MURMUR_AUDIO_FILE", clip]
        app.launch()
        Thread.sleep(forTimeInterval: 2)
        save("app-1-opening")
        Thread.sleep(forTimeInterval: 18)
        save("app-2-listening")
        Thread.sleep(forTimeInterval: 38)
        let talk = app.buttons["Start dictation"]
        XCTAssertTrue(talk.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1)
        save("app-3-copied")
        app.buttons["Recents"].tap()
        Thread.sleep(forTimeInterval: 1)
        save("app-4-recents")
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.toolbars.buttons["Copy"].waitForExistence(timeout: 5))
        app.toolbars.buttons["Copy"].tap()
        Thread.sleep(forTimeInterval: 0.3)
        save("app-4b-recent-copied")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["Done"].tap()
        app.buttons["Settings"].tap()
        Thread.sleep(forTimeInterval: 1)
        save("app-5-settings")
        app.buttons["Done"].tap()
        app.terminate()
    }

    func testKeyboard() throws {
        app.launchArguments = ["-MURMUR_DRAWER_TEST", clip]
        app.launch()
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        try openNewMessage()
        let field = messageField()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        clear(field)
        let start = messages.buttons["Start dictation"].firstMatch
        let finish = messages.buttons["Finish dictation"].firstMatch
        let shown = try switchKeyboard(until: { start.exists || finish.exists })
        var firstWord: TimeInterval?
        var rewrites = 0
        var changes: [String] = []
        var last = ""
        var savedListening = false
        let deadline = shown.addingTimeInterval(75)
        while Date.now < deadline {
            let value = text(of: field)
            if value != last {
                if firstWord == nil, !value.isEmpty { firstWord = Date.now.timeIntervalSince(shown) }
                if !value.hasPrefix(last) {
                    rewrites += 1
                    let kept = zip(last, value).prefix { $0 == $1 }.count
                    changes.append("\(last.dropFirst(max(0, kept - 20))) => \(value.dropFirst(max(0, kept - 20)))")
                }
                last = value
            }
            if !savedListening, Date.now.timeIntervalSince(shown) > 15 {
                save("keyboard-1-listening")
                savedListening = true
            }
            if start.exists, Date.now.timeIntervalSince(shown) > 10 { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        let ended = Date.now
        var settled = Date.now
        while Date.now.timeIntervalSince(settled) < 2, Date.now.timeIntervalSince(ended) < 15 {
            let value = text(of: field)
            if value != last {
                last = value
                settled = Date.now
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        save("keyboard-2-done")
        let result: [String: Any] = [
            "first_word_s": firstWord ?? -1,
            "rewrites": rewrites,
            "changes": changes,
            "final_after_stop_s": settled.timeIntervalSince(ended),
            "text": last,
        ]
        try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted]).write(to: output.appendingPathComponent("keyboard.json"))
        _ = try switchKeyboard(until: { !start.exists && !finish.exists })
        clear(field)
        let cancel = messages.buttons["Cancel"]
        if cancel.exists { cancel.tap() }
        let delete = messages.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Delete Draft'")).firstMatch
        if delete.waitForExistence(timeout: 2) { delete.tap() }
    }

    private func save(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: output.appendingPathComponent("\(name).png"))
    }

    private func text(of field: XCUIElement) -> String {
        let value = (field.value as? String) ?? ""
        return value == field.placeholderValue ? "" : value
    }

    private func clear(_ field: XCUIElement) {
        let count = text(of: field).count
        guard count > 0 else { return }
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count + 5))
    }

    private func switchKeyboard(until done: () -> Bool) throws -> Date {
        var tapped = Date.now
        for _ in 0..<6 {
            if done() { return tapped }
            let globe = messages.buttons.matching(NSPredicate(format: "label ==[c] 'Next keyboard'")).firstMatch
            guard globe.waitForExistence(timeout: 3) else { throw XCTSkip("Next keyboard button not found") }
            globe.tap()
            tapped = Date.now
            let wait = tapped.addingTimeInterval(1.5)
            while Date.now < wait, !done() { Thread.sleep(forTimeInterval: 0.1) }
        }
        if !done() { throw XCTSkip("keyboard switch did not reach the wanted keyboard") }
        return tapped
    }

    private func openNewMessage() throws {
        messages.launch()
        for _ in 0..<4 where !compose.exists {
            let back = messages.navigationBars.buttons.element(boundBy: 0)
            guard back.exists else { break }
            back.tap()
        }
        if compose.waitForExistence(timeout: 5) {
            compose.tap()
        } else {
            messages.cells.firstMatch.tap()
        }
    }

    private var compose: XCUIElement {
        messages.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'compose' OR label CONTAINS[c] 'new message'")).firstMatch
    }

    private func messageField() -> XCUIElement {
        messages.descendants(matching: .any).matching(NSPredicate(format: "(label == 'Message' OR label == 'iMessage' OR label == 'Text Message' OR label == 'SMS') AND (elementType == %d OR elementType == %d)",
                                                                  XCUIElement.ElementType.textField.rawValue,
                                                                  XCUIElement.ElementType.textView.rawValue)).firstMatch
    }
}
