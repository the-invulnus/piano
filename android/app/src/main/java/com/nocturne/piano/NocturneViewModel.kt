package com.nocturne.piano

import android.app.Application
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.SystemClock
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.nocturne.piano.audio.NativePianoEngine
import com.nocturne.piano.data.Song
import com.nocturne.piano.model.DEFAULT_KEYBOARD_START_WHITE
import com.nocturne.piano.model.KEYBOARD_WHITE_KEY_COUNT
import com.nocturne.piano.model.KeyLabelMode
import com.nocturne.piano.model.KeyboardWindow
import com.nocturne.piano.model.MetronomeSignature
import com.nocturne.piano.model.SoundProfile
import com.nocturne.piano.model.clampKeyboardWindow
import com.nocturne.piano.model.frameKeyboardWindowForSong
import com.nocturne.piano.model.metronomeSignatures
import com.nocturne.piano.model.responsiveDefaultVisibleWhiteKeys
import com.nocturne.piano.model.transformKeyboardWindow as transformWindow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

enum class EnginePhase { Loading, Ready, Error }

data class EngineDiagnostics(
    val samples: Int = 0,
    val sampleRate: Int = 0,
    val framesPerBurst: Int = 0,
    val bufferFrames: Int = 0,
    val xRuns: Int = -1,
    val mode: String = "—",
    val running: Boolean = false,
) {
    val sampleRateLabel: String
        get() = if (sampleRate > 0) {
            String.format(Locale.US, "%.1f kHz", sampleRate / 1000f)
        } else {
            "—"
        }
}

data class MetronomeSettings(
    val bpm: Int = 104,
    val signatureId: Int = 2,
    val subdivision: Boolean = false,
    val toneId: Int = 0,
    val accent: Boolean = true,
    val volume: Float = 1.0f,
    val running: Boolean = false,
) {
    val signature: MetronomeSignature
        get() = metronomeSignatures.firstOrNull { it.id == signatureId } ?: metronomeSignatures[2]
}

/** Fast-changing key visual state kept separate from PianoUiState to avoid toolbar/pedal recomposition. */
data class KeyboardVisualState(
    val userActiveNotes: Set<Int> = emptySet(),
    val songActiveNotes: Set<Int> = emptySet(),
    val sustainedNotes: Set<Int> = emptySet(),
)

data class PianoUiState(
    val enginePhase: EnginePhase = EnginePhase.Loading,
    val engineMessage: String = "正在准备音源…",
    val diagnostics: EngineDiagnostics = EngineDiagnostics(),
    val sustainOn: Boolean = false,
    val sustainLatched: Boolean = false,
    val softOn: Boolean = false,
    val softLatched: Boolean = false,
    val sostenutoOn: Boolean = false,
    val sostenutoLatched: Boolean = false,
    val profile: SoundProfile = SoundProfile.Studio,
    val volume: Float = 0.72f,
    val baseVelocity: Float = 0.72f,
    val dynamicVelocityEnabled: Boolean = true,
    val hapticsEnabled: Boolean = true,
    val keyLabelMode: KeyLabelMode = KeyLabelMode.All,
    val keyboardStartWhite: Float = DEFAULT_KEYBOARD_START_WHITE,
    val keyboardVisibleWhiteKeys: Float = 22f,
    val metronome: MetronomeSettings = MetronomeSettings(),
    val playingSongId: String? = null,
    val songTitle: String? = null,
    val songPaused: Boolean = false,
    val songSpeed: Float = 1.0f,
    val songLoop: Boolean = false,
    val songDurationSeconds: Float = 0f,
)

private data class TimedEvent(
    val beat: Float,
    val on: Boolean,
    val midi: Int,
    val velocity: Float,
)

private val SONG_SPEED_OPTIONS = listOf(0.5f, 0.75f, 1.0f, 1.25f)

class NocturneViewModel(application: Application) : AndroidViewModel(application) {
    private val engine = NativePianoEngine(application.assets)
    private val prefs = NocturnePreferences(application)
    private val audioManager = application.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private val _uiState = MutableStateFlow(initialState())
    val uiState: StateFlow<PianoUiState> = _uiState.asStateFlow()

    private val _keyboardVisualState = MutableStateFlow(KeyboardVisualState())
    val keyboardVisualState: StateFlow<KeyboardVisualState> = _keyboardVisualState.asStateFlow()

    private val _songProgressState = MutableStateFlow(0f)
    val songProgressState: StateFlow<Float> = _songProgressState.asStateFlow()

    @Volatile
    var isPlayScreenActive: Boolean = true

    private val userHeld = mutableMapOf<Int, Int>()
    private val songHeld = mutableSetOf<Int>()
    private val sustainedHeld = mutableSetOf<Int>()
    private val sostenutoCaptured = mutableSetOf<Int>()

    private var sustainPressStartedAt = 0L
    private var sostenutoPressStartedAt = 0L
    private var softPressStartedAt = 0L

    private var tapTimes = mutableListOf<Long>()
    private var lastTapAt = 0L
    private var inForeground = false
    private var audioStarted = false
    private var responsiveDefaultApplied = false

    private var engineInitJob: Job? = null
    private var audioStartJob: Job? = null
    private var songJob: Job? = null
    private var songGeneration = 0L
    private var activeSong: Song? = null
    private var activeSongEvents: List<TimedEvent> = emptyList()
    private var songCurrentBeat = 0.0
    private var songEventIndex = 0
    private var keyboardWindowPersistJob: Job? = null
    private var sliderPersistJob: Job? = null

    private val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build(),
        )
        .setWillPauseWhenDucked(false)
        .setOnAudioFocusChangeListener { change -> onAudioFocusChange(change) }
        .build()

    init {
        initializeEngine()
    }

    private fun initializeEngine() {
        if (engineInitJob?.isActive == true) return
        _uiState.update {
            it.copy(
                enginePhase = EnginePhase.Loading,
                engineMessage = "正在准备音源…",
            )
        }
        engineInitJob = viewModelScope.launch {
            val result = withContext(Dispatchers.IO) { engine.initialize() }
            result.onSuccess { diagnosticsJson ->
                val diag = parseDiagnostics(diagnosticsJson)
                val sampleLabel = if (diag.samples > 0) diag.samples else 30
                _uiState.update {
                    it.copy(
                        enginePhase = EnginePhase.Ready,
                        engineMessage = "SALAMANDER · $sampleLabel",
                        diagnostics = diag,
                    )
                }
                pushAllSettings()
                if (inForeground) startAudio()
            }.onFailure { error ->
                _uiState.update {
                    it.copy(
                        enginePhase = EnginePhase.Error,
                        engineMessage = error.message ?: "音源加载失败",
                    )
                }
            }
        }
    }

    private fun initialState(): PianoUiState {
        val keyboardWindow = clampKeyboardWindow(
            prefs.keyboardStartWhite,
            prefs.visibleWhiteKeys,
        )
        return PianoUiState(
            profile = SoundProfile.fromId(prefs.profileId),
            volume = prefs.volume,
            baseVelocity = prefs.baseVelocity,
            dynamicVelocityEnabled = prefs.dynamicVelocityEnabled,
            hapticsEnabled = prefs.hapticsEnabled,
            keyLabelMode = KeyLabelMode.fromId(prefs.keyLabelModeId),
            keyboardStartWhite = keyboardWindow.startWhite,
            keyboardVisibleWhiteKeys = keyboardWindow.visibleWhiteKeys,
            metronome = MetronomeSettings(
                bpm = prefs.metronomeBpm,
                signatureId = prefs.metronomeSignatureId,
                subdivision = prefs.metronomeSubdivision,
                toneId = prefs.metronomeToneId,
                accent = prefs.metronomeAccent,
                volume = prefs.metronomeVolume,
                running = false,
            ),
        )
    }

    private fun pushAllSettings() {
        val state = _uiState.value
        engine.setProfile(state.profile.id)
        engine.setVolume(state.volume)
        engine.setSustain(false)
        engine.setSostenuto(false)
        engine.setSoft(false)
        pushMetronome(state.metronome)
    }

    private fun pushMetronome(settings: MetronomeSettings) {
        engine.setMetronome(
            running = settings.running,
            bpm = settings.bpm,
            signatureId = settings.signatureId,
            subdivision = settings.subdivision,
            toneId = settings.toneId,
            accent = settings.accent,
            volume = settings.volume,
        )
    }

    private fun parseDiagnostics(json: String): EngineDiagnostics {
        return runCatching {
            val objectValue = JSONObject(json)
            EngineDiagnostics(
                samples = objectValue.optInt("samples", 0),
                sampleRate = objectValue.optInt("sampleRate", 0),
                framesPerBurst = objectValue.optInt("framesPerBurst", 0),
                bufferFrames = objectValue.optInt("bufferFrames", 0),
                xRuns = objectValue.optInt("xRuns", -1),
                mode = objectValue.optString("streamMode", "—"),
                running = objectValue.optBoolean("running", false),
            )
        }.getOrDefault(EngineDiagnostics())
    }

    private fun publishVisualState() {
        _keyboardVisualState.value = KeyboardVisualState(
            userActiveNotes = userHeld.keys.toSet(),
            songActiveNotes = songHeld.toSet(),
            sustainedNotes = sustainedHeld.toSet(),
        )
    }

    // ---------------------------------------------------------------------
    // Lifecycle and audio focus
    // ---------------------------------------------------------------------

    fun onAppForeground() {
        inForeground = true
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        val focus = audioManager.requestAudioFocus(focusRequest)
        if (focus == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            startAudio()
        }
    }

    fun onAppBackground() {
        inForeground = false
        flushSliderPreferences()
        if (prefs.hasCustomKeyboardWindow) {
            persistKeyboardWindow()
        }
        stopSong()
        stopAllNotesAndPedals()
        val state = _uiState.value
        if (state.metronome.running) {
            val stopped = state.metronome.copy(running = false)
            _uiState.update { it.copy(metronome = stopped) }
            pushMetronome(stopped)
        }
        engine.panic()
        audioStarted = false
        engine.stop()
        audioManager.abandonAudioFocusRequest(focusRequest)
    }

    private fun startAudio() {
        if (audioStarted || audioStartJob?.isActive == true || !inForeground ||
            _uiState.value.enginePhase != EnginePhase.Ready
        ) {
            return
        }
        audioStartJob = viewModelScope.launch {
            val error = withContext(Dispatchers.IO) { engine.start() }
            if (error.isNullOrEmpty()) {
                if (!inForeground) {
                    engine.stop()
                    audioStarted = false
                } else {
                    audioStarted = true
                    engine.setVolume(_uiState.value.volume)
                    engine.setProfile(_uiState.value.profile.id)
                    pushMetronome(_uiState.value.metronome)
                    refreshDiagnostics()
                }
            } else if (inForeground) {
                audioStarted = false
                _uiState.update {
                    it.copy(
                        enginePhase = EnginePhase.Error,
                        engineMessage = error,
                    )
                }
            }
        }
    }

    private fun onAudioFocusChange(change: Int) {
        viewModelScope.launch(Dispatchers.Main.immediate) {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
                -> {
                    stopSong()
                    stopAllNotesAndPedals()
                    val state = _uiState.value
                    if (state.metronome.running) {
                        val next = state.metronome.copy(running = false)
                        _uiState.update { it.copy(metronome = next) }
                        pushMetronome(next)
                    }
                    engine.panic()
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    if (inForeground) {
                        engine.setVolume(_uiState.value.volume)
                        startAudio()
                    }
                }
            }
        }
    }

    fun refreshDiagnostics() {
        viewModelScope.launch {
            val diagnostics = withContext(Dispatchers.IO) { engine.diagnostics() }
            val parsed = parseDiagnostics(diagnostics)
            _uiState.update { state ->
                val updatedMsg = if (state.enginePhase == EnginePhase.Ready && parsed.samples > 0) {
                    "SALAMANDER · ${parsed.samples}"
                } else {
                    state.engineMessage
                }
                state.copy(diagnostics = parsed, engineMessage = updatedMsg)
            }
        }
    }

    fun retryAudio() {
        if (_uiState.value.enginePhase == EnginePhase.Error) {
            initializeEngine()
            return
        }
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        audioStarted = false
        startAudio()
        refreshDiagnostics()
    }

    override fun onCleared() {
        stopSongInternal()
        flushSliderPreferences()
        if (prefs.hasCustomKeyboardWindow) {
            persistKeyboardWindow()
        }
        engine.panic()
        engine.close()
        super.onCleared()
    }

    // ---------------------------------------------------------------------
    // Keyboard and pedals
    // ---------------------------------------------------------------------

    fun userNoteOn(midi: Int, velocity: Float) {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        val count = userHeld.getOrDefault(midi, 0)
        userHeld[midi] = count + 1
        sustainedHeld.remove(midi)
        if (count == 0) {
            // Allow user re-attack even on notes currently held by a demo song
            engine.noteOn(midi, velocity)
        }
        publishVisualState()
    }

    fun userNoteOff(midi: Int) {
        val count = userHeld[midi] ?: return
        if (count > 1) {
            userHeld[midi] = count - 1
            return
        }
        userHeld.remove(midi)
        val state = _uiState.value
        if (!songHeld.contains(midi)) {
            engine.noteOff(midi)
            if (state.sustainOn || (state.sostenutoOn && midi in sostenutoCaptured)) {
                sustainedHeld.add(midi)
            }
        }
        publishVisualState()
    }

    fun releaseAllUserNotes() {
        val notes = userHeld.keys.toList()
        userHeld.clear()
        val state = _uiState.value
        notes.forEach { midi ->
            if (!songHeld.contains(midi)) {
                engine.noteOff(midi)
                if (state.sustainOn || (state.sostenutoOn && midi in sostenutoCaptured)) {
                    sustainedHeld.add(midi)
                }
            }
        }
        publishVisualState()
    }

    // --- Soft pedal (Left): tap-to-latch (<280ms) + hold-to-momentary ---

    fun softPointerDown() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        softPressStartedAt = SystemClock.elapsedRealtime()
        if (!_uiState.value.softOn) {
            engine.setSoft(true)
            _uiState.update { it.copy(softOn = true) }
        }
    }

    fun softPointerUp() {
        val now = SystemClock.elapsedRealtime()
        val state = _uiState.value
        if (state.softLatched) {
            clearSoft()
            return
        }
        val shortTap = now - softPressStartedAt < PEDAL_LATCH_TAP_MS
        if (shortTap) {
            _uiState.update { it.copy(softOn = true, softLatched = true) }
        } else {
            clearSoft()
        }
    }

    fun clearSoft() {
        val state = _uiState.value
        if (state.softOn || state.softLatched) {
            engine.setSoft(false)
            _uiState.update { it.copy(softOn = false, softLatched = false) }
        }
    }

    fun toggleSoftLatch() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        if (_uiState.value.softLatched || _uiState.value.softOn) {
            clearSoft()
        } else {
            engine.setSoft(true)
            _uiState.update { it.copy(softOn = true, softLatched = true) }
        }
    }

    // --- Sostenuto pedal (Center): tap-to-latch (<280ms) + hold-to-momentary ---

    fun sostenutoPointerDown() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        sostenutoPressStartedAt = SystemClock.elapsedRealtime()
        if (!_uiState.value.sostenutoOn) {
            sostenutoCaptured.clear()
            sostenutoCaptured.addAll(userHeld.keys)
            sostenutoCaptured.addAll(songHeld)
            engine.setSostenuto(true)
            _uiState.update { it.copy(sostenutoOn = true) }
        }
    }

    fun sostenutoPointerUp() {
        val now = SystemClock.elapsedRealtime()
        val state = _uiState.value
        if (state.sostenutoLatched) {
            clearSostenuto()
            return
        }
        val shortTap = now - sostenutoPressStartedAt < PEDAL_LATCH_TAP_MS
        if (shortTap) {
            _uiState.update { it.copy(sostenutoOn = true, sostenutoLatched = true) }
        } else {
            clearSostenuto()
        }
    }

    fun clearSostenuto() {
        val state = _uiState.value
        if (state.sostenutoOn || state.sostenutoLatched) {
            sostenutoCaptured.clear()
            if (!state.sustainOn) {
                sustainedHeld.clear()
                publishVisualState()
            }
            engine.setSostenuto(false)
            _uiState.update { it.copy(sostenutoOn = false, sostenutoLatched = false) }
        }
    }

    fun toggleSostenutoLatch() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        if (_uiState.value.sostenutoLatched || _uiState.value.sostenutoOn) {
            clearSostenuto()
        } else {
            sostenutoCaptured.clear()
            sostenutoCaptured.addAll(userHeld.keys)
            sostenutoCaptured.addAll(songHeld)
            engine.setSostenuto(true)
            _uiState.update { it.copy(sostenutoOn = true, sostenutoLatched = true) }
        }
    }

    // --- Sustain pedal (Right): tap-to-latch (<280ms) + hold-to-momentary ---

    fun sustainPointerDown() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        sustainPressStartedAt = SystemClock.elapsedRealtime()
        if (!_uiState.value.sustainOn) {
            engine.setSustain(true)
            _uiState.update { it.copy(sustainOn = true) }
        }
    }

    fun sustainPointerUp() {
        val now = SystemClock.elapsedRealtime()
        val state = _uiState.value
        if (state.sustainLatched) {
            clearSustain()
            return
        }
        val shortTap = now - sustainPressStartedAt < PEDAL_LATCH_TAP_MS
        if (shortTap) {
            _uiState.update { it.copy(sustainOn = true, sustainLatched = true) }
        } else {
            clearSustain()
        }
    }

    fun clearSustain() {
        val state = _uiState.value
        if (state.sustainOn || state.sustainLatched) {
            if (state.sostenutoOn) {
                sustainedHeld.retainAll(sostenutoCaptured)
            } else {
                sustainedHeld.clear()
            }
            publishVisualState()
            engine.setSustain(false)
            _uiState.update { it.copy(sustainOn = false, sustainLatched = false) }
        }
    }

    fun toggleSustainLatch() {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        if (_uiState.value.sustainLatched || _uiState.value.sustainOn) {
            clearSustain()
        } else {
            engine.setSustain(true)
            _uiState.update { it.copy(sustainOn = true, sustainLatched = true) }
        }
    }

    fun clearAllPedals() {
        clearSustain()
        clearSostenuto()
        clearSoft()
    }

    private fun stopAllNotesAndPedals() {
        userHeld.clear()
        songHeld.clear()
        sustainedHeld.clear()
        sostenutoCaptured.clear()
        sustainPressStartedAt = 0L
        sostenutoPressStartedAt = 0L
        softPressStartedAt = 0L
        engine.setSustain(false)
        engine.setSostenuto(false)
        engine.setSoft(false)
        publishVisualState()
        _uiState.update {
            it.copy(
                sustainOn = false,
                sustainLatched = false,
                softOn = false,
                softLatched = false,
                sostenutoOn = false,
                sostenutoLatched = false,
            )
        }
    }

    fun stopEverything() {
        stopSong()
        stopAllNotesAndPedals()
        val metronome = _uiState.value.metronome
        if (metronome.running) {
            val stopped = metronome.copy(running = false)
            _uiState.update { it.copy(metronome = stopped) }
            pushMetronome(stopped)
        }
        engine.panic()
    }

    // ---------------------------------------------------------------------
    // Sound & display settings
    // ---------------------------------------------------------------------

    fun setProfile(profile: SoundProfile) {
        if (_uiState.value.profile == profile) return
        prefs.profileId = profile.id
        engine.setProfile(profile.id)
        _uiState.update { it.copy(profile = profile) }
    }

    fun setVolume(value: Float) {
        val safe = value.coerceIn(0f, 1f)
        engine.setVolume(safe)
        _uiState.update { it.copy(volume = safe) }
        scheduleSliderPreferencePersist()
    }

    fun setBaseVelocity(value: Float) {
        val safe = value.coerceIn(0.35f, 1f)
        _uiState.update { it.copy(baseVelocity = safe) }
        scheduleSliderPreferencePersist()
    }

    fun setDynamicVelocityEnabled(enabled: Boolean) {
        prefs.dynamicVelocityEnabled = enabled
        _uiState.update { it.copy(dynamicVelocityEnabled = enabled) }
    }

    fun setHapticsEnabled(enabled: Boolean) {
        prefs.hapticsEnabled = enabled
        _uiState.update { it.copy(hapticsEnabled = enabled) }
    }

    fun setKeyLabelMode(mode: KeyLabelMode) {
        if (_uiState.value.keyLabelMode == mode) return
        prefs.keyLabelModeId = mode.id
        _uiState.update { it.copy(keyLabelMode = mode) }
    }

    fun flushSliderPreferences() {
        sliderPersistJob?.cancel()
        sliderPersistJob = null
        val state = _uiState.value
        prefs.volume = state.volume
        prefs.baseVelocity = state.baseVelocity
        prefs.metronomeBpm = state.metronome.bpm
        prefs.metronomeVolume = state.metronome.volume
    }

    private fun scheduleSliderPreferencePersist() {
        sliderPersistJob?.cancel()
        sliderPersistJob = viewModelScope.launch {
            delay(240L)
            flushSliderPreferences()
        }
    }

    // ---------------------------------------------------------------------
    // Keyboard window & navigation
    // ---------------------------------------------------------------------

    fun applyResponsiveDefaultIfNeeded(screenWidthDp: Float) {
        if (responsiveDefaultApplied || prefs.hasCustomKeyboardWindow || screenWidthDp <= 0f) return
        responsiveDefaultApplied = true
        val visible = responsiveDefaultVisibleWhiteKeys(screenWidthDp)
        val window = clampKeyboardWindow(DEFAULT_KEYBOARD_START_WHITE, visible)
        _uiState.update {
            it.copy(
                keyboardStartWhite = window.startWhite,
                keyboardVisibleWhiteKeys = window.visibleWhiteKeys,
            )
        }
    }

    fun resetKeyboardWindow(screenWidthDp: Float) {
        prefs.clearCustomKeyboardWindow()
        responsiveDefaultApplied = true
        val visible = responsiveDefaultVisibleWhiteKeys(screenWidthDp)
        val window = clampKeyboardWindow(DEFAULT_KEYBOARD_START_WHITE, visible)
        keyboardWindowPersistJob?.cancel()
        _uiState.update {
            it.copy(
                keyboardStartWhite = window.startWhite,
                keyboardVisibleWhiteKeys = window.visibleWhiteKeys,
            )
        }
    }

    fun setKeyboardWindow(
        startWhite: Float,
        visibleWhiteKeys: Float,
        persist: Boolean = true,
    ) {
        val window = clampKeyboardWindow(startWhite, visibleWhiteKeys)
        val current = _uiState.value
        if (
            abs(current.keyboardStartWhite - window.startWhite) < 0.0001f &&
            abs(current.keyboardVisibleWhiteKeys - window.visibleWhiteKeys) < 0.0001f
        ) {
            return
        }
        _uiState.update {
            it.copy(
                keyboardStartWhite = window.startWhite,
                keyboardVisibleWhiteKeys = window.visibleWhiteKeys,
            )
        }
        if (persist) {
            keyboardWindowPersistJob?.cancel()
            keyboardWindowPersistJob = viewModelScope.launch {
                delay(220L)
                prefs.keyboardStartWhite = window.startWhite
                prefs.visibleWhiteKeys = window.visibleWhiteKeys
            }
        }
    }

    fun transformKeyboardWindow(
        zoom: Float,
        panWhiteKeys: Float,
        anchorFraction: Float,
    ) {
        val state = _uiState.value
        val window = transformWindow(
            current = KeyboardWindow(
                startWhite = state.keyboardStartWhite,
                visibleWhiteKeys = state.keyboardVisibleWhiteKeys,
            ),
            zoom = zoom,
            panWhiteKeys = panWhiteKeys,
            anchorFraction = anchorFraction,
        )
        setKeyboardWindow(window.startWhite, window.visibleWhiteKeys, persist = true)
    }

    fun snapKeyboardWindow() {
        val state = _uiState.value
        setKeyboardWindow(
            startWhite = state.keyboardStartWhite.roundToInt().toFloat(),
            visibleWhiteKeys = state.keyboardVisibleWhiteKeys.roundToInt().toFloat(),
            persist = true,
        )
    }

    fun shiftOctave(octaves: Int) {
        val state = _uiState.value
        val targetStart = (state.keyboardStartWhite.roundToInt() + octaves * 7).toFloat()
        setKeyboardWindow(
            startWhite = targetStart,
            visibleWhiteKeys = state.keyboardVisibleWhiteKeys.roundToInt().toFloat(),
            persist = true,
        )
    }

    fun jumpKeyboardToWhite(centerWhite: Float) {
        val state = _uiState.value
        val visible = state.keyboardVisibleWhiteKeys.roundToInt().toFloat()
        val targetStart = (centerWhite - visible * 0.5f).roundToInt().toFloat()
        setKeyboardWindow(targetStart, visible, persist = true)
    }

    private fun persistKeyboardWindow() {
        keyboardWindowPersistJob?.cancel()
        val window = clampKeyboardWindow(
            _uiState.value.keyboardStartWhite,
            _uiState.value.keyboardVisibleWhiteKeys,
        )
        prefs.keyboardStartWhite = window.startWhite.coerceIn(
            0f,
            KEYBOARD_WHITE_KEY_COUNT - window.visibleWhiteKeys,
        )
        prefs.visibleWhiteKeys = window.visibleWhiteKeys
    }

    // ---------------------------------------------------------------------
    // Metronome
    // ---------------------------------------------------------------------

    fun toggleMetronome() {
        val state = _uiState.value
        if (state.enginePhase != EnginePhase.Ready) return
        val next = state.metronome.copy(running = !state.metronome.running)
        _uiState.update { it.copy(metronome = next) }
        pushMetronome(next)
        if (!next.running) tapTimes.clear()
    }

    fun setBpm(value: Int) {
        val safe = value.coerceIn(40, 220)
        val next = _uiState.value.metronome.copy(bpm = safe)
        _uiState.update { it.copy(metronome = next) }
        pushMetronome(next)
        scheduleSliderPreferencePersist()
    }

    fun nudgeBpm(delta: Int) {
        setBpm(_uiState.value.metronome.bpm + delta)
    }

    fun setSignature(id: Int) {
        updateMetronomeImmediate { it.copy(signatureId = id.coerceIn(0, 3)) }
    }

    fun setSubdivision(enabled: Boolean) {
        updateMetronomeImmediate { it.copy(subdivision = enabled) }
    }

    fun setTone(id: Int) {
        updateMetronomeImmediate { it.copy(toneId = id.coerceIn(0, 1)) }
    }

    fun setAccent(enabled: Boolean) {
        updateMetronomeImmediate { it.copy(accent = enabled) }
    }

    fun setMetronomeVolume(value: Float) {
        val safe = value.coerceIn(0f, 1.5f)
        val next = _uiState.value.metronome.copy(volume = safe)
        _uiState.update { it.copy(metronome = next) }
        pushMetronome(next)
        scheduleSliderPreferencePersist()
    }

    private fun updateMetronomeImmediate(transform: (MetronomeSettings) -> MetronomeSettings) {
        val transformed = transform(_uiState.value.metronome)
        val next = transformed.copy(
            bpm = transformed.bpm.coerceIn(40, 220),
            volume = transformed.volume.coerceIn(0f, 1.5f),
        )
        _uiState.update { it.copy(metronome = next) }
        prefs.metronomeBpm = next.bpm
        prefs.metronomeSignatureId = next.signatureId
        prefs.metronomeSubdivision = next.subdivision
        prefs.metronomeToneId = next.toneId
        prefs.metronomeAccent = next.accent
        prefs.metronomeVolume = next.volume
        pushMetronome(next)
    }

    fun tapTempo() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastTapAt > 2000L) tapTimes.clear()
        tapTimes.add(now)
        if (tapTimes.size > 6) tapTimes.removeAt(0)
        lastTapAt = now
        if (tapTimes.size >= 2) {
            val intervals = tapTimes.zipWithNext { first, second -> second - first }
            val average = intervals.average()
            if (average in 200.0..1500.0) {
                val bpm = (60000.0 / average).roundToInt().coerceIn(40, 220)
                setBpm(bpm)
            }
        }
    }

    fun readMetronomeState(out: FloatArray) {
        engine.readMetronomeState(out)
    }

    // ---------------------------------------------------------------------
    // Demo songs (with Pause/Resume, Seek, Speed, Loop, Auto-Frame)
    // ---------------------------------------------------------------------

    fun playSong(song: Song, autoFrame: Boolean = true) {
        if (_uiState.value.enginePhase != EnginePhase.Ready) return
        stopSongInternal()

        if (autoFrame && song.events.isNotEmpty()) {
            val sortedMidis = song.events.map { it.midi }.sorted()
            val lowIndex = (sortedMidis.size * 0.05f).toInt().coerceIn(0, sortedMidis.lastIndex)
            val highIndex = (sortedMidis.size * 0.95f).toInt().coerceIn(lowIndex, sortedMidis.lastIndex)
            val framed = frameKeyboardWindowForSong(
                minMidi = sortedMidis[lowIndex],
                maxMidi = sortedMidis[highIndex],
                currentVisibleWhiteKeys = _uiState.value.keyboardVisibleWhiteKeys,
            )
            setKeyboardWindow(framed.startWhite, framed.visibleWhiteKeys, persist = false)
        }

        val generation = ++songGeneration
        activeSong = song
        val events = buildList {
            song.events.forEach { event ->
                add(TimedEvent(event.beat, true, event.midi, event.velocity))
                add(TimedEvent(event.beat + event.durationBeats, false, event.midi, 0f))
            }
        }.sortedWith(
            compareBy<TimedEvent> { it.beat }.thenBy { if (it.on) 1 else 0 },
        )
        activeSongEvents = events
        songCurrentBeat = 0.0
        songEventIndex = 0
        _songProgressState.value = 0f

        _uiState.update {
            it.copy(
                playingSongId = song.id,
                songTitle = song.title,
                songPaused = false,
                songDurationSeconds = song.durationSeconds,
            )
        }

        songJob = viewModelScope.launch {
            var lastTickNs = System.nanoTime()
            try {
                while (isActive && generation == songGeneration) {
                    val state = _uiState.value
                    if (state.songPaused) {
                        delay(40L)
                        lastTickNs = System.nanoTime()
                        continue
                    }

                    val nowNs = System.nanoTime()
                    val dtSeconds = ((nowNs - lastTickNs) / 1_000_000_000.0).coerceIn(0.0, 0.25)
                    lastTickNs = nowNs

                    val beatsPerSecond = (song.bpm / 60.0) * state.songSpeed.toDouble()
                    songCurrentBeat += dtSeconds * beatsPerSecond

                    while (songEventIndex < activeSongEvents.size &&
                        activeSongEvents[songEventIndex].beat <= songCurrentBeat
                    ) {
                        val ev = activeSongEvents[songEventIndex]
                        songEventIndex++
                        if (ev.on) {
                            songPress(generation, ev.midi, ev.velocity)
                        } else {
                            songRelease(generation, ev.midi)
                        }
                    }

                    val progress = if (song.totalBeats > 0f) {
                        (songCurrentBeat / song.totalBeats.toDouble()).toFloat().coerceIn(0f, 1f)
                    } else {
                        1f
                    }
                    _songProgressState.value = progress

                    if (songCurrentBeat >= song.totalBeats.toDouble()) {
                        releaseAllSongNotes()
                        if (_uiState.value.songLoop) {
                            delay(350L)
                            if (generation != songGeneration) break
                            songCurrentBeat = 0.0
                            songEventIndex = 0
                            _songProgressState.value = 0f
                            lastTickNs = System.nanoTime()
                            continue
                        } else {
                            _songProgressState.value = 1f
                            delay(450L)
                            break
                        }
                    }

                    val nextBeat = if (songEventIndex < activeSongEvents.size) {
                        activeSongEvents[songEventIndex].beat.toDouble()
                    } else {
                        song.totalBeats.toDouble()
                    }
                    val beatsUntilNext = (nextBeat - songCurrentBeat).coerceAtLeast(0.0)
                    val msUntilNext = (beatsUntilNext / beatsPerSecond * 1000.0).toLong()
                    delay(msUntilNext.coerceIn(8L, 32L))
                }
            } finally {
                if (generation == songGeneration) {
                    releaseAllSongNotes()
                    activeSong = null
                    activeSongEvents = emptyList()
                    _songProgressState.value = 0f
                    _uiState.update { state ->
                        if (state.playingSongId == song.id) {
                            state.copy(
                                playingSongId = null,
                                songTitle = null,
                                songPaused = false,
                                songDurationSeconds = 0f,
                            )
                        } else {
                            state
                        }
                    }
                }
            }
        }
    }

    fun toggleSongPause() {
        val state = _uiState.value
        if (state.playingSongId == null) return
        val nextPaused = !state.songPaused
        if (nextPaused) {
            releaseAllSongNotes()
        }
        _uiState.update { it.copy(songPaused = nextPaused) }
    }

    fun seekSong(progress: Float) {
        val song = activeSong ?: return
        val safe = progress.coerceIn(0f, 1f)
        releaseAllSongNotes()
        val targetBeat = safe.toDouble() * song.totalBeats.toDouble()
        songCurrentBeat = targetBeat
        // Advance eventIndex to first event at or after targetBeat
        var idx = 0
        while (idx < activeSongEvents.size && activeSongEvents[idx].beat < targetBeat) {
            idx++
        }
        songEventIndex = idx
        _songProgressState.value = safe
    }

    fun cycleSongSpeed() {
        val current = _uiState.value.songSpeed
        val index = SONG_SPEED_OPTIONS.indexOfFirst { abs(it - current) < 0.01f }
        val next = SONG_SPEED_OPTIONS[(index + 1) % SONG_SPEED_OPTIONS.size]
        _uiState.update { it.copy(songSpeed = next) }
    }

    fun setSongSpeed(speed: Float) {
        _uiState.update { it.copy(songSpeed = speed.coerceIn(0.5f, 1.5f)) }
    }

    fun toggleSongLoop() {
        _uiState.update { it.copy(songLoop = !it.songLoop) }
    }

    fun stopSong() {
        stopSongInternal()
        _songProgressState.value = 0f
        _uiState.update {
            it.copy(
                playingSongId = null,
                songTitle = null,
                songPaused = false,
                songDurationSeconds = 0f,
            )
        }
    }

    private fun stopSongInternal() {
        songGeneration++
        songJob?.cancel()
        songJob = null
        activeSong = null
        activeSongEvents = emptyList()
        releaseAllSongNotes()
    }

    private fun releaseAllSongNotes() {
        if (songHeld.isEmpty()) return
        val toRelease = songHeld.toList()
        songHeld.clear()
        toRelease.forEach { midi ->
            if (!userHeld.containsKey(midi) && engine.isReady) {
                engine.noteOff(midi)
            }
        }
        publishVisualState()
    }

    private fun songPress(generation: Long, midi: Int, velocity: Float) {
        if (generation != songGeneration) return
        val added = songHeld.add(midi)
        if (!added) return
        sustainedHeld.remove(midi)
        if (!userHeld.containsKey(midi)) {
            engine.noteOn(midi, velocity)
        }
        publishVisualState()
    }

    private fun songRelease(generation: Long, midi: Int) {
        if (generation != songGeneration) return
        if (!songHeld.remove(midi)) return
        val state = _uiState.value
        if (!userHeld.containsKey(midi)) {
            engine.noteOff(midi)
            if (state.sustainOn || (state.sostenutoOn && midi in sostenutoCaptured)) {
                sustainedHeld.add(midi)
            }
        }
        publishVisualState()
    }

    private companion object {
        const val PEDAL_LATCH_TAP_MS = 280L
    }
}
