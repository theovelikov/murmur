import Foundation
import SwiftData

@Model
final class Dictation {
    var createdAt: Date
    var raw: String
    var polished: String?
    var edited: String?
    var seconds: Double

    init(raw: String, seconds: Double) {
        createdAt = .now
        self.raw = raw
        self.seconds = seconds
    }

    var text: String { edited ?? polished ?? raw }
}
