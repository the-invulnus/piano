import Foundation

public enum Music {
    private static let sharpNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    private static let plainNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let solfegeNames = ["Do", "Do♯", "Re", "Re♯", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si"]

    public static func noteName(_ midi: Int) -> String {
        let clamped = min(max(midi, 0), 127)
        return "\(sharpNames[clamped % 12])\(clamped / 12 - 1)"
    }

    public static func plainNoteName(_ midi: Int) -> String {
        let clamped = min(max(midi, 0), 127)
        return "\(plainNames[clamped % 12])\(clamped / 12 - 1)"
    }

    public static func solfege(_ midi: Int) -> String {
        let clamped = min(max(midi, 0), 127)
        return solfegeNames[clamped % 12]
    }

    public static func isBlack(_ midi: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(midi % 12)
    }

    public static func clamp(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        min(max(value, lower), upper)
    }

    public static func formatClock(_ milliseconds: Double) -> String {
        let totalSeconds = max(0, Int((milliseconds / 1000).rounded()))
        return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}
