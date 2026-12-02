import Foundation
import Synchronization

enum Diagnostics {
    private static let lock = Mutex(())
    private static let file = URL.documentsDirectory.appending(path: "murmur.log")

    static func log(_ message: String) {
        let line = Data("\(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))) \(message)\n".utf8)
        lock.withLock { _ in
            guard let handle = try? FileHandle(forWritingTo: file) else {
                try? line.write(to: file)
                return
            }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        }
    }

    static func describe(_ error: Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code) \(fourCharacterCode(error.code)) \(error.localizedDescription) \(error.userInfo)"
    }

    private static func fourCharacterCode(_ code: Int) -> String {
        let bytes = withUnsafeBytes(of: UInt32(truncatingIfNeeded: code).bigEndian, Array.init)
        return String(bytes: bytes, encoding: .ascii).map { "'\($0)'" } ?? ""
    }
}
