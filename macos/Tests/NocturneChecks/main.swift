import Foundation
import NocturneCore
import NocturneDSP

private var failures = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        print("  ✓ \(message)")
    } else {
        failures += 1
        print("  ✗ \(message)")
    }
}

private func checkClose(_ lhs: Double, _ rhs: Double, _ message: String) {
    check(abs(lhs - rhs) < 0.0001, "\(message) (\(lhs) ≈ \(rhs))")
}

let projectRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()

print("Nocturne macOS checks")

let clamped = clampKeyboardWindow(startWhite: 90, visibleWhiteKeys: 3)
check(clamped.visibleWhiteKeys == 8, "keyboard clamps zoom to 8 white keys")
check(clamped.startWhite == 44, "keyboard clamps start to the last page")

let zoomed = transformKeyboardWindow(
    current: KeyboardWindow(startWhite: 16, visibleWhiteKeys: 22),
    zoom: 1.1,
    panWhiteKeys: 0,
    anchorFraction: 0.5
)
checkClose(Double(zoomed.visibleWhiteKeys), 20, "centered zoom changes visible range")
checkClose(Double(zoomed.startWhite), 17, "centered zoom preserves the center")

check(keyboardRangeLabel(startWhite: 16, visibleWhiteKeys: 22) == "C3 – C6", "range label at default")
check(keyboardRangeLabel(startWhite: 4, visibleWhiteKeys: 28) == "E1 – D5", "range label for E1–D5")

check(KeyboardInput.midi(forKeyCode: 6, anchorMidi: 48) == 48, "Z maps to anchor")
check(KeyboardInput.midi(forKeyCode: 1, anchorMidi: 48) == 49, "S maps to black key")
check(KeyboardInput.midi(forKeyCode: 46, anchorMidi: 48) == 59, "M maps to B")
check(KeyboardInput.midi(forKeyCode: 12, anchorMidi: 48) == 60, "Q maps to upper octave")
check(KeyboardInput.midi(forKeyCode: 42, anchorMidi: 48) == 81, "backslash maps to A")
check(KeyboardInput.midi(forKeyCode: 42, anchorMidi: 96) == nil, "out-of-range high key returns nil instead of clamping")
check(KeyboardInput.cAnchorMidi(for: 48...84) == 48, "C-anchor keeps C3 when visible range starts on C3")
check(KeyboardInput.cAnchorMidi(for: 50...86) == 60, "C-anchor snaps D3..D6 to C4")
check(KeyboardInput.cAnchorMidi(for: 21...48) == 24, "C-anchor snaps A0..C3 to C1")
check(KeyboardInput.keyCap(forMidi: 48, anchorMidi: 48) == "Z", "keyCap maps C3 to Z")
check(KeyboardInput.keyCap(forMidi: 49, anchorMidi: 48) == "S", "keyCap maps C#3 to S")

let songsURL = projectRoot.appendingPathComponent("shared/data/songs.json")
let songs = try SongLibrary.load(from: songsURL)
check(songs.count == 5, "shared songbook contains five songs")
if let anheqiao = songs.first(where: { $0.id == "anheqiao" }) {
    check(anheqiao.title == "安和桥", "Anheqiao is in the default library")
    check(anheqiao.bpm == 65, "Anheqiao tempo is 65 BPM")
    checkClose(anheqiao.totalBeats, 91.5, "Anheqiao duration beats")
    check(anheqiao.notes.count == 435, "Anheqiao has 435 notes")
} else {
    check(false, "Anheqiao exists")
}

if let engine = np_create() {
    defer { np_destroy(engine) }
    let audioDirectory = projectRoot.appendingPathComponent("shared/audio/piano")
    var error = [CChar](repeating: 0, count: 512)
    let count = error.withUnsafeMutableBufferPointer { buffer in
        np_load_directory(engine, audioDirectory.path, buffer.baseAddress, buffer.count)
    }
    check(count == 30, "shared native DSP loads 30 root samples")

    np_prepare(engine, 48_000)
    np_set_volume(engine, 0.72)
    np_set_profile(engine, 0)
    np_note_on(engine, 60, 0.78)

    let frames = 4096
    var buffer = [Float](repeating: 0, count: frames * 2)
    buffer.withUnsafeMutableBufferPointer { pointer in
        np_render(engine, pointer.baseAddress, Int32(frames))
    }
    let peak = buffer.map { abs($0) }.max() ?? 0
    check(peak > 0.001, "native DSP renders an audible first note (peak \(peak))")
    check(buffer.allSatisfy(\.isFinite), "native DSP output contains no NaN or infinity")

    np_note_off(engine, 60)
    np_set_metronome(engine, 1, 104, 3, 0, 0, 1, 1.0)
    np_set_metronome(engine, 0, 104, 2, 0, 0, 1, 1.0)
    np_set_sustain(engine, 1)
    np_set_sustain(engine, 0)
    np_panic(engine)
    buffer.withUnsafeMutableBufferPointer { pointer in
        np_render(engine, pointer.baseAddress, Int32(frames))
    }
} else {
    check(false, "native DSP engine creates")
}

if failures > 0 {
    print("\(failures) check(s) failed")
    exit(1)
}
print("All checks passed")
