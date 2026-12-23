// Records the sentences in sentences.txt, one file each, from a chosen microphone.
// Files stay on this Mac, outside the repo.
import AVFoundation
import CoreAudio
import SwiftUI

@MainActor @Observable
final class Session: NSObject, AVCaptureFileOutputRecordingDelegate {
    enum State { case idle, starting, recording, saving }
    let sentences: [String]
    let mics: [AVCaptureDevice]
    var index = 0
    var state = State.idle
    var problem: String?
    var micID: String { didSet { if micID != oldValue { connect() } } }
    private(set) var done: Set<Int> = []

    private let capture = AVCaptureSession()
    private let output = AVCaptureAudioFileOutput()
    private var player: AVAudioPlayer?

    override init() {
        let url = Bundle.main.url(forResource: "sentences", withExtension: "txt")!
        sentences = try! String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n").map(String.init)
        mics = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        // The built-in microphone starts fast and records at full quality.
        micID = (mics.first { $0.transportType == Int32(bitPattern: kAudioDeviceTransportTypeBuiltIn) }
            ?? AVCaptureDevice.default(for: .audio))?.uniqueID ?? ""
        super.init()
        capture.addOutput(output)
    }

    /// Set by build.sh, so a new sentence list never overwrites an older set's files.
    private let suffix = Bundle.main.object(forInfoDictionaryKey: "YappRecordingSuffix") as? String ?? ""

    var folder: URL {
        let kind = mics.first { $0.uniqueID == micID }.map(Self.kind) ?? "unknown"
        return URL.applicationSupportDirectory
            .appending(path: "YappSpike/recordings/\(kind)\(suffix)", directoryHint: .isDirectory)
    }
    var file: URL { folder.appending(path: String(format: "%02d.wav", index + 1)) }

    static func kind(_ mic: AVCaptureDevice) -> String {
        switch UInt32(bitPattern: mic.transportType) {
        case kAudioDeviceTransportTypeBuiltIn: "builtin"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "bluetooth"
        case kAudioDeviceTransportTypeUSB: "usb"
        default: "other"
        }
    }

    func open() async {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            problem = "Allow the microphone in System Settings > Privacy & Security, then reopen."
            return
        }
        connect()
    }

    private func connect() {
        problem = nil
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            capture.beginConfiguration()
            for input in capture.inputs { capture.removeInput(input) }
            guard let mic = mics.first(where: { $0.uniqueID == micID }) else {
                capture.commitConfiguration()
                return problem = "No microphone found."
            }
            capture.addInput(try AVCaptureDeviceInput(device: mic))
            capture.commitConfiguration()
            if !capture.isRunning { capture.startRunning() }
        } catch { problem = error.localizedDescription }
        refresh()
    }

    private func refresh() {
        done = Set(sentences.indices.filter {
            FileManager.default.fileExists(
                atPath: folder.appending(path: String(format: "%02d.wav", $0 + 1)).path)
        })
    }

    func toggle() {
        switch state {
        case .idle:
            guard problem == nil else { return }
            player?.stop()
            try? FileManager.default.removeItem(at: file)
            state = .starting
            output.startRecording(to: file, outputFileType: .wav, recordingDelegate: self)
        case .recording:
            state = .saving
            Task {
                try? await Task.sleep(for: .milliseconds(300)) // keep the last syllable
                output.stopRecording()
            }
        case .starting, .saving: break
        }
    }

    func play() {
        player = try? AVAudioPlayer(contentsOf: file)
        player?.play()
    }

    func move(_ step: Int) {
        guard state == .idle else { return }
        index = min(max(index + step, 0), sentences.count - 1)
    }

    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput, didStartRecordingTo url: URL, from: [AVCaptureConnection]
    ) { Task { @MainActor in state = .recording } }

    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
        from: [AVCaptureConnection], error: (any Error)?
    ) {
        let message = error?.localizedDescription
        Task { @MainActor in
            state = .idle
            problem = message
            refresh()
        }
    }
}

struct RecorderView: View {
    @State var session = Session()

    var body: some View {
        VStack(spacing: 20) {
            Picker("ไมค์", selection: $session.micID) {
                ForEach(session.mics, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
            .disabled(session.state != .idle)
            Text("ประโยค \(session.index + 1) / \(session.sentences.count) · อัดแล้ว \(session.done.count)")
                .foregroundStyle(.secondary)
            Text(session.sentences[session.index])
                .font(.title).multilineTextAlignment(.center).frame(minHeight: 80)
            Text(status).font(.headline)
                .foregroundStyle(session.state == .recording ? .red : .secondary)
            HStack {
                Button("ก่อนหน้า") { session.move(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("ฟัง") { session.play() }
                    .disabled(!session.done.contains(session.index) || session.state != .idle)
                Button(session.state == .recording ? "หยุด" : "อัด") { session.toggle() }
                    .keyboardShortcut(.space, modifiers: []).buttonStyle(.borderedProminent)
                Button("ถัดไป") { session.move(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            if let problem = session.problem { Text(problem).foregroundStyle(.red) }
        }
        .padding(28).frame(width: 620)
        .task { await session.open() }
    }

    var status: String {
        switch session.state {
        case .idle: session.done.contains(session.index) ? "✓ อัดแล้ว (อัดทับได้)" : "กด Space เพื่ออัด"
        case .starting: "รอไมค์…"
        case .recording: "● พูดได้เลย กด Space เมื่อจบ"
        case .saving: "กำลังบันทึก…"
        }
    }
}

@main
struct RecorderApp: App {
    var body: some Scene {
        Window("Yapp Recorder", id: "main") { RecorderView() }.windowResizability(.contentSize)
    }
}
