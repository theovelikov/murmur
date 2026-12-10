import Foundation

public enum BundledModels {
    private final class Marker {}

    public static let folder = Bundle(for: Marker.self).bundleURL.appending(path: "Models", directoryHint: .isDirectory)
    public static let transcriber = folder.appending(path: "parakeet-tdt-ctc-110m", directoryHint: .isDirectory)
    public static let vocabulary = folder.appending(path: "parakeet-ctc-110m-coreml", directoryHint: .isDirectory)
    public static let voice = folder.appending(path: "campplus", directoryHint: .isDirectory)
}
