import AppKit
import Combine
import Foundation
import NocturneCore

enum AppSection: String, CaseIterable, Identifiable {
    case play
    case metronome
    case songs
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .play: "演奏台"
        case .metronome: "节拍器"
        case .songs: "示范曲库"
        case .settings: "设置"
        }
    }

    var english: String {
        switch self {
        case .play: "PERFORMANCE"
        case .metronome: "METRONOME"
        case .songs: "SONGBOOK"
        case .settings: "SETTINGS"
        }
    }

    var systemImage: String {
        switch self {
        case .play: "pianokeys"
        case .metronome: "timer"
        case .songs: "music.note.list"
        case .settings: "gearshape"
        }
    }
}

enum EnginePhase: Equatable {
    case loading
    case ready
    case error
}

struct MetronomeSettings: Equatable, Sendable {
    var bpm = 104
    var signatureId = 2
    var subdivision = false
    var toneId = 0
    var accent = true
    var volume = 1.0
    var running = false

    var signature: MetronomeSignature {
        metronomeSignatures.first { $0.id == signatureId } ?? metronomeSignatures[2]
    }

    var tone: MetronomeTone {
        MetronomeTone(rawValue: toneId) ?? .wood
    }
}

@MainActor
final class PianoStore: ObservableObject {
    @Published var section: AppSection = .play
    @Published private(set) var sidebarCollapsed = false

    @Published private(set) var enginePhase: EnginePhase = .loading
    @Published private(set) var engineMessage = "正在准备音源…"
    @Published private(set) var diagnostics = AudioDiagnostics()

    @Published private(set) var userActiveNotes: Set<Int> = []
    @Published private(set) var songActiveNotes: Set<Int> = []
    @Published private(set) var sustainedNotes: Set<Int> = []
    @Published private(set) var activeNotes: Set<Int> = []
    @Published private(set) var activeVelocity: Float = 0
    @Published private(set) var lastActiveMidi: Int?

    @Published private(set) var sustainOn = false
    @Published private(set) var sustainLatched = false
    @Published private(set) var sostenutoOn = false
    @Published private(set) var sostenutoLatched = false
    @Published private(set) var softOn = false
    @Published private(set) var softLatched = false

    @Published private(set) var profile: SoundProfile = .studio
    @Published private(set) var volume = 0.72
    @Published private(set) var baseVelocity = 0.72
    @Published private(set) var dynamicVelocityEnabled = true
    @Published private(set) var hapticsEnabled = true
    @Published private(set) var keyLabelMode: KeyLabelMode = .noteNames
    @Published private(set) var showKeyboardHints = true

    @Published private(set) var keyboardStartWhite: Float = defaultKeyboardStartWhite
    @Published private(set) var keyboardVisibleWhiteKeys: Float = Float(defaultVisibleWhiteKeys)

    @Published private(set) var metronome = MetronomeSettings()
    @Published private(set) var tapFeedbackCount = 0

    @Published private(set) var songs: [Song] = []
    @Published private(set) var songLoadError: String?
    @Published private(set) var playingSong: Song?
    @Published private(set) var songProgress = 0.0
    @Published private(set) var songPaused = false
    @Published private(set) var songSpeed = 1.0
    @Published private(set) var songLoopEnabled = false

    let metronomeTicker: MetronomeTicker
    weak var mainWindow: NSWindow?

    private let audio: AudioController
    private let defaults: UserDefaults
    private var started = false
    private var audioStartTask: Task<Void, Never>?

    private var userHeld: [Int: Int] = [:]
    private var songHeld: Set<Int> = []
    private var songLocalHeld: Set<Int> = []
    private var sustainHeldNotes: Set<Int> = []
    private var sostenutoCapturedNotes: Set<Int> = []

    private var songTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    private var currentSongToken = UUID()
    private var songResumeBeat = 0.0
    private var songSegmentStartTime: ContinuousClock.Instant = .now
    private var songSegmentStartBeat = 0.0

    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var physicalNotes: [UInt16: Int] = [:]
    private var sustainSpaceHeld = false
    private var sustainPointerHeld = false
    private var sustainPressedAt = 0.0
    private var sostenutoPointerHeld = false
    private var sostenutoPressedAt = 0.0
    private var softPointerHeld = false
    private var softPressedAt = 0.0
    private var softShiftHeld = false

    private var tapTimes: [Double] = []
    private var lastTapAt = 0.0
    private var tapResetTask: Task<Void, Never>?

    static let supportedSongSpeeds: [Double] = [0.5, 0.75, 1.0, 1.25]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.audio = AudioController()
        self.metronomeTicker = MetronomeTicker(audio: audio)

        let savedWindow = clampKeyboardWindow(
            startWhite: Float(defaults.object(forKey: Keys.keyboardStartWhite) as? Double ?? Double(defaultKeyboardStartWhite)),
            visibleWhiteKeys: Float(defaults.object(forKey: Keys.keyboardVisibleWhiteKeys) as? Double ?? Double(defaultVisibleWhiteKeys))
        )
        keyboardStartWhite = savedWindow.startWhite
        keyboardVisibleWhiteKeys = savedWindow.visibleWhiteKeys
        profile = SoundProfile(rawValue: defaults.integer(forKey: Keys.profile)) ?? .studio
        volume = defaults.object(forKey: Keys.volume) as? Double ?? 0.72
        baseVelocity = defaults.object(forKey: Keys.baseVelocity) as? Double ?? 0.72
        dynamicVelocityEnabled = defaults.object(forKey: Keys.dynamicVelocity) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Keys.haptics) as? Bool ?? true
        keyLabelMode = KeyLabelMode(rawValue: defaults.integer(forKey: Keys.keyLabelMode)) ?? .noteNames
        showKeyboardHints = defaults.object(forKey: Keys.showKeyboardHints) as? Bool ?? true
        sidebarCollapsed = defaults.object(forKey: Keys.sidebarCollapsed) as? Bool ?? false
        metronome = MetronomeSettings(
            bpm: defaults.object(forKey: Keys.metronomeBpm) as? Int ?? 104,
            signatureId: defaults.object(forKey: Keys.metronomeSignature) as? Int ?? 2,
            subdivision: defaults.object(forKey: Keys.metronomeSubdivision) as? Bool ?? false,
            toneId: defaults.object(forKey: Keys.metronomeTone) as? Int ?? 0,
            accent: defaults.object(forKey: Keys.metronomeAccent) as? Bool ?? true,
            volume: min(max(defaults.object(forKey: Keys.metronomeVolume) as? Double ?? 1.0, 0), 1.5),
            running: false
        )
        do {
            songs = try SongLibrary.bundled()
        } catch {
            songLoadError = error.localizedDescription
        }
    }

    func start() {
        guard !started else { return }
        started = true
        installInputMonitors()
        syncMetronomeTicker()
        initializeAudio()
    }

    /// Fires after a published mutation has been applied, on the main run loop.
    func changes(_ handler: @escaping () -> Void) -> AnyCancellable {
        objectWillChange
            .receive(on: RunLoop.main)
            .sink { _ in handler() }
    }

    func navigate(to target: AppSection) {
        guard target != section else { return }
        if section == .play, target != .play {
            releaseAllUserNotes()
            releaseTransientInputs()
            clearPedals()
        }
        section = target
        syncMetronomeTicker()
    }

    func toggleSidebar() {
        setSidebarCollapsed(!sidebarCollapsed)
    }

    func setSidebarCollapsed(_ collapsed: Bool) {
        guard sidebarCollapsed != collapsed else { return }
        sidebarCollapsed = collapsed
        defaults.set(collapsed, forKey: Keys.sidebarCollapsed)
    }

    func handleResignActive() {
        releaseAllUserNotes()
        releaseTransientInputs()
        clearPedals()
    }

    func shutdown() {
        keyMonitor.map(NSEvent.removeMonitor)
        flagsMonitor.map(NSEvent.removeMonitor)
        keyMonitor = nil
        flagsMonitor = nil
        audioStartTask?.cancel()
        tapResetTask?.cancel()
        stopSong()
        releaseAllUserNotes()
        clearPedals()
        audio.panic()
        audio.stop()
        metronomeTicker.stop()
    }

    // MARK: - Audio lifecycle

    func initializeAudio() {
        audioStartTask?.cancel()
        enginePhase = .loading
        engineMessage = "正在准备音源…"
        audioStartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled, let self else { return }
            do {
                let diagnostics = try self.audio.start()
                self.diagnostics = diagnostics
                self.engineMessage = "SALAMANDER · \(diagnostics.samples)"
                self.enginePhase = .ready
                self.pushAllSettings()
            } catch {
                self.enginePhase = .error
                self.engineMessage = error.localizedDescription
            }
        }
    }

    func retryAudio() {
        audio.panic()
        initializeAudio()
    }

    private func pushAllSettings() {
        audio.setProfile(profile)
        audio.setVolume(Float(volume))
        audio.setMetronome(metronome)
        updateSustain()
        updateSostenuto()
        updateSoft()
    }

    private var canPlay: Bool {
        enginePhase == .ready
    }

    // MARK: - Notes

    func userNoteOn(_ midi: Int, velocity: Float, haptic: Bool = false) {
        guard canPlay, (keyboardLowestMidi...keyboardHighestMidi).contains(midi) else { return }
        let count = userHeld[midi] ?? 0
        userHeld[midi] = count + 1
        sustainHeldNotes.remove(midi)
        if count == 0, !songHeld.contains(midi) {
            audio.noteOn(midi, velocity: velocity)
        }
        lastActiveMidi = midi
        activeVelocity = velocity
        refreshActiveNotes()
        if haptic, hapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }

    func userNoteOff(_ midi: Int) {
        guard let count = userHeld[midi] else { return }
        if count > 1 {
            userHeld[midi] = count - 1
            return
        }
        userHeld.removeValue(forKey: midi)
        if !songHeld.contains(midi) {
            audio.noteOff(midi)
            if sustainOn {
                sustainHeldNotes.insert(midi)
            }
        }
        refreshActiveNotes()
    }

    func releaseAllUserNotes() {
        let notes = Array(userHeld.keys)
        userHeld.removeAll()
        for midi in notes where !songHeld.contains(midi) {
            audio.noteOff(midi)
            if sustainOn {
                sustainHeldNotes.insert(midi)
            }
        }
        refreshActiveNotes()
    }

    private func refreshActiveNotes() {
        let nextUser = Set(userHeld.keys)
        let nextSong = songHeld
        let nextActive = nextUser.union(nextSong)
        let nextSustained = sustainHeldNotes.union(sostenutoCapturedNotes).subtracting(nextActive)

        if userActiveNotes != nextUser {
            userActiveNotes = nextUser
        }
        if songActiveNotes != nextSong {
            songActiveNotes = nextSong
        }
        if activeNotes != nextActive {
            activeNotes = nextActive
        }
        if sustainedNotes != nextSustained {
            sustainedNotes = nextSustained
        }
    }

    // MARK: - Pedals (unified tap-to-latch + hold-to-momentary on all 3)

    func sustainPointerDown() {
        guard canPlay else { return }
        sustainPressedAt = ProcessInfo.processInfo.systemUptime
        sustainPointerHeld = true
        updateSustain()
    }

    func sustainPointerUp(inside: Bool = true) {
        let elapsed = ProcessInfo.processInfo.systemUptime - sustainPressedAt
        sustainPointerHeld = false
        if inside {
            if sustainLatched {
                sustainLatched = false
            } else if elapsed < 0.28 {
                sustainLatched = true
            }
        }
        updateSustain()
    }

    func toggleSustainLatch() {
        guard canPlay else { return }
        sustainLatched.toggle()
        updateSustain()
    }

    func clearSustain() {
        sustainLatched = false
        sustainPointerHeld = false
        sustainSpaceHeld = false
        updateSustain()
    }

    private func updateSustain() {
        let next = sustainLatched || sustainPointerHeld || sustainSpaceHeld
        guard next != sustainOn else { return }
        sustainOn = next
        if !next {
            sustainHeldNotes.removeAll()
            refreshActiveNotes()
        }
        if canPlay { audio.setSustain(next) }
    }

    func sostenutoPointerDown() {
        guard canPlay else { return }
        sostenutoPressedAt = ProcessInfo.processInfo.systemUptime
        sostenutoPointerHeld = true
        updateSostenuto()
    }

    func sostenutoPointerUp(inside: Bool = true) {
        let elapsed = ProcessInfo.processInfo.systemUptime - sostenutoPressedAt
        sostenutoPointerHeld = false
        if inside {
            if sostenutoLatched {
                sostenutoLatched = false
            } else if elapsed < 0.28 {
                sostenutoLatched = true
            }
        }
        updateSostenuto()
    }

    func toggleSostenutoLatch() {
        guard canPlay else { return }
        sostenutoLatched.toggle()
        updateSostenuto()
    }

    private func updateSostenuto() {
        let next = sostenutoPointerHeld || sostenutoLatched
        guard next != sostenutoOn else { return }
        sostenutoOn = next
        if next {
            sostenutoCapturedNotes = activeNotes
        } else {
            sostenutoCapturedNotes.removeAll()
        }
        refreshActiveNotes()
        if canPlay { audio.setSostenuto(next) }
    }

    func softPointerDown() {
        guard canPlay else { return }
        softPressedAt = ProcessInfo.processInfo.systemUptime
        softPointerHeld = true
        updateSoft()
    }

    func softPointerUp(inside: Bool = true) {
        let elapsed = ProcessInfo.processInfo.systemUptime - softPressedAt
        softPointerHeld = false
        if inside {
            if softLatched {
                softLatched = false
            } else if elapsed < 0.28 {
                softLatched = true
            }
        }
        updateSoft()
    }

    func toggleSoftLatch() {
        guard canPlay else { return }
        softLatched.toggle()
        updateSoft()
    }

    private func updateSoft() {
        let next = softPointerHeld || softShiftHeld || softLatched
        guard next != softOn else { return }
        softOn = next
        if canPlay { audio.setSoft(next) }
    }

    func clearPedals() {
        sustainLatched = false
        sustainPointerHeld = false
        sustainSpaceHeld = false
        sostenutoPointerHeld = false
        sostenutoLatched = false
        softPointerHeld = false
        softShiftHeld = false
        softLatched = false
        sustainOn = false
        sostenutoOn = false
        softOn = false
        sustainHeldNotes.removeAll()
        sostenutoCapturedNotes.removeAll()
        refreshActiveNotes()
        if canPlay {
            audio.setSustain(false)
            audio.setSostenuto(false)
            audio.setSoft(false)
        }
    }

    func panic() {
        stopSong()
        releaseAllUserNotes()
        clearPedals()
        audio.panic()
    }

    func stopEverything() {
        stopSong()
        releaseAllUserNotes()
        clearPedals()
        if metronome.running {
            updateMetronome { $0.running = false }
        }
        audio.panic()
    }

    // MARK: - Sound & Display Preferences

    func setProfile(_ profile: SoundProfile) {
        guard self.profile != profile else { return }
        self.profile = profile
        defaults.set(profile.rawValue, forKey: Keys.profile)
        if canPlay { audio.setProfile(profile) }
    }

    func setVolume(_ value: Double) {
        let next = min(max(value, 0), 1)
        guard abs(next - volume) > 0.0001 else { return }
        volume = next
        defaults.set(next, forKey: Keys.volume)
        if canPlay { audio.setVolume(Float(next)) }
    }

    func setBaseVelocity(_ value: Double) {
        let next = min(max(value, 0.35), 1)
        guard abs(next - baseVelocity) > 0.0001 else { return }
        baseVelocity = next
        defaults.set(next, forKey: Keys.baseVelocity)
    }

    func setDynamicVelocityEnabled(_ enabled: Bool) {
        guard dynamicVelocityEnabled != enabled else { return }
        dynamicVelocityEnabled = enabled
        defaults.set(enabled, forKey: Keys.dynamicVelocity)
    }

    func setHapticsEnabled(_ enabled: Bool) {
        guard hapticsEnabled != enabled else { return }
        hapticsEnabled = enabled
        defaults.set(enabled, forKey: Keys.haptics)
    }

    func setKeyLabelMode(_ mode: KeyLabelMode) {
        guard keyLabelMode != mode else { return }
        keyLabelMode = mode
        defaults.set(mode.rawValue, forKey: Keys.keyLabelMode)
    }

    func setShowKeyboardHints(_ enabled: Bool) {
        guard showKeyboardHints != enabled else { return }
        showKeyboardHints = enabled
        defaults.set(enabled, forKey: Keys.showKeyboardHints)
    }

    func resetAllSettings() {
        setProfile(.studio)
        setVolume(0.72)
        setBaseVelocity(0.72)
        setDynamicVelocityEnabled(true)
        setHapticsEnabled(true)
        setKeyLabelMode(.noteNames)
        setShowKeyboardHints(true)
        resetKeyboardWindow()
        setMetronomeVolume(1.0)
    }

    // MARK: - Keyboard window

    func transformKeyboardWindow(zoom: Float, panWhiteKeys: Float, anchorFraction: Float) {
        let next = NocturneCore.transformKeyboardWindow(
            current: KeyboardWindow(
                startWhite: keyboardStartWhite,
                visibleWhiteKeys: keyboardVisibleWhiteKeys
            ),
            zoom: zoom,
            panWhiteKeys: panWhiteKeys,
            anchorFraction: anchorFraction
        )
        setKeyboardWindow(next)
    }

    func snapKeyboardWindow() {
        setKeyboardWindow(
            KeyboardWindow(
                startWhite: keyboardStartWhite.rounded(),
                visibleWhiteKeys: keyboardVisibleWhiteKeys.rounded()
            )
        )
    }

    func setKeyboardWindow(_ rawWindow: KeyboardWindow) {
        let window = clampKeyboardWindow(
            startWhite: rawWindow.startWhite,
            visibleWhiteKeys: rawWindow.visibleWhiteKeys
        )
        guard window != KeyboardWindow(
            startWhite: keyboardStartWhite,
            visibleWhiteKeys: keyboardVisibleWhiteKeys
        ) else { return }
        keyboardStartWhite = window.startWhite
        keyboardVisibleWhiteKeys = window.visibleWhiteKeys
        persistKeyboardWindow()
    }

    func shiftKeyboardRange(by whiteKeys: Float) {
        let next = clampKeyboardWindow(
            startWhite: keyboardStartWhite + whiteKeys,
            visibleWhiteKeys: keyboardVisibleWhiteKeys
        )
        setKeyboardWindow(next)
    }

    func zoomKeyboard(by factor: Float) {
        let next = NocturneCore.transformKeyboardWindow(
            current: KeyboardWindow(
                startWhite: keyboardStartWhite,
                visibleWhiteKeys: keyboardVisibleWhiteKeys
            ),
            zoom: factor,
            panWhiteKeys: 0,
            anchorFraction: 0.5
        )
        setKeyboardWindow(
            KeyboardWindow(
                startWhite: next.startWhite.rounded(),
                visibleWhiteKeys: next.visibleWhiteKeys.rounded()
            )
        )
    }

    func resetKeyboardWindow() {
        setKeyboardWindow(
            KeyboardWindow(
                startWhite: defaultKeyboardStartWhite,
                visibleWhiteKeys: Float(defaultVisibleWhiteKeys)
            )
        )
    }

    func frameKeyboardForSong(_ song: Song) {
        guard let range = song.noteRange else { return }
        let lowIndex = keyboardWhiteMidis.lastIndex(where: { $0 <= range.lowerBound }) ?? 0
        let highIndex = keyboardWhiteMidis.firstIndex(where: { $0 >= range.upperBound }) ?? (keyboardWhiteKeyCount - 1)
        let neededWhites = highIndex - lowIndex + 1
        let targetVisible = Float(min(max(Int(keyboardVisibleWhiteKeys.rounded()), min(neededWhites + 2, maxVisibleWhiteKeys)), maxVisibleWhiteKeys))
        let songCenter = Float(lowIndex + highIndex) / 2.0
        let targetStart = (songCenter - targetVisible / 2.0).rounded()
        setKeyboardWindow(KeyboardWindow(startWhite: targetStart, visibleWhiteKeys: targetVisible))
    }

    private func persistKeyboardWindow() {
        defaults.set(Double(keyboardStartWhite), forKey: Keys.keyboardStartWhite)
        defaults.set(Double(keyboardVisibleWhiteKeys), forKey: Keys.keyboardVisibleWhiteKeys)
    }

    var keyboardRange: ClosedRange<Int> {
        keyboardRangeAt(
            startWhite: keyboardStartWhite,
            visibleWhiteKeys: keyboardVisibleWhiteKeys
        )
    }

    var qwertyAnchorMidi: Int {
        KeyboardInput.cAnchorMidi(for: keyboardRange)
    }

    // MARK: - Metronome

    private func syncMetronomeTicker() {
        metronomeTicker.setActive(metronome.running && section == .metronome)
    }

    func toggleMetronome() {
        guard canPlay else { return }
        updateMetronome { $0.running.toggle() }
        if !metronome.running {
            tapTimes.removeAll()
        }
        syncMetronomeTicker()
    }

    func setMetronomeRunning(_ running: Bool) {
        guard canPlay, metronome.running != running else { return }
        updateMetronome { $0.running = running }
        syncMetronomeTicker()
    }

    func setBpm(_ value: Int) {
        updateMetronome { $0.bpm = min(max(value, 40), 220) }
    }

    func nudgeBpm(_ delta: Int) {
        setBpm(metronome.bpm + delta)
    }

    func setSignature(_ id: Int) {
        updateMetronome { $0.signatureId = min(max(id, 0), 3) }
    }

    func setSubdivision(_ enabled: Bool) {
        updateMetronome { $0.subdivision = enabled }
    }

    func setTone(_ id: Int) {
        updateMetronome { $0.toneId = min(max(id, 0), 1) }
    }

    func setAccent(_ enabled: Bool) {
        updateMetronome { $0.accent = enabled }
    }

    func setMetronomeVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1.5)
        updateMetronome { $0.volume = clamped }
    }

    func tapTempo() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastTapAt > 2.0 {
            tapTimes.removeAll()
        }
        tapTimes.append(now)
        if tapTimes.count > 6 {
            tapTimes.removeFirst()
        }
        lastTapAt = now
        tapFeedbackCount = tapTimes.count
        tapResetTask?.cancel()
        tapResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.tapFeedbackCount = 0
        }
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes, tapTimes.dropFirst()).map { $1 - $0 }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard (0.2...1.5).contains(average) else { return }
        setBpm(Int((60.0 / average).rounded()))
    }

    private func updateMetronome(_ transform: (inout MetronomeSettings) -> Void) {
        var next = metronome
        transform(&next)
        next.bpm = min(max(next.bpm, 40), 220)
        next.volume = min(max(next.volume, 0), 1.5)
        guard next != metronome else { return }
        metronome = next
        defaults.set(next.bpm, forKey: Keys.metronomeBpm)
        defaults.set(next.signatureId, forKey: Keys.metronomeSignature)
        defaults.set(next.subdivision, forKey: Keys.metronomeSubdivision)
        defaults.set(next.toneId, forKey: Keys.metronomeTone)
        defaults.set(next.accent, forKey: Keys.metronomeAccent)
        defaults.set(next.volume, forKey: Keys.metronomeVolume)
        if canPlay { audio.setMetronome(next) }
    }

    // MARK: - Demo songs

    func startSong(_ song: Song, navigateToPlay: Bool = true) {
        guard canPlay else { return }
        if navigateToPlay {
            frameKeyboardForSong(song)
            navigate(to: .play)
        }
        songPaused = false
        playSong(song, fromBeat: 0)
    }

    func toggleSong(_ song: Song, navigateToPlay: Bool = false) {
        if playingSong?.id == song.id {
            stopSong()
        } else {
            startSong(song, navigateToPlay: navigateToPlay)
        }
    }

    func toggleSongPause() {
        guard let song = playingSong else { return }
        if songPaused {
            songPaused = false
            playSong(song, fromBeat: songResumeBeat)
        } else {
            let elapsed = Self.seconds(ContinuousClock.now - songSegmentStartTime)
            let beatsPerSecond = Double(max(song.bpm, 1)) * songSpeed / 60.0
            songResumeBeat = min(song.totalBeats, songSegmentStartBeat + elapsed * beatsPerSecond)
            songPaused = true
            stopSongTasksAndNotes()
            songProgress = min(max(songResumeBeat / max(song.totalBeats, 0.1), 0), 1)
        }
    }

    func seekSong(to fraction: Double) {
        guard let song = playingSong else { return }
        let clamped = min(max(fraction, 0), 1)
        let targetBeat = clamped * song.totalBeats
        songResumeBeat = targetBeat
        songProgress = clamped
        if songPaused {
            stopSongTasksAndNotes()
        } else {
            playSong(song, fromBeat: targetBeat)
        }
    }

    func setSongSpeed(_ speed: Double) {
        let clamped = min(max(speed, 0.5), 1.5)
        guard abs(clamped - songSpeed) > 0.001 else { return }
        if let song = playingSong, !songPaused {
            let elapsed = Self.seconds(ContinuousClock.now - songSegmentStartTime)
            let beatsPerSecond = Double(max(song.bpm, 1)) * songSpeed / 60.0
            let currentBeat = min(song.totalBeats, songSegmentStartBeat + elapsed * beatsPerSecond)
            songSpeed = clamped
            playSong(song, fromBeat: currentBeat)
        } else {
            songSpeed = clamped
        }
    }

    func cycleSongSpeed() {
        let speeds = Self.supportedSongSpeeds
        if let index = speeds.firstIndex(where: { abs($0 - songSpeed) < 0.02 }) {
            setSongSpeed(speeds[(index + 1) % speeds.count])
        } else {
            setSongSpeed(1.0)
        }
    }

    func toggleSongLoop() {
        songLoopEnabled.toggle()
    }

    private func playSong(_ song: Song, fromBeat startBeat: Double) {
        stopSongTasksAndNotes()
        let token = UUID()
        currentSongToken = token
        playingSong = song
        songPaused = false
        let clampedStartBeat = min(max(startBeat, 0), song.totalBeats)
        songSegmentStartBeat = clampedStartBeat
        songResumeBeat = clampedStartBeat
        songSegmentStartTime = ContinuousClock.now
        songProgress = min(max(clampedStartBeat / max(song.totalBeats, 0.1), 0), 1)

        let events = song.playbackEvents.filter { $0.beat >= clampedStartBeat - 0.001 }
        let start = songSegmentStartTime
        let speed = max(songSpeed, 0.25)
        let secondsPerBeat = 60.0 / (Double(max(song.bpm, 1)) * speed)
        let totalBeats = max(song.totalBeats, 0.1)

        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.currentSongToken == token else { return }
                let elapsed = Self.seconds(ContinuousClock.now - start)
                let currentBeat = clampedStartBeat + elapsed / secondsPerBeat
                self.songProgress = min(max(currentBeat / totalBeats, 0), 1)
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }

        songTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for event in events {
                if Task.isCancelled || self.currentSongToken != token { return }
                let deltaBeats = max(0, event.beat - clampedStartBeat)
                let deadline = start + .seconds(deltaBeats * secondsPerBeat)
                try? await ContinuousClock().sleep(until: deadline, tolerance: .milliseconds(2))
                if Task.isCancelled || self.currentSongToken != token { return }
                if event.isNoteOn {
                    self.songPress(event.midi, velocity: event.velocity)
                } else {
                    self.songRelease(event.midi)
                }
            }
            if Task.isCancelled || self.currentSongToken != token { return }
            self.progressTask?.cancel()
            self.songProgress = 1
            try? await Task.sleep(nanoseconds: 550_000_000)
            if !Task.isCancelled, self.currentSongToken == token {
                if self.songLoopEnabled {
                    self.playSong(song, fromBeat: 0)
                } else {
                    self.stopSong()
                }
            }
        }
    }

    func stopSong() {
        stopSongTasksAndNotes()
        playingSong = nil
        songProgress = 0
        songPaused = false
        songResumeBeat = 0
    }

    private func stopSongTasksAndNotes() {
        currentSongToken = UUID()
        songTask?.cancel()
        progressTask?.cancel()
        songTask = nil
        progressTask = nil
        let held = songLocalHeld
        songLocalHeld.removeAll()
        songHeld.removeAll()
        for midi in held where userHeld[midi] == nil {
            audio.noteOff(midi)
        }
        refreshActiveNotes()
    }

    private func songPress(_ midi: Int, velocity: Float) {
        guard canPlay, songLocalHeld.insert(midi).inserted else { return }
        songHeld.insert(midi)
        sustainHeldNotes.remove(midi)
        if userHeld[midi] == nil {
            audio.noteOn(midi, velocity: velocity)
        }
        lastActiveMidi = midi
        activeVelocity = velocity
        refreshActiveNotes()
    }

    private func songRelease(_ midi: Int) {
        guard songLocalHeld.remove(midi) != nil else { return }
        songHeld.remove(midi)
        if userHeld[midi] == nil {
            audio.noteOff(midi)
            if sustainOn {
                sustainHeldNotes.insert(midi)
            }
        }
        refreshActiveNotes()
    }

    // MARK: - Physical keyboard

    private func installInputMonitors() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event)
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return event }
            self.handleFlagsChanged(event)
            return event
        }
    }

    private var isMainWindowKeyAndInteractive: Bool {
        if let mainWindow, NSApp.keyWindow != mainWindow {
            return false
        }
        if let responder = mainWindow?.firstResponder ?? NSApp.keyWindow?.firstResponder {
            if responder is NSTextView || responder is NSTextField || responder is GoldSlider {
                return false
            }
        }
        return true
    }

    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        let commandModifiers = event.modifierFlags.intersection([.command, .control, .option])
        if !commandModifiers.isEmpty {
            return event
        }

        guard isMainWindowKeyAndInteractive else { return event }

        let keyCode = event.keyCode

        // Esc: stop playing song and/or release latched pedals
        if event.type == .keyDown, keyCode == 53, !event.isARepeat {
            var handled = false
            if playingSong != nil {
                stopSong()
                handled = true
            }
            if sustainLatched || sostenutoLatched || softLatched {
                clearPedals()
                handled = true
            }
            if handled { return nil }
        }

        // Metronome workspace shortcuts: Space = start/stop, T = Tap Tempo
        if section == .metronome, event.type == .keyDown, !event.isARepeat {
            if keyCode == 49 {
                if canPlay {
                    toggleMetronome()
                    return nil
                }
            } else if keyCode == 17 {
                tapTempo()
                return nil
            }
        }

        guard section == .play else { return event }

        if event.type == .keyDown {
            if keyCode == 49 {
                if !event.isARepeat, !sustainSpaceHeld {
                    sustainSpaceHeld = true
                    updateSustain()
                }
                return nil
            }
            if keyCode == 48 {
                if !event.isARepeat {
                    toggleSostenutoLatch()
                }
                return nil
            }
            if keyCode == 123, !event.isARepeat {
                shiftKeyboardRange(by: -7)
                return nil
            }
            if keyCode == 124, !event.isARepeat {
                shiftKeyboardRange(by: 7)
                return nil
            }
            if let midi = KeyboardInput.midi(forKeyCode: keyCode, anchorMidi: qwertyAnchorMidi) {
                if !event.isARepeat, physicalNotes[keyCode] == nil {
                    physicalNotes[keyCode] = midi
                    userNoteOn(midi, velocity: Float(baseVelocity))
                }
                return nil
            }
            return event
        }

        if keyCode == 49 {
            if sustainSpaceHeld {
                sustainSpaceHeld = false
                updateSustain()
            }
            return nil
        }
        if let midi = physicalNotes.removeValue(forKey: keyCode) {
            userNoteOff(midi)
            return nil
        }
        return event
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let shiftDown = event.modifierFlags.contains(.shift)
        if shiftDown {
            guard section == .play, isMainWindowKeyAndInteractive else { return }
        }
        guard shiftDown != softShiftHeld else { return }
        softShiftHeld = shiftDown
        if canPlay { updateSoft() }
    }

    func releaseTransientInputs() {
        for (_, midi) in physicalNotes {
            userNoteOff(midi)
        }
        physicalNotes.removeAll()
        sustainSpaceHeld = false
        softShiftHeld = false
        updateSustain()
        updateSoft()
    }

    private static func seconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private enum Keys {
        static let profile = "nocturne.profile"
        static let volume = "nocturne.volume"
        static let baseVelocity = "nocturne.baseVelocity"
        static let dynamicVelocity = "nocturne.dynamicVelocity"
        static let haptics = "nocturne.haptics"
        static let keyLabelMode = "nocturne.keyLabelMode"
        static let showKeyboardHints = "nocturne.showKeyboardHints"
        static let sidebarCollapsed = "nocturne.sidebarCollapsed"
        static let keyboardStartWhite = "nocturne.keyboardStartWhite"
        static let keyboardVisibleWhiteKeys = "nocturne.keyboardVisibleWhiteKeys"
        static let metronomeBpm = "nocturne.metronome.bpm"
        static let metronomeSignature = "nocturne.metronome.signature"
        static let metronomeSubdivision = "nocturne.metronome.subdivision"
        static let metronomeTone = "nocturne.metronome.tone"
        static let metronomeAccent = "nocturne.metronome.accent"
        static let metronomeVolume = "nocturne.metronome.volume"
    }
}

#if DEBUG
extension PianoStore {
    func previewReadyEngine() {
        enginePhase = .ready
        engineMessage = "SALAMANDER · 30"
        diagnostics = AudioDiagnostics(
            samples: 30,
            sampleRate: 48_000,
            bufferFrames: 256,
            outputName: "macOS Core Audio · 2ch"
        )
    }

    func previewPlaying(song: Song?, progress: Double = 0, paused: Bool = false) {
        playingSong = song
        songProgress = progress
        songPaused = paused
        if song != nil {
            section = .play
        }
    }

    func previewActiveNotes(
        _ notes: Set<Int>,
        songNotes: Set<Int> = [],
        sustained: Set<Int> = [],
        velocity: Float = 0.72
    ) {
        let union = notes.union(songNotes)
        lastActiveMidi = union.max()
        activeVelocity = velocity
        userActiveNotes = notes
        songActiveNotes = songNotes
        sustainedNotes = sustained.subtracting(union)
        activeNotes = union
    }
}
#endif
