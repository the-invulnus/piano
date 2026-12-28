import Foundation

public enum KeyLabelMode: Int, CaseIterable, Codable, Sendable, Identifiable {
    case noteNames = 0
    case cOnly = 1
    case solfege = 2
    case off = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .noteNames: "全部音名"
        case .cOnly: "仅标记 C"
        case .solfege: "唱名"
        case .off: "隐藏"
        }
    }
}

public enum SoundProfile: Int, CaseIterable, Codable, Sendable, Identifiable {
    case studio = 0
    case hall = 1
    case chamber = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .studio: "录音棚"
        case .hall: "音乐厅"
        case .chamber: "室内乐"
        }
    }

    public var english: String {
        switch self {
        case .studio: "STUDIO"
        case .hall: "CONCERT HALL"
        case .chamber: "CHAMBER"
        }
    }

    public var detail: String {
        switch self {
        case .studio: "紧致近场与清晰颗粒"
        case .hall: "宽阔厅堂与悠长余韵"
        case .chamber: "温暖木色与亲密自然"
        }
    }
}

public struct MetronomeSignature: Identifiable, Hashable, Sendable {
    public let id: Int
    public let label: String
    public let pulses: Int
    public let caption: String

    public init(id: Int, label: String, pulses: Int, caption: String) {
        self.id = id
        self.label = label
        self.pulses = pulses
        self.caption = caption
    }
}

public let metronomeSignatures: [MetronomeSignature] = [
    MetronomeSignature(id: 0, label: "2/4", pulses: 2, caption: "进行曲"),
    MetronomeSignature(id: 1, label: "3/4", pulses: 3, caption: "圆舞曲"),
    MetronomeSignature(id: 2, label: "4/4", pulses: 4, caption: "标准"),
    MetronomeSignature(id: 3, label: "6/8", pulses: 6, caption: "复合二拍"),
]

public enum MetronomeTone: Int, CaseIterable, Identifiable, Sendable {
    case wood = 0
    case electronic = 1

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .wood: "木鱼"
        case .electronic: "电子"
        }
    }
}

public let keyboardLowestMidi = 21
public let keyboardHighestMidi = 108
public let keyboardWhiteKeyCount = 52
public let minVisibleWhiteKeys = 8
public let maxVisibleWhiteKeys = 29
public let defaultVisibleWhiteKeys = 22
public let defaultKeyboardStartWhite: Float = 16

public let keyboardWhiteMidis: [Int] = (keyboardLowestMidi...keyboardHighestMidi)
    .filter { !Music.isBlack($0) }

public struct BlackKey: Identifiable, Hashable, Sendable {
    public let midi: Int
    public let anchorWhiteIndex: Int

    public var id: Int { midi }
}

public let keyboardBlackKeys: [BlackKey] = (keyboardLowestMidi...keyboardHighestMidi)
    .filter { Music.isBlack($0) }
    .compactMap { midi in
        let anchor = keyboardWhiteMidis.filter { $0 < midi }.count
        guard anchor > 0, anchor < keyboardWhiteMidis.count else { return nil }
        return BlackKey(midi: midi, anchorWhiteIndex: anchor)
    }

public struct KeyboardWindow: Equatable, Sendable {
    public var startWhite: Float
    public var visibleWhiteKeys: Float

    public init(startWhite: Float, visibleWhiteKeys: Float) {
        self.startWhite = startWhite
        self.visibleWhiteKeys = visibleWhiteKeys
    }
}

public func clampKeyboardWindow(startWhite: Float, visibleWhiteKeys: Float) -> KeyboardWindow {
    let visible = min(
        max(visibleWhiteKeys, Float(minVisibleWhiteKeys)),
        Float(maxVisibleWhiteKeys)
    )
    let maxStart = max(Float(keyboardWhiteKeyCount) - visible, 0)
    return KeyboardWindow(
        startWhite: min(max(startWhite, 0), maxStart),
        visibleWhiteKeys: visible
    )
}

public func transformKeyboardWindow(
    current: KeyboardWindow,
    zoom: Float,
    panWhiteKeys: Float,
    anchorFraction: Float
) -> KeyboardWindow {
    let safe = clampKeyboardWindow(
        startWhite: current.startWhite,
        visibleWhiteKeys: current.visibleWhiteKeys
    )
    let anchor = min(max(anchorFraction, 0), 1)
    let anchorWhite = safe.startWhite + safe.visibleWhiteKeys * anchor
    let targetVisible = safe.visibleWhiteKeys / max(zoom, 0.01)
    let targetStart = anchorWhite + panWhiteKeys - targetVisible * anchor
    return clampKeyboardWindow(startWhite: targetStart, visibleWhiteKeys: targetVisible)
}

public func keyboardRangeAt(startWhiteIndex: Int, visibleWhiteKeys: Int) -> ClosedRange<Int> {
    let visible = min(max(visibleWhiteKeys, minVisibleWhiteKeys), maxVisibleWhiteKeys)
    let start = min(max(startWhiteIndex, 0), keyboardWhiteKeyCount - visible)
    return keyboardWhiteMidis[start]...keyboardWhiteMidis[start + visible - 1]
}

public func keyboardRangeAt(startWhite: Float, visibleWhiteKeys: Float) -> ClosedRange<Int> {
    keyboardRangeAt(
        startWhiteIndex: Int(startWhite.rounded()),
        visibleWhiteKeys: Int(visibleWhiteKeys.rounded())
    )
}

public func keyboardRangeLabel(startWhiteIndex: Int, visibleWhiteKeys: Int) -> String {
    let range = keyboardRangeAt(
        startWhiteIndex: startWhiteIndex,
        visibleWhiteKeys: visibleWhiteKeys
    )
    return "\(Music.plainNoteName(range.lowerBound)) – \(Music.plainNoteName(range.upperBound))"
}

public func keyboardRangeLabel(startWhite: Float, visibleWhiteKeys: Float) -> String {
    keyboardRangeLabel(
        startWhiteIndex: Int(startWhite.rounded()),
        visibleWhiteKeys: Int(visibleWhiteKeys.rounded())
    )
}

public enum KeyboardInput {
    public static let bindings: [UInt16: Int] = [
        // Lower octave: Z S X D C V G B H N J M
        6: 0, 1: 1, 7: 2, 2: 3, 8: 4, 9: 5, 5: 6, 11: 7, 4: 8, 45: 9, 38: 10, 46: 11,
        // Upper octave: Q 2 W 3 E R 5 T 6 Y 7 U I 9 O 0 P [ - ] = \
        12: 12, 19: 13, 13: 14, 20: 15, 14: 16, 15: 17, 23: 18, 17: 19,
        22: 20, 16: 21, 26: 22, 32: 23, 34: 24, 25: 25, 31: 26, 29: 27,
        35: 28, 33: 29, 27: 30, 30: 31, 24: 32, 42: 33,
    ]

    public static let keyCapByOffset: [Int: String] = [
        0: "Z", 1: "S", 2: "X", 3: "D", 4: "C", 5: "V", 6: "G", 7: "B", 8: "H", 9: "N", 10: "J", 11: "M",
        12: "Q", 13: "2", 14: "W", 15: "3", 16: "E", 17: "R", 18: "5", 19: "T", 20: "6", 21: "Y", 22: "7", 23: "U",
        24: "I", 25: "9", 26: "O", 27: "0", 28: "P", 29: "[", 30: "-", 31: "]", 32: "=", 33: "\\",
    ]

    /// Anchors QWERTY mapping to a C key at or inside the visible range so Z is always C
    /// and S/D/G/H/J / 2/3/5/6/7 always align with black keys.
    public static func cAnchorMidi(for visibleRange: ClosedRange<Int>) -> Int {
        let lower = visibleRange.lowerBound
        let candidate: Int
        if lower % 12 == 0 {
            candidate = lower
        } else {
            let nextC = ((lower / 12) + 1) * 12
            if nextC <= visibleRange.upperBound - 11 {
                candidate = nextC
            } else {
                candidate = (lower / 12) * 12
            }
        }
        return min(max(candidate, 24), 96)
    }

    public static func midi(forKeyCode keyCode: UInt16, anchorMidi: Int) -> Int? {
        guard let offset = bindings[keyCode] else { return nil }
        let target = anchorMidi + offset
        guard (keyboardLowestMidi...keyboardHighestMidi).contains(target) else { return nil }
        return target
    }

    public static func keyCap(forMidi midi: Int, anchorMidi: Int) -> String? {
        keyCapByOffset[midi - anchorMidi]
    }
}
