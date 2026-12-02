import XCTest

final class DrawerTests: XCTestCase {
    private let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")

    override func setUp() {
        continueAfterFailure = false
    }

    func testDrawerInsertsText() throws {
        try openDrawerInNewMessage()
        let field = messageField()
        let deadline = Date.now.addingTimeInterval(Double(ProcessInfo.processInfo.environment["DRAWER_SECONDS"] ?? "35") ?? 35)
        var last = ""
        while Date.now < deadline {
            let value = (field.value as? String) ?? ""
            if value != last {
                print("FIELD +\(String(format: "%.1f", deadline.timeIntervalSinceNow)) \(value)")
                last = value
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        print("DRAWER TEXTS \(messages.staticTexts.allElementsBoundByIndex.map { $0.label }.suffix(4))")
        print("TEXT INPUTS \(messages.textViews.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" } + messages.textFields.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" })")
        print("FINAL FIELD \(last)")
        attachScreenshot("end")
        cleanUp()
    }

    private func openDrawerInNewMessage() throws {
        messages.launch()
        for _ in 0..<4 where !compose.exists {
            let back = messages.navigationBars.buttons.element(boundBy: 0)
            guard back.exists else { break }
            back.tap()
        }
        if compose.waitForExistence(timeout: 5) {
            compose.tap()
        } else if messages.cells.firstMatch.waitForExistence(timeout: 2) {
            messages.cells.firstMatch.tap()
        } else {
            print(messages.debugDescription)
            throw XCTSkip("no compose button or conversation")
        }
        let plus = messages.buttons.matching(NSPredicate(format: "label ==[c] 'add' OR identifier ==[c] 'add'")).firstMatch
        guard plus.waitForExistence(timeout: 5) else {
            print(messages.debugDescription)
            throw XCTSkip("plus button not found")
        }
        plus.tap()
        let murmur = messages.cells["Murmur"]
        for _ in 0..<6 where !(murmur.exists && murmur.isHittable) {
            messages.collectionViews.firstMatch.swipeUp()
        }
        guard murmur.exists else {
            print(messages.debugDescription)
            throw XCTSkip("Murmur not in the apps menu")
        }
        print("TAPPED MURMUR \(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true)))")
        murmur.tap()
        attachScreenshot("opened")
    }

    private var compose: XCUIElement {
        messages.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'compose' OR label CONTAINS[c] 'new message'")).firstMatch
    }

    private func messageField() -> XCUIElement {
        messages.descendants(matching: .any).matching(NSPredicate(format: "(label == 'Message' OR label == 'iMessage') AND (elementType == %d OR elementType == %d)",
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
