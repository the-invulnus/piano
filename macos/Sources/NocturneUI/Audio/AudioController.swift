import AVFoundation
import CoreAudio
import Foundation
import NocturneCore
import NocturneDSP

struct AudioDiagnostics: Equatable {
    var samples: Int = 0
    var sampleRate: Double = 0
    var bufferFrames: Int = 0
    var outputName: String = "默认输出"

    var sampleRateLabel: String {
        sampleRate > 0 ? String(format: "%.1f kHz", sampleRate / 1000) : "—"
    }
}

@MainActor
final class AudioController {
    private let handle: OpaquePointer
    private var audioEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isStarted = false
    private(set) var diagnostics = AudioDiagnostics()

    init() {
        guard let handle = np_create() else {
            fatalError("Unable to allocate Nocturne DSP engine")
        }
        self.handle = handle
    }

    deinit {
        np_destroy(handle)
    }

    func start() throws -> AudioDiagnostics {
        if isStarted, audioEngine.isRunning {
            return diagnostics
        }

        if np_sample_count(handle) == 0 {
            guard let directory = ResourceLocator.audioDirectoryURL() else {
                throw AudioError.resourcesMissing
            }
            var errorBuffer = [CChar](repeating: 0, count: 512)
            let sampleCount = errorBuffer.withUnsafeMutableBufferPointer { buffer in
                np_load_directory(handle, directory.path, buffer.baseAddress, buffer.count)
            }
            guard sampleCount == 30 else {
                let message = errorBuffer.withUnsafeBufferPointer { buffer in
                    String(cString: buffer.baseAddress!)
                }
                throw AudioError.loadFailed(message.isEmpty ? "无法读取钢琴采样" : message)
            }
        }

        audioEngine.stop()
        audioEngine = AVAudioEngine()
        let hardwareFormat = audioEngine.outputNode.outputFormat(forBus: 0)
        let sampleRate = hardwareFormat.sampleRate >= 8_000 ? hardwareFormat.sampleRate : 48_000
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate,
            channels: 2
        ) else {
            throw AudioError.formatUnavailable
        }

        np_prepare(handle, sampleRate)
        np_set_profile(handle, Int32(SoundProfile.studio.rawValue))
        np_set_volume(handle, 0.72)

        let renderHandle = handle
        let node = AVAudioSourceNode(format: format) { isSilence, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            if buffers.count >= 2,
               let leftData = buffers[0].mData,
               let rightData = buffers[1].mData,
               buffers[0].mNumberChannels == 1,
               buffers[1].mNumberChannels == 1 {
                let left = leftData.assumingMemoryBound(to: Float.self)
                let right = rightData.assumingMemoryBound(to: Float.self)
                np_render_planar(renderHandle, left, right, Int32(frameCount))
            } else if let data = buffers.first?.mData {
                let interleaved = data.assumingMemoryBound(to: Float.self)
                np_render(renderHandle, interleaved, Int32(frameCount))
            }
            isSilence.pointee = false
            return noErr
        }

        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            audioEngine.detach(node)
            throw AudioError.startFailed(error.localizedDescription)
        }

        sourceNode = node
        isStarted = true
        let actualBufferFrames = Self.queryOutputBufferFrames(deviceID: audioEngine.outputNode.auAudioUnit.deviceID)
        diagnostics = AudioDiagnostics(
            samples: Int(np_sample_count(handle)),
            sampleRate: sampleRate,
            bufferFrames: actualBufferFrames,
            outputName: "macOS Core Audio · \(Int(hardwareFormat.channelCount))ch"
        )
        return diagnostics
    }

    private static func queryOutputBufferFrames(deviceID: AudioDeviceID) -> Int {
        guard deviceID != 0 else { return 0 }
        var frames: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &frames)
        return status == noErr ? Int(frames) : 0
    }

    func stop() {
        guard isStarted else { return }
        audioEngine.stop()
        isStarted = false
    }

    func noteOn(_ midi: Int, velocity: Float) {
        np_note_on(handle, Int32(midi), velocity)
    }

    func noteOff(_ midi: Int) {
        np_note_off(handle, Int32(midi))
    }

    func setSustain(_ down: Bool) {
        np_set_sustain(handle, down ? 1 : 0)
    }

    func setSostenuto(_ down: Bool) {
        np_set_sostenuto(handle, down ? 1 : 0)
    }

    func setSoft(_ down: Bool) {
        np_set_soft(handle, down ? 1 : 0)
    }

    func panic() {
        np_panic(handle)
    }

    func setProfile(_ profile: SoundProfile) {
        np_set_profile(handle, Int32(profile.rawValue))
    }

    func setVolume(_ volume: Float) {
        np_set_volume(handle, volume)
    }

    func setMetronome(_ settings: MetronomeSettings) {
        np_set_metronome(
            handle,
            settings.running ? 1 : 0,
            Float(settings.bpm),
            Int32(settings.signatureId),
            settings.subdivision ? 1 : 0,
            Int32(settings.toneId),
            settings.accent ? 1 : 0,
            Float(settings.volume)
        )
    }

    func metronomeState() -> MetronomeRuntimeState {
        var values = [Float](repeating: 0, count: 5)
        values.withUnsafeMutableBufferPointer { pointer in
            np_get_metronome_state(handle, pointer.baseAddress)
        }
        return MetronomeRuntimeState(
            running: values[0] > 0.5,
            pulseIndex: Int(values[1].rounded()),
            pulseFraction: Double(values[2]),
            swingIndex: Int(values[3].rounded()),
            swingFraction: Double(values[4])
        )
    }
}

enum AudioError: LocalizedError {
    case resourcesMissing
    case loadFailed(String)
    case formatUnavailable
    case startFailed(String)

    var errorDescription: String? {
        switch self {
        case .resourcesMissing:
            "找不到共享钢琴音源 shared/audio/piano"
        case let .loadFailed(message):
            message
        case .formatUnavailable:
            "无法创建双声道音频格式"
        case let .startFailed(message):
            "无法启动音频输出：\(message)"
        }
    }
}

struct MetronomeRuntimeState: Equatable {
    var running = false
    var pulseIndex = 0
    var pulseFraction = 0.0
    var swingIndex = 0
    var swingFraction = 0.0
}

@MainActor
final class MetronomeTicker: ObservableObject {
    @Published private(set) var state = MetronomeRuntimeState()
    private weak var audio: AudioController?
    private var timer: Timer?

    init(audio: AudioController) {
        self.audio = audio
    }

    func setActive(_ active: Bool) {
        if active {
            refresh()
            start()
        } else {
            stop()
            refresh()
        }
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard let audio else { return }
        let next = audio.metronomeState()
        if next != state {
            state = next
        }
    }

    deinit {
        timer?.invalidate()
    }
}
