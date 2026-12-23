import AVFoundation

/// The default microphone as mono samples. Not AVAudioEngine: with AirPods it waits 3 s for a format
/// change that never comes (SetBluetoothAudioFormatAndWait in the system log).
final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Unavailable: Error {}
    private let session = AVCaptureSession()
    private let control = DispatchQueue(label: "Yapp microphone control")
    private let audio = DispatchQueue(label: "Yapp microphone audio")
    private let lock = NSLock()
    private var stopped = false
    private let onAudio: @Sendable (AVAudioPCMBuffer) -> Void

    init(onAudio: @escaping @Sendable (AVAudioPCMBuffer) -> Void) { self.onAudio = onAudio }

    /// Call at launch. The first use of audio in a process asks a system service for the installed audio
    /// components, and that service takes 2.5 s if macOS has to start it. Does not open the microphone.
    static func warmUp() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        Task.detached {
            let start = ContinuousClock.now
            guard let device = AVCaptureDevice.default(for: .audio) else { return log("no microphone at launch") }
            _ = try? AVCaptureDeviceInput(device: device)
            log("audio warmed up after \(ContinuousClock.now - start)")
        }
    }

    /// Returns once audio can arrive. Blocks its own queue, never the caller's thread.
    func start() async throws {
        began = .now
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            control.async { done.resume(with: Result { try self.open() }) }
        }
    }

    /// No audio is delivered after this returns, though closing takes a moment longer.
    func stop() {
        lock.withLock { stopped = true }
        control.async { self.session.stopRunning() }
    }

    /// Milliseconds since start() was called at each step of opening, for the log.
    private(set) var steps = ""
    private var began = ContinuousClock.now
    private func step(_ name: String) {
        steps += String(format: " %@=%.0f", name, (ContinuousClock.now - began) / .milliseconds(1))
    }

    private func open() throws {
        step("queue")
        guard let device = AVCaptureDevice.default(for: .audio) else { throw Unavailable() }
        step("device")
        let input = try AVCaptureDeviceInput(device: device), output = AVCaptureAudioDataOutput()
        step("input")
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: audio)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Unavailable() }
        session.addInput(input)
        session.addOutput(output)
        step("added")
        session.startRunning()
        step("running")
        guard session.isRunning else { throw Unavailable() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from: AVCaptureConnection) {
        let count = AVAudioFrameCount(sample.numSamples)
        guard count > 0, let rate = sample.formatDescription?.audioStreamBasicDescription?.mSampleRate,
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buffer.frameLength = count
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sample, at: 0, frameCount: Int32(count), into: buffer.mutableAudioBufferList) == noErr else { return }
        lock.withLock { if !stopped { onAudio(buffer) } }
    }
}

/// YappSpike --check-mic cold | warm: opens it the way a dictation does, three times, and reports
/// how long the main thread was stuck meanwhile. Shows the pill; the audio is discarded.
@MainActor func checkMicrophone(_ how: String) async throws {
    if how == "warm" { Microphone.warmUp(); try await Task.sleep(for: .seconds(4)) }
    let pill = Pill()
    for round in 1...3 {
        let start = ContinuousClock.now
        func now() -> Double { (ContinuousClock.now - start) / .milliseconds(1) }
        var stuck = 0.0
        let beat = Task {
            var last = now()
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)); stuck = max(stuck, now() - last); last = now() }
        }
        pill.show(on: nil) {}
        let shown = now(), phrase = Phrase()
        let listener = Listener(first: phrase) {}
        Task { try? await phrase.start { _ in } }
        let microphone = Microphone { listener.feed($0) }
        try await microphone.start()
        print(how, round, String(format: "| pill %.0f ready %.0f ms, main thread stuck at most %.0f |", shown, now(), stuck), microphone.steps)
        pill.state.phase = .listening
        try await Task.sleep(for: .seconds(1))
        beat.cancel(); microphone.stop(); phrase.cancel(); pill.hide()
        try await Task.sleep(for: .seconds(4))
    }
}
