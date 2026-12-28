import Foundation

public struct SongNote: Codable, Equatable, Sendable {
    public let midi: Int
    public let beat: Double
    public let duration: Double
    public let velocity: Double?

    public init(midi: Int, beat: Double, duration: Double, velocity: Double?) {
        self.midi = midi
        self.beat = beat
        self.duration = duration
        self.velocity = velocity
    }

    public var effectiveVelocity: Float {
        Float(velocity ?? 0.74)
    }
}

public struct Song: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let composer: String
    public let era: String
    public let difficulty: String
    public let bpm: Int
    public let totalBeats: Double
    public let accent: String
    public let notes: [SongNote]

    public init(
        id: String,
        title: String,
        subtitle: String,
        composer: String,
        era: String,
        difficulty: String,
        bpm: Int,
        totalBeats: Double,
        accent: String,
        notes: [SongNote]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.composer = composer
        self.era = era
        self.difficulty = difficulty
        self.bpm = bpm
        self.totalBeats = totalBeats
        self.accent = accent
        self.notes = notes
    }

    public var durationSeconds: Double {
        totalBeats * 60.0 / Double(max(bpm, 1))
    }

    public var durationLabel: String {
        let total = Int(durationSeconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    public var beatsPerBar: Int {
        id == "fur-elise" ? 3 : 4
    }

    public var noteRange: ClosedRange<Int>? {
        guard let low = notes.map(\.midi).min(),
              let high = notes.map(\.midi).max() else {
            return nil
        }
        return low...high
    }

    public var noteRangeLabel: String {
        guard let range = noteRange else { return "—" }
        return "\(Music.plainNoteName(range.lowerBound))–\(Music.plainNoteName(range.upperBound))"
    }
}

public struct SongPlaybackEvent: Equatable, Sendable {
    public let beat: Double
    public let isNoteOn: Bool
    public let midi: Int
    public let velocity: Float

    public init(beat: Double, isNoteOn: Bool, midi: Int, velocity: Float) {
        self.beat = beat
        self.isNoteOn = isNoteOn
        self.midi = midi
        self.velocity = velocity
    }
}

public extension Song {
    var playbackEvents: [SongPlaybackEvent] {
        notes.flatMap { note in
            [
                SongPlaybackEvent(
                    beat: note.beat,
                    isNoteOn: true,
                    midi: note.midi,
                    velocity: note.effectiveVelocity
                ),
                SongPlaybackEvent(
                    beat: note.beat + max(note.duration, 0.08),
                    isNoteOn: false,
                    midi: note.midi,
                    velocity: 0
                ),
            ]
        }
        .sorted { lhs, rhs in
            if lhs.beat != rhs.beat { return lhs.beat < rhs.beat }
            if lhs.isNoteOn != rhs.isNoteOn { return !lhs.isNoteOn }
            return lhs.midi < rhs.midi
        }
    }
}
