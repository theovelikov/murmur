import Messages
import SwiftUI

final class MessagesViewController: MSMessagesAppViewController {
    private let dictation = MessagesDictation()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: MessagesView(dictation: dictation))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        dictation.warmUp()
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        dictation.insert = { conversation.insertText($0) }
        Task { await dictation.start() }
    }

    override func willResignActive(with conversation: MSConversation) {
        super.willResignActive(with: conversation)
        Task { await dictation.stop() }
    }
}
