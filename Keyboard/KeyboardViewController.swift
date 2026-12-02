import os
import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let microphone = WebAudioSource()
    private static weak var current: KeyboardViewController?
    private static let dictation = LiveDictation(
        delivery: .asSpoken,
        engine: SpeechEngine()
    ) { current?.microphone ?? WebAudioSource() }
    private var dictation: LiveDictation { Self.dictation }
    private var heartbeat: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        Diagnostics.log("keyboard loaded, full access \(hasFullAccess), \(os_proc_available_memory() / 1_000_000) MB free")
        microphone.attach(to: view)
        microphone.onEnded = { reason in
            Task { await Self.dictation.fail(Self.explain(reason)) }
        }
        let controls = KeyboardControls(
            globe: needsInputModeSwitchKey ? { [weak self] button in self?.wireGlobe(button) } : nil,
            delete: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            space: { [weak self] in self?.textDocumentProxy.insertText(" ") },
            newline: { [weak self] in self?.textDocumentProxy.insertText("\n") }
        )
        let host = UIHostingController(rootView: KeyboardView(dictation: dictation, hasFullAccess: hasFullAccess, controls: controls))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .black
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.heightAnchor.constraint(equalToConstant: 260),
        ])
        host.didMove(toParent: self)
        if hasFullAccess { dictation.warmUp() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Self.current = self
        dictation.insert = { [weak self] words in self?.type(words) }
        heartbeat = Task { [dictation] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                Diagnostics.log("keyboard alive: \(dictation.modelState), \(os_proc_available_memory() / 1_000_000) MB free")
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard hasFullAccess else { return }
        Task { [dictation] in await dictation.start() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        heartbeat?.cancel()
        guard Self.current === self else { return }
        Task { await Self.dictation.stop() }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        Diagnostics.log("keyboard memory warning, \(os_proc_available_memory() / 1_000_000) MB free")
    }

    private func type(_ words: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsSpace = before.last.map { !$0.isWhitespace } ?? false
        let startsSentence = before.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'”’)]"))).last.map { ".!?".contains($0) } ?? true
        let text = startsSentence ? words.prefix(1).uppercased() + words.dropFirst() : words
        textDocumentProxy.insertText(needsSpace ? " " + text : text)
    }

    private func wireGlobe(_ button: UIButton) {
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }

    private static func explain(_ reason: String) -> String {
        if reason.contains("NotAllowedError") {
            return "Murmur can't use the microphone. Open the Murmur app once and allow the microphone."
        }
        return "The microphone stopped (\(reason)). Tap to talk again."
    }
}
