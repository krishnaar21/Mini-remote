import SwiftUI
import Speech
import AVFoundation

/**
 * Search on the TV, kept as simple as the Google TV app's keyboard: one box. What you type goes
 * into the box on the TV as you type it, and the keyboard's Search key presses Enter there (Roku
 * searches for it). The mic turns on Voice mode: what you say is typed and searched straight away.
 */
struct KeyboardSheet: View {
    @ObservedObject var vm: RemoteModel
    let accent: Color
    var openSearch = true
    var startVoice = false
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @StateObject private var voice = VoiceInput()
    @FocusState private var focused: Bool

    private func change(_ new: String) { vm.liveType(text, new); text = new }
    private func submit() { guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }; vm.submitSearch(text); dismiss() }
    /** Clears the whole box, on the phone and on the TV (not just what was typed from here). */
    private func clearAll() { if voice.on { voice.cancel() }; let n = text.count; text = ""; vm.clearTvBox(n) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
                SheetTitle(title: "Search", sub: caption).padding(.top, 28)
                HStack(spacing: 10) {
                    Group {
                        if voice.on {
                            HStack(spacing: 10) {
                                Circle().fill(voice.listening ? accent : T.muted).frame(width: 8, height: 8)
                                Text(voice.partial.isEmpty ? "Voice mode on…" : voice.partial).font(.system(size: 16)).foregroundStyle(T.ink).lineLimit(1)
                                Spacer()
                            }
                            .accessibilityElement(children: .combine)
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: "magnifyingglass").foregroundStyle(T.muted)
                                TextField("Search or type", text: Binding(get: { text }, set: { change($0) }))
                                    .focused($focused).submitLabel(.search).onSubmit { submit() }
                                    .foregroundStyle(T.ink).autocorrectionDisabled()
                                if !text.isEmpty {
                                    Button(action: clearAll) { Image(systemName: "xmark.circle.fill").foregroundStyle(T.muted) }
                                        .buttonStyle(.plain).accessibilityLabel("Clear")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14).frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.high))
                    // Empty box: the mic. Once something's typed it becomes Send, which runs the search.
                    let typed = !voice.on && !text.trimmingCharacters(in: .whitespaces).isEmpty
                    Button {
                        if typed { submit() } else if voice.on { voice.cancel() } else { focused = false; voice.start() }
                    } label: {
                        Image(systemName: typed ? "arrow.up" : (voice.on ? "xmark" : "mic.fill"))
                            .font(.system(size: typed ? 19 : 20, weight: typed ? .bold : .regular))
                            .foregroundStyle(typed ? Color(hex: Look.p.light ? 0xFFFFFF : 0x111111) : (voice.on ? accent : T.ink))
                            .frame(width: 54, height: 54).contentShape(Rectangle())
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(typed ? T.ink : T.high))
                    .animation(.easeOut(duration: 0.15), value: typed)
                    .accessibilityLabel(typed ? "Search" : (voice.on ? "Stop voice" : "Voice mode"))
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 24).padding(.bottom, Foot.margin)
        .fitSheet()
        .holdsPanel()
        .onAppear {
            if openSearch { vm.openTvSearch() }
            // Spoken words go into the box, are typed on the TV, and searched: no extra tap.
            voice.onFinal = { said in change(said.trimmingCharacters(in: .whitespaces)); voice.cancel(); submit() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if startVoice { voice.start() } else { focused = true } }
        }
        .onDisappear { voice.cancel() }
    }

    private var caption: String {
        if voice.on { return "Speak: it's searched when you stop." }
        if let e = voice.error { return e }
        return "Typed on the TV as you go. Send to search."
    }
}

/** Speech to text in the app (SFSpeechRecognizer), on the iPhone where possible. Keeps listening in Voice mode. */
@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var listening = false
    @Published private(set) var partial = ""
    @Published private(set) var error: String?
    var onFinal: (String) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer()
    /** Which listen() a callback belongs to; older ones are ignored. */
    private var gen = 0
    private var misses = 0

    func start() {
        error = nil
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else { self.error = "Speech recognition is off in Settings."; return }
                AVAudioApplication.requestRecordPermission { ok in
                    Task { @MainActor in
                        guard ok else { self.error = "Microphone access is off in Settings."; return }
                        self.on = true
                        self.listen()
                    }
                }
            }
        }
    }

    private func listen() {
        guard on, let rec = recognizer, rec.isAvailable else { error = "Speech isn't available right now."; on = false; return }
        stopAudio()
        gen += 1
        let mine = gen
        partial = ""
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            request = req
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
            engine.prepare()
            try engine.start()
            listening = true
            task = rec.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor in
                    guard let self, self.on, self.gen == mine else { return }
                    if let result {
                        self.misses = 0
                        self.partial = result.bestTranscription.formattedString
                        if result.isFinal {
                            let said = self.partial
                            self.partial = ""
                            if !said.isEmpty { self.onFinal(said) }
                            self.listen() // Voice mode: next phrase
                            return
                        }
                    }
                    if err != nil {
                        // Silence or a pause: finish this phrase and keep listening (unless it keeps failing).
                        let said = self.partial
                        self.partial = ""
                        if !said.isEmpty { self.onFinal(said); self.misses = 0 } else { self.misses += 1 }
                        if self.misses > 6 { self.error = "Didn't catch that. Tap the mic and try again."; self.cancel(); return }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        if self.gen == mine { self.listen() }
                    }
                }
            }
        } catch {
            self.error = "Couldn't listen. Try again."
            cancel()
        }
    }

    private func stopAudio() {
        gen += 1
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        listening = false
    }

    /** Leaves Voice mode; whatever was half heard is dropped. */
    func cancel() {
        on = false; misses = 0
        stopAudio()
        partial = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
