import AVFAudio
import Speech
import SwiftUI

struct DictateButton: View {
    @Binding var text: String
    var meeting = false
    @State private var presented = false
    var body: some View {
        Button("Dictate", systemImage: "mic") { presented = true }
            .font(.headline).frame(minHeight: 44)
            .sheet(isPresented: $presented) {
                DictationSheet(meeting: meeting) { transcript in
                    text += (text.cleaned.isEmpty ? "" : "\n") + transcript
                }
            }
    }
}

/// Keeps partial transcripts in memory until the speaker accepts the draft.
/// No file recording or remote speech fallback.
@MainActor @Observable
private final class SpeechInput {
    var words = ""
    var recording = false
    var requesting = false
    var message: String?
    var limit: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var generation = UUID()
    private var ownsSession = false
    private var tapped = false

    func start(language: String) {
        guard !requesting, !recording else { return }
        let id = UUID()
        generation = id
        requesting = true
        message = nil
        Task { [self] in
            guard let service = SFSpeechRecognizer(locale: Locale(identifier: language)),
                  service.supportsOnDeviceRecognition else {
                message = "This language needs on-device speech recognition. Try another language or type instead."
                requesting = false
                return
            }
            let allowed = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
            guard generation == id else { return }
            guard allowed, await AVAudioApplication.requestRecordPermission() else {
                guard generation == id else { return }
                requesting = false
                message = "Turn on Microphone and Speech Recognition in iPhone Settings to dictate, or type instead."
                return
            }
            guard generation == id else { return }
            requesting = false
            guard UIApplication.shared.applicationState == .active, service.isAvailable,
                  service.supportsOnDeviceRecognition else {
                message = "On-device dictation is unavailable. Try again with ClawLens open."
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement)
                try session.setActive(true)
                ownsSession = true
                let audio = AVAudioEngine()
                engine = audio
                let input = audio.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    stop()
                    message = "A microphone isn’t available. Type instead or try again."
                    return
                }
                let buffer = SFSpeechAudioBufferRecognitionRequest()
                buffer.requiresOnDeviceRecognition = true
                buffer.shouldReportPartialResults = true
                request = buffer
                recognizer = service
                let prefix = words.isEmpty ? "" : words + "\n"
                recognition = service.recognitionTask(with: buffer) { [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let isFinished = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        if let text, !text.cleaned.isEmpty { self.words = prefix + text }
                        if failed || isFinished {
                            self.stop()
                            if failed { self.message = "Dictation stopped. Check the text or type a correction." }
                        }
                    }
                }
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { audio, _ in buffer.append(audio) }
                tapped = true
                audio.prepare()
                try audio.start()
                recording = true
                limit = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(55))
                    if !Task.isCancelled, self?.generation == id { self?.stop() }
                }
            } catch {
                stop()
                message = "Couldn’t start on-device dictation. Close other audio apps or type instead."
            }
        }
    }

    func stop() {
        generation = UUID()
        limit?.cancel()
        limit = nil
        requesting = false
        recording = false
        engine?.stop()
        if tapped { engine?.inputNode.removeTap(onBus: 0) }
        tapped = false
        request?.endAudio()
        recognition?.cancel()
        recognition = nil
        request = nil
        engine = nil
        recognizer = nil
        if ownsSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsSession = false
        }
    }
}

private struct DictationSheet: View {
    let meeting: Bool
    let append: (String) -> Void
    @State private var input = SpeechInput()
    @State private var consent = false
    @State private var language = SFSpeechRecognizer()?.locale.identifier ?? Locale.current.identifier
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationStack {
            Form {
                if meeting {
                    Toggle("Everyone agrees to transcription", isOn: $consent)
                        .disabled(input.recording || input.requesting)
                }
                Section {
                    Picker("Language", selection: $language) {
                        ForEach(SFSpeechRecognizer.supportedLocales().map(\.identifier).sorted(), id: \.self) { code in
                            Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                        }
                    }.disabled(input.recording || input.requesting)
                    if input.recording {
                        Button("Stop listening", systemImage: "stop.circle.fill") { input.stop() }
                            .foregroundStyle(.red).font(.headline)
                    } else if input.requesting {
                        ProgressView("Checking permissions")
                    } else {
                        Button("Start listening", systemImage: "mic.fill") { input.start(language: language) }
                            .disabled(meeting && !consent)
                    }
                    if let message = input.message { Text(message).font(.footnote) }
                } header: { Text(input.recording ? "Listening now" : "On this iPhone") } footer: {
                    Text("Up to 55 seconds per take. No audio is saved. Review the text before adding it to your draft.")
                }
                Section("Transcript") {
                    TextField("Your words will appear here", text: $input.words, axis: .vertical)
                        .lineLimit(5...16).disabled(input.recording || input.requesting)
                }
            }.navigationTitle("Dictate").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { input.stop(); dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use text") { append(input.words.cleaned); dismiss() }
                            .disabled(input.words.cleaned.isEmpty || input.recording || input.requesting)
                    }
                }
                .interactiveDismissDisabled(input.recording || !input.words.isEmpty)
                .onDisappear { input.stop() }
                .onChange(of: phase) { _, new in
                    if new == .background || (new != .active && input.recording) { input.stop() }
                }
                .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
                    if input.recording { input.stop() }
                }
        }
    }
}
