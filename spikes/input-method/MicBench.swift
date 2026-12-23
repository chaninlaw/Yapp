// Times three ways to open the default microphone. Audio is discarded.
// Runs with the recorder's bundle ID, which already has microphone permission: ./build.sh micbench
import AVFoundation
import CoreAudio

final class First: @unchecked Sendable {
    private let lock = NSLock(), start = ContinuousClock.now
    private var any: Duration?, sound: Duration?
    func got(_ samples: UnsafeBufferPointer<Float>) {
        let loud = samples.contains { abs($0) > 0.00001 }
        lock.withLock {
            any = any ?? (ContinuousClock.now - start)
            if loud { sound = sound ?? (ContinuousClock.now - start) }
        }
    }
    private var text = "", count = 0
    func note(_ line: String) { lock.withLock { text = line; count += 1 } }
    var notes: String { lock.withLock { "\(count) buffers, last \(text)" } }
    var elapsed: Duration { ContinuousClock.now - start }
    var both: (Duration?, Duration?) { lock.withLock { (any, sound) } }
    func wait() { for _ in 0..<200 where both.1 == nil { usleep(50_000) } }
}

func defaultInput() -> AudioDeviceID {
    var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return id
}

func engine(_ first: First) -> String {
    let engine = AVAudioEngine(), mic = engine.inputNode
    let node = first.elapsed
    mic.installTap(onBus: 0, bufferSize: 2048, format: mic.outputFormat(forBus: 0)) { buffer, _ in
        first.got(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
    let tap = first.elapsed
    try! engine.start()
    let started = first.elapsed
    first.wait()
    mic.removeTap(onBus: 0); engine.stop()
    return "node \(node) tap \(tap) started \(started)"
}

func device(_ first: First) -> String {
    let id = defaultInput()
    var proc: AudioDeviceIOProcID?
    AudioDeviceCreateIOProcIDWithBlock(&proc, id, nil) { _, input, _, _, _ in
        let buffer = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))[0]
        first.got(UnsafeBufferPointer(start: buffer.mData?.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / 4))
    }
    let status = AudioDeviceStart(id, proc)
    let started = first.elapsed
    first.wait()
    AudioDeviceStop(id, proc); AudioDeviceDestroyIOProcID(id, proc!)
    return "status \(status) started \(started)"
}

/// Microphone.swift, the class the input method uses.
func capture(_ first: First) -> String {
    let microphone = Microphone { buffer in
        first.got(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        first.note("\(buffer.format.sampleRate) Hz, \(buffer.frameLength) frames")
    }
    let opened = DispatchSemaphore(value: 0)
    Task.detached {
        do { try await microphone.start() } catch { print("FAILED", error) }
        opened.signal()
    }
    opened.wait()
    let started = first.elapsed
    first.wait()
    usleep(1_000_000)
    microphone.stop()
    return "started \(started) \(first.notes)"
}

@main enum Main {
    static func main() {
        setlinebuf(stdout)
        print("microphone:", AVCaptureDevice.default(for: .audio)?.localizedName ?? "none",
              "allowed:", AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        for round in 1...2 {
            for (name, open) in [("AVAudioEngine", engine), ("Core Audio device", device), ("AVCaptureSession", capture)] {
                let first = First(), detail = open(first), (any, sound) = first.both
                print(round, name, "| first buffer", any as Any, "| first sound", sound as Any, "|", detail)
                sleep(10) // let the headset return to playback mode
            }
        }
        // Reopened at once: what a second dictation right after the first would see.
        for _ in 0..<2 { let first = First(); _ = device(first); print("reopened at once | first sound", first.both.1 as Any); usleep(300_000) }
        print("end")
    }
}
