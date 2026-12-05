import AVFoundation
import Messages
import os
import SwiftUI

final class MessagesViewController: MSMessagesAppViewController {
    private let dictation = LiveDictation(delivery: .whenFinished, refreshSamples: 12_000, engine: SpeechEngine()) { MicrophoneSource() }

    override func viewDidLoad() {
        super.viewDidLoad()
        Diagnostics.log("drawer loaded")
        MicRelease.observe(as: .drawer) { [dictation] in
            Task { await dictation.stop() }
        }
        let host = UIHostingController(rootView: MessagesView(dictation: dictation))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        dictation.warmUp()
        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval: 5)
                Diagnostics.log("thread alive, \(os_proc_available_memory() / 1_000_000) MB free")
            }
        }
        Task { [dictation] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                Diagnostics.log("alive: \(dictation.modelState), \(os_proc_available_memory() / 1_000_000) MB free")
            }
        }
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        Diagnostics.log("drawer active")
        dictation.insert = { [dictation] text in
            conversation.insertText(text) { error in
                guard let error else { return }
                Diagnostics.log("insert failed: \(Diagnostics.describe(error))")
                Task { @MainActor in
                    UIPasteboard.general.string = text
                    dictation.report("Messages didn't take the text, so it's on your clipboard. Paste it.")
                }
            }
        }
        Task { [dictation] in
            if AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
            await dictation.start()
        }
    }

    override func willResignActive(with conversation: MSConversation) {
        super.willResignActive(with: conversation)
        Diagnostics.log("drawer resigning")
        Task { await dictation.stop() }
    }

    override func didResignActive(with conversation: MSConversation) {
        super.didResignActive(with: conversation)
        Diagnostics.log("drawer resigned")
    }

    override func willTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.willTransition(to: presentationStyle)
        Diagnostics.log("drawer style \(presentationStyle.rawValue)")
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        Diagnostics.log("memory warning, \(os_proc_available_memory() / 1_000_000) MB free")
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        Diagnostics.log("drawer hidden")
    }
}
