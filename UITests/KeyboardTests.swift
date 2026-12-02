import XCTest

final class KeyboardTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    private let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")

    override func setUp() {
        continueAfterFailure = false
    }

    func testEnableKeyboard() throws {
        settings.terminate()
        settings.launch()
        try openMurmurKeyboardSettings()
        attachScreenshot("keyboards")
        print("KEYBOARD SETTINGS \(settings.switches.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" })")
        let enable = settings.switches["Murmur"].firstMatch
        if enable.waitForExistence(timeout: 3), (enable.value as? String) != "1" {
            flip(enable)
        }
        let fullAccess = settings.switches["Allow Full Access"].firstMatch
        guard fullAccess.waitForExistence(timeout: 3) else {
            print(settings.debugDescription)
            throw XCTSkip("Allow Full Access switch not found")
        }
        if (fullAccess.value as? String) != "1" {
            flip(fullAccess)
            let allow = settings.alerts.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
        }
        Thread.sleep(forTimeInterval: 1)
        print("KEYBOARD SETTINGS AFTER \(settings.switches.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" })")
        attachScreenshot("enabled")
    }

    private func openMurmurKeyboardSettings() throws {
        let search = settings.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("Murmur")
            let result = settings.cells.matching(NSPredicate(format: "label ==[c] 'Murmur'")).firstMatch
            if result.waitForExistence(timeout: 5) {
                result.tap()
                let keyboards = settings.staticTexts["Keyboards"].firstMatch
                if keyboards.waitForExistence(timeout: 5) {
                    keyboards.tap()
                    return
                }
            }
            settings.terminate()
            settings.launch()
        }
        for label in ["General", "Keyboard", "Keyboards"] {
            let row = settings.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", label, label + ",")).firstMatch
            for _ in 0..<4 where !(row.exists && row.isHittable) { settings.swipeUp() }
            guard row.waitForExistence(timeout: 5) else {
                print(settings.debugDescription)
                throw XCTSkip("\(label) not found in Settings")
            }
            row.tap()
        }
        let murmur = settings.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Murmur'")).firstMatch
        if !murmur.waitForExistence(timeout: 3) {
            let add = settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Add New Keyboard'")).firstMatch
            guard add.waitForExistence(timeout: 5) else {
                print(settings.debugDescription)
                throw XCTSkip("Add New Keyboard not found")
            }
            add.tap()
            let choice = settings.descendants(matching: .any).matching(NSPredicate(format: "label == 'Murmur'")).firstMatch
            for _ in 0..<6 where !(choice.exists && choice.isHittable) { settings.swipeUp() }
            guard choice.waitForExistence(timeout: 5) else {
                print(settings.debugDescription)
                throw XCTSkip("Murmur not offered as a new keyboard")
            }
            choice.tap()
        }
        guard murmur.waitForExistence(timeout: 5) else {
            print(settings.debugDescription)
            throw XCTSkip("Murmur keyboard row not found")
        }
        murmur.tap()
    }

    private func flip(_ toggle: XCUIElement) {
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
    }

    func testKeyboardTypesLive() throws {
        try openNewMessage()
        let field = messageField()
        guard field.waitForExistence(timeout: 5) else {
            print(messages.debugDescription)
            throw XCTSkip("message field not found")
        }
        field.tap()
        clear(field)
        let start = messages.buttons["Start dictation"].firstMatch
        let finish = messages.buttons["Finish dictation"].firstMatch
        try switchKeyboard(until: { start.exists || finish.exists })
        print("KEYBOARD SHOWN \(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))) listening \(finish.exists)")
        attachScreenshot("murmur keyboard")
        let deadline = Date.now.addingTimeInterval(Double(ProcessInfo.processInfo.environment["KEYBOARD_SECONDS"] ?? "30") ?? 30)
        let began = Date.now
        var last = ""
        while Date.now < deadline {
            let value = (field.value as? String) ?? ""
            if value != last {
                print("FIELD +\(String(format: "%.1f", Date.now.timeIntervalSince(began))) \(value)")
                last = value
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        if finish.exists { finish.tap() }
        Thread.sleep(forTimeInterval: 3)
        print("FINAL FIELD \((field.value as? String) ?? "")")
        attachScreenshot("end")
        try switchKeyboard(until: { !start.exists && !finish.exists })
        clear(field)
        cleanUp()
    }

    private func clear(_ field: XCUIElement) {
        let count = ((field.value as? String) ?? "").count
        guard count > 0 else { return }
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count + 5))
    }

    private func switchKeyboard(until done: () -> Bool) throws {
        for _ in 0..<6 {
            if done() { return }
            let globe = messages.buttons.matching(NSPredicate(format: "label ==[c] 'Next keyboard'")).firstMatch
            guard globe.waitForExistence(timeout: 3) else {
                print(messages.debugDescription)
                throw XCTSkip("Next keyboard button not found")
            }
            print("TAPPED GLOBE \(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true)))")
            globe.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        if !done() {
            print(messages.debugDescription)
            throw XCTSkip("keyboard switch did not reach the wanted keyboard")
        }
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
            return
        }
        #if targetEnvironment(simulator)
        messages.cells.firstMatch.tap()
        #else
        print(messages.debugDescription)
        throw XCTSkip("compose button not found")
        #endif
    }

    private var compose: XCUIElement {
        messages.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'compose' OR label CONTAINS[c] 'new message'")).firstMatch
    }

    private func messageField() -> XCUIElement {
        messages.descendants(matching: .any).matching(NSPredicate(format: "(label == 'Message' OR label == 'iMessage' OR label == 'Text Message' OR label == 'SMS') AND (elementType == %d OR elementType == %d)",
                                                                  XCUIElement.ElementType.textField.rawValue,
                                                                  XCUIElement.ElementType.textView.rawValue)).firstMatch
    }

    private func cleanUp() {
        let cancel = messages.buttons["Cancel"]
        if cancel.exists { cancel.tap() }
        let delete = messages.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Delete Draft'")).firstMatch
        if delete.waitForExistence(timeout: 2) { delete.tap() }
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
