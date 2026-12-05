import os
import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    private static let microphone = WebAudioSource()
    private static weak var current: KeyboardViewController?
    private static let dictation = LiveDictation(delivery: .asSpoken, refreshSamples: 8_000, engine: SpeechEngine()) { microphone }
    private var dictation: LiveDictation { Self.dictation }
    private var heartbeat: Task<Void, Never>?
    private var typer = PhraseTyper()
    private let tap = UIImpactFeedbackGenerator(style: .light)

    override func loadView() {
        inputView = ClickingInputView(frame: .zero, inputViewStyle: .keyboard)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Diagnostics.log("keyboard loaded, full access \(hasFullAccess), \(os_proc_available_memory() / 1_000_000) MB free")
        Self.microphone.attach(to: view)
        Self.microphone.onEnded = { reason in
            Task { await Self.dictation.fail(Self.explain(reason)) }
        }
        let controls = KeyboardControls(
            globe: needsInputModeSwitchKey ? { [weak self] button in self?.wireGlobe(button) } : nil,
            delete: { [weak self] in self?.press(typingGuess: false) { $0.deleteBackward() } },
            space: { [weak self] in self?.press(typingGuess: true) { $0.insertText(" ") } },
            newline: { [weak self] in self?.press(typingGuess: true) { $0.insertText("\n") } }
        )
        let host = UIHostingController(rootView: KeyboardView(dictation: dictation, hasFullAccess: hasFullAccess, controls: controls))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.heightAnchor.constraint(equalToConstant: 260),
        ])
        host.didMove(toParent: self)
        if hasFullAccess {
            dictation.warmUp()
            Self.microphone.prewarm()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Self.current = self
        typer = PhraseTyper()
        dictation.typePhrase = { [weak self] text, final in
            guard let self else { return }
            typer.show(text, final: final, in: ProxyTarget(proxy: textDocumentProxy))
        }
        dictation.startTyping = { [weak self] in self?.typer.startRecording() }
        dictation.cancelTyping = { [weak self] in
            guard let self else { return }
            typer.discardRecording(in: ProxyTarget(proxy: textDocumentProxy))
        }
        dictation.recordedForPolish = { [weak self] in
            guard let self else { return ("", "") }
            return (typer.recordedText, typer.contextBeforeRecording)
        }
        dictation.applyPolish = { [weak self] polished in
            guard let self else { return false }
            return typer.replaceRecording(with: polished, in: ProxyTarget(proxy: textDocumentProxy))
        }
        heartbeat?.cancel()
        heartbeat = Task { [dictation] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                Diagnostics.log("keyboard alive: \(dictation.modelState), \(os_proc_available_memory() / 1_000_000) MB free")
            }
        }
        guard hasFullAccess else { return }
        Task { [dictation] in await dictation.start() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        heartbeat?.cancel()
        heartbeat = nil
        guard Self.current === self else { return }
        Self.dictation.cancelPolish()
        Task { [weak self] in
            await Self.dictation.stop()
            guard Self.current == nil || Self.current === self else { return }
            Self.microphone.coolDown()
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        Diagnostics.log("keyboard memory warning, \(os_proc_available_memory() / 1_000_000) MB free")
    }

    private func press(typingGuess: Bool, _ key: (UITextDocumentProxy) -> Void) {
        UIDevice.current.playInputClick()
        tap.impactOccurred()
        dictation.cancelPolish()
        typer.flush(in: ProxyTarget(proxy: textDocumentProxy), typingGuess: typingGuess)
        key(textDocumentProxy)
    }

    private func wireGlobe(_ button: UIButton) {
        button.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
    }

    private static func explain(_ reason: String) -> String {
        if reason.contains("NotAllowedError") {
            return "Murmur can't use the microphone. Open the Murmur app once and allow the microphone."
        }
        Diagnostics.log("microphone ended: \(reason)")
        return "The microphone stopped. Tap to talk again."
    }
}

private final class ClickingInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

private struct ProxyTarget: TypingTarget {
    let proxy: UITextDocumentProxy

    var textBefore: String { proxy.documentContextBeforeInput ?? "" }
    var selection: String { proxy.selectedText ?? "" }

    func type(_ text: String) {
        proxy.insertText(text)
    }

    func deleteBackward() {
        proxy.deleteBackward()
    }
}
