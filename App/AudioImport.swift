import Foundation
import UniformTypeIdentifiers

enum AudioImport {
    static func copy(_ url: URL) -> URL? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = URL.temporaryDirectory.appending(path: "imports", directoryHint: .isDirectory)
        let target = folder.appending(path: UUID().uuidString).appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            Diagnostics.log("audio import failed: \(Diagnostics.describe(error))")
            return nil
        }
    }
}
