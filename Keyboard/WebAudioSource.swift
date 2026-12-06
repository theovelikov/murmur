import AVFoundation
import WebKit

@MainActor
final class WebAudioSource: NSObject, AudioSource {
    var onEnded: (String) -> Void = { _ in }

    private let webView: WKWebView
    private var ready = false
    private var loaded = false
    private var prewarming = false
    private var starting: CheckedContinuation<Void, Error>?
    private var startDeadline: Task<Void, Never>?
    private var capturing = false
    private var heartbeat: Timer?
    private var onBuffer: BufferSink?
    private var onLevel: LevelSink?
    private var samplesReceived = 0
    private var captured = Data()
    private var loudness = LoudnessScale()

    private static let origin = URL(string: "https://murmur-keyboard.invalid/")

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakHandler(self), name: "capture")
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
    }

    func attach(to view: UIView) {
        if webView.superview !== view {
            view.addSubview(webView)
            view.sendSubviewToBack(webView)
        }
        guard !loaded || !ready else { return }
        reloadPage()
    }

    private func reloadPage() {
        loaded = true
        ready = false
        webView.loadHTMLString(Self.page, baseURL: Self.origin)
    }

    func prewarm() {
        guard !capturing else { return }
        prewarming = true
        if ready { webView.evaluateJavaScript("prewarmCapture(); 0") }
    }

    func coolDown() {
        prewarming = false
        guard !capturing else { return }
        webView.evaluateJavaScript("warm?.cleanup(); 0")
    }

    func start(format: AVAudioFormat, onBuffer: @escaping BufferSink, onLevel: @escaping LevelSink) async throws {
        settleStart(throwing: CancellationError())
        self.onBuffer = onBuffer
        self.onLevel = LevelMeter(onLevel).sink
        samplesReceived = 0
        captured = Data()
        capturing = true
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.webView.evaluateJavaScript("captureHeartbeat(); 0") }
        }
        startDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.ready = false
            self.loaded = false
            self.fail("the microphone did not start within 5 s")
            if self.webView.window != nil { self.reloadPage() }
        }
        try await withCheckedThrowingContinuation { continuation in
            starting = continuation
            if ready {
                begin()
            } else if !loaded {
                reloadPage()
            }
        }
    }

    func stop() {
        guard capturing else { return }
        settleStart(throwing: CancellationError())
        webView.evaluateJavaScript("stopCapture(); 0")
        end()
    }

    func finish() async {
        guard capturing else { return }
        settleStart(throwing: CancellationError())
        heartbeat?.invalidate()
        heartbeat = nil
        capturing = false
        _ = try? await webView.evaluateJavaScript("stopCapture(); 0")
        guard !capturing else { return }
        Diagnostics.log("web capture stopped after \(Double(samplesReceived) / 16_000) s of audio")
        let pcm = captured
        captured = Data()
        end()
        if !pcm.isEmpty, Preferences.saveDiagnosticAudio {
            Task.detached(priority: .utility) { Self.keep(pcm) }
        }
    }

    private nonisolated static func keep(_ pcm: Data) {
        var folder = URL.documentsDirectory.appending(path: "recordings")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        var wav = Data("RIFF".utf8)
        let little = { (value: UInt32) in withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        wav += little(UInt32(36 + pcm.count))
        wav += Data("WAVEfmt ".utf8) + little(16) + little(0x0001_0001) + little(16_000) + little(32_000) + little(0x0010_0002)
        wav += Data("data".utf8) + little(UInt32(pcm.count)) + pcm
        let name = Date.now.formatted(.iso8601.timeSeparator(.omitted).dateSeparator(.omitted))
        try? wav.write(to: folder.appending(path: "\(name).wav"))
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for old in files.sorted { $0.lastPathComponent > $1.lastPathComponent }.dropFirst(12) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func begin() {
        loudness = LoudnessScale()
        webView.evaluateJavaScript("startCapture(); 0") { [weak self] _, error in
            guard let error else { return }
            Task { @MainActor in
                guard let self else { return }
                self.ready = false
                self.loaded = false
                self.fail("start failed: \(error.localizedDescription)")
                if self.webView.window != nil { self.reloadPage() }
            }
        }
    }

    private func settleStart(throwing error: Error? = nil) {
        startDeadline?.cancel()
        startDeadline = nil
        guard let starting else { return }
        self.starting = nil
        if let error { starting.resume(throwing: error) } else { starting.resume() }
    }

    private func end() {
        heartbeat?.invalidate()
        heartbeat = nil
        capturing = false
        onBuffer = nil
        onLevel = nil
    }

    private func fail(_ reason: String) {
        guard capturing else { return }
        Diagnostics.log("web capture ended: \(reason)")
        settleStart(throwing: WebCaptureError(reason: reason))
        end()
        onEnded(reason)
    }

    fileprivate func handle(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            if capturing {
                begin()
            } else if prewarming {
                webView.evaluateJavaScript("prewarmCapture(); 0")
            }
        case "started":
            let opened = (message["openedMs"] as? NSNumber).map { ", mic opened in \($0) ms" } ?? ""
            Diagnostics.log("web capture started at \(message["sampleRate"] as? NSNumber ?? 0) Hz\(message["warm"] == nil ? "" : ", mic already warm")\(opened)")
            settleStart()
        case "audio":
            guard onBuffer != nil, let base64 = message["data"] as? String, let data = Data(base64Encoded: base64),
                  let buffer = Self.buffer(from: data)
            else { return }
            samplesReceived += Int(buffer.frameLength)
            captured.append(data)
            onLevel?(loudness.level(of: buffer))
            onBuffer?(buffer)
        case "interrupted", "failed":
            fail("\(type): \(message["reason"] as? String ?? "unknown")")
        default:
            break
        }
    }

    private static func buffer(from data: Data) -> AVAudioPCMBuffer? {
        let count = data.count / MemoryLayout<Int16>.size
        guard count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: SpeechEngine.format, frameCapacity: AVAudioFrameCount(count)),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        data.withUnsafeBytes { raw in
            for (index, sample) in raw.bindMemory(to: Int16.self).enumerated() {
                channel[index] = Float(sample) / 32_768
            }
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    private static let page = """
    <!doctype html><html><body><script>
    const targetRate = 16000;
    const post = message => window.webkit.messageHandlers.capture.postMessage(message);
    const encode = samples => {
      const bytes = new Uint8Array(samples.buffer, 0, samples.length * 2);
      let binary = '';
      for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      return btoa(binary);
    };
    let lastHeartbeat = performance.now();
    window.captureHeartbeat = () => { lastHeartbeat = performance.now(); };
    const prerollChunks = 15;
    const warmMs = 10000;
    const prewarmMs = 3000;
    let warm = null;
    let recording = false;
    window.stopCapture = () => {
      recording = false;
      if (!warm) return;
      clearTimeout(warm.closeTimer);
      warm.closeTimer = setTimeout(() => warm?.cleanup(), warmMs);
    };
    const openSession = async (asRecording) => {
      if (warm) {
        const track = warm.stream?.getAudioTracks?.()[0];
        const alive = !warm.sampleRate || (warm.context?.state === 'running' && track?.readyState === 'live');
        if (!alive) {
          warm.cleanup();
        } else {
          clearTimeout(warm.closeTimer);
          if (!asRecording) {
            if (!recording) warm.closeTimer = setTimeout(() => warm?.cleanup(), prewarmMs);
            return;
          }
          lastHeartbeat = performance.now();
          warm.startedAt = performance.now();
          warm.gotAudio = false;
          recording = true;
          if (!warm.sampleRate) return;
          for (const chunk of warm.preroll.splice(0)) {
            warm.gotAudio = true;
            post({ type: 'audio', data: encode(chunk) });
          }
          post({ type: 'started', sampleRate: warm.sampleRate, warm: true });
          return;
        }
      }
      const opening = performance.now();
      let stopping = false, stream, context, source, processor, sink, watchdog;
      const audioSession = navigator.audioSession;
      const previousType = audioSession?.type ?? 'auto';
      const session = { preroll: [], closeTimer: null, sampleRate: 0, stream: null, context: null, startedAt: 0, gotAudio: false };
      const cleanup = () => {
        if (stopping) return;
        stopping = true;
        recording = false;
        if (warm === session) warm = null;
        clearInterval(watchdog);
        clearTimeout(session.closeTimer);
        if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
        source?.disconnect();
        sink?.disconnect();
        stream?.getTracks().forEach(track => track.stop());
        if (context) {
          context.onstatechange = null;
          context.close().catch(() => {});
        }
        try { if (audioSession) audioSession.type = previousType; } catch (_) {}
      };
      session.cleanup = cleanup;
      const interrupted = reason => { if (!stopping) { const wasRecording = recording; cleanup(); if (wasRecording) post({ type: 'interrupted', reason }); } };
      warm = session;
      recording = asRecording;
      try {
        try { if (audioSession) audioSession.type = 'play-and-record'; } catch (_) {}
        stream = await navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false },
        });
        if (stopping) { stream.getTracks().forEach(track => track.stop()); return; }
        session.stream = stream;
        const track = stream.getAudioTracks()[0];
        if (track) track.onended = () => interrupted('track-ended');
        context = new AudioContext({ latencyHint: 'interactive' });
        session.context = context;
        await context.resume();
        if (stopping) { cleanup(); return; }
        session.sampleRate = context.sampleRate;
        processor = context.createScriptProcessor(1024, 1, 1);
        sink = context.createGain();
        sink.gain.value = 0;
        processor.connect(sink);
        sink.connect(context.destination);
        source = context.createMediaStreamSource(stream);
        source.connect(processor);
        context.onstatechange = () => { if (context.state !== 'running') interrupted('context-' + context.state); };
        if (audioSession) audioSession.onstatechange = () => { if (audioSession.state === 'interrupted') interrupted('audio-session-interrupted'); };
        lastHeartbeat = performance.now();
        session.startedAt = performance.now();
        watchdog = setInterval(() => {
          if (!recording) return;
          if (performance.now() - lastHeartbeat > 3000) interrupted('heartbeat-expired');
          else if (!session.gotAudio && performance.now() - session.startedAt > 2000) interrupted('no-audio');
        }, 500);
        const step = context.sampleRate / targetRate;
        let position = 0, sum = 0, count = 0;
        processor.onaudioprocess = event => {
          const input = event.inputBuffer.getChannelData(0);
          const output = new Int16Array(Math.ceil(input.length / step) + 1);
          let written = 0;
          for (const sample of input) {
            sum += sample; count += 1; position += 1;
            if (position >= step) {
              position -= step;
              output[written++] = Math.max(-1, Math.min(1, sum / count)) * 32767;
              sum = 0; count = 0;
            }
          }
          if (written === 0) return;
          const chunk = output.slice(0, written);
          if (recording) {
            session.gotAudio = true;
            post({ type: 'audio', data: encode(chunk) });
          } else {
            session.preroll.push(chunk);
            if (session.preroll.length > prerollChunks) session.preroll.shift();
          }
        };
        const openedMs = Math.round(performance.now() - opening);
        if (!recording) {
          clearTimeout(session.closeTimer);
          session.closeTimer = setTimeout(cleanup, prewarmMs);
          return;
        }
        session.startedAt = performance.now();
        post({ type: 'started', sampleRate: context.sampleRate, openedMs });
      } catch (error) {
        if (stopping) return;
        const wasRecording = recording;
        cleanup();
        if (wasRecording) post({ type: 'failed', reason: error.name + ': ' + error.message });
      }
    };
    window.prewarmCapture = () => openSession(false);
    window.startCapture = () => openSession(true);
    post({ type: 'ready' });
    </script></body></html>
    """
}

extension WebAudioSource: WKUIDelegate, WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Diagnostics.log("web content process terminated (capturing=\(capturing), inWindow=\(webView.window != nil))")
        ready = false
        loaded = false
        fail("web content process ended")
        if webView.window != nil {
            reloadPage()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Diagnostics.log("web view navigation failed: \(Diagnostics.describe(error))")
        ready = false
        loaded = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Diagnostics.log("web view provisional navigation failed: \(Diagnostics.describe(error))")
        ready = false
        loaded = false
    }
}

private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebAudioSource?

    init(_ target: WebAudioSource) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { target?.handle(message.body) }
    }
}

struct WebCaptureError: LocalizedError {
    let reason: String

    var errorDescription: String? { "The microphone stopped (\(reason))." }
}
