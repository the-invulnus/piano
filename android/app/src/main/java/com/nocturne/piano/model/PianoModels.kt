package com.nocturne.piano.model

import kotlin.math.roundToInt

enum class SoundProfile(
    val id: Int,
    val title: String,
    val english: String,
    val description: String,
) {
    Studio(0, "录音棚", "STUDIO", "紧致近场与清晰颗粒"),
    Hall(1, "音乐厅", "CONCERT HALL", "宽阔厅堂与悠长余韵"),
    Chamber(2, "室内乐", "CHAMBER", "温暖木色与亲密自然"),
    ;

    companion object {
        fun fromId(id: Int): SoundProfile = entries.firstOrNull { it.id == id } ?: Studio
    }
}

data class MetronomeSignature(
    val id: Int,
    val label: String,
    val pulses: Int,
    val caption: String,
)

val metronomeSignatures = listOf(
    MetronomeSignature(0, "2/4", 2, "进行曲"),
    MetronomeSignature(1, "3/4", 3, "圆舞曲"),
    MetronomeSignature(2, "4/4", 4, "标准"),
    MetronomeSignature(3, "6/8", 6, "复合二拍"),
)

enum class MetronomeTone(val id: Int, val label: String) {
    Wood(0, "木鱼"),
    Electronic(1, "电子"),
}

enum class KeyLabelMode(val id: Int, val label: String) {
    All(0, "全部音名"),
    COnly(1, "仅 C 音"),
    Solfege(2, "唱名"),
    Off(3, "隐藏"),
    ;

    companion object {
        fun fromId(id: Int): KeyLabelMode = entries.firstOrNull { it.id == id } ?: All
    }
}

const val KEYBOARD_LOWEST_MIDI = 21
const val KEYBOARD_HIGHEST_MIDI = 108
const val KEYBOARD_WHITE_KEY_COUNT = 52
const val MIN_VISIBLE_WHITE_KEYS = 8
const val MAX_VISIBLE_WHITE_KEYS = 29
const val DEFAULT_VISIBLE_WHITE_KEYS = 22
const val DEFAULT_KEYBOARD_START_WHITE = 16f

val KEYBOARD_WHITE_MIDIS: IntArray =
    (KEYBOARD_LOWEST_MIDI..KEYBOARD_HIGHEST_MIDI)
        .filterNot(Music::isBlack)
        .toIntArray()

val KEYBOARD_WHITE_INDEX_BY_MIDI: Map<Int, Int> =
    KEYBOARD_WHITE_MIDIS.withIndex().associate { (index, midi) -> midi to index }

val KEYBOARD_BLACK_KEYS: List<BlackKey> =
    (KEYBOARD_LOWEST_MIDI..KEYBOARD_HIGHEST_MIDI)
        .filter(Music::isBlack)
        .mapNotNull { midi ->
            val anchor = KEYBOARD_WHITE_MIDIS.count { it < midi }
            if (anchor in 1 until KEYBOARD_WHITE_MIDIS.size) {
                BlackKey(midi, anchor)
            } else {
                null
            }
        }

val KEYBOARD_BLACK_KEY_BY_MIDI: Map<Int, BlackKey> =
    KEYBOARD_BLACK_KEYS.associateBy { it.midi }

data class KeyboardWindow(
    val startWhite: Float,
    val visibleWhiteKeys: Float,
)

fun clampKeyboardWindow(startWhite: Float, visibleWhiteKeys: Float): KeyboardWindow {
    val visible = visibleWhiteKeys.coerceIn(
        MIN_VISIBLE_WHITE_KEYS.toFloat(),
        MAX_VISIBLE_WHITE_KEYS.toFloat(),
    )
    val maxStart = (KEYBOARD_WHITE_KEY_COUNT - visible).coerceAtLeast(0f)
    return KeyboardWindow(
        startWhite = startWhite.coerceIn(0f, maxStart),
        visibleWhiteKeys = visible,
    )
}

fun transformKeyboardWindow(
    current: KeyboardWindow,
    zoom: Float,
    panWhiteKeys: Float,
    anchorFraction: Float,
): KeyboardWindow {
    val safe = clampKeyboardWindow(current.startWhite, current.visibleWhiteKeys)
    val anchor = anchorFraction.coerceIn(0f, 1f)
    val anchorWhite = safe.startWhite + safe.visibleWhiteKeys * anchor
    val targetVisible = safe.visibleWhiteKeys / zoom.coerceAtLeast(0.01f)
    val targetStart = anchorWhite + panWhiteKeys - targetVisible * anchor
    return clampKeyboardWindow(targetStart, targetVisible)
}

fun keyboardRangeAt(startWhiteIndex: Int, visibleWhiteKeys: Int): IntRange {
    val visible = visibleWhiteKeys.coerceIn(
        MIN_VISIBLE_WHITE_KEYS,
        MAX_VISIBLE_WHITE_KEYS,
    )
    val start = startWhiteIndex.coerceIn(0, KEYBOARD_WHITE_KEY_COUNT - visible)
    return KEYBOARD_WHITE_MIDIS[start]..KEYBOARD_WHITE_MIDIS[start + visible - 1]
}

fun keyboardRangeAt(startWhite: Float, visibleWhiteKeys: Float): IntRange =
    keyboardRangeAt(startWhite.roundToInt(), visibleWhiteKeys.roundToInt())

fun keyboardRangeLabel(startWhiteIndex: Int, visibleWhiteKeys: Int): String {
    val range = keyboardRangeAt(startWhiteIndex, visibleWhiteKeys)
    return "${Music.plainNoteName(range.first)} – ${Music.plainNoteName(range.last)}"
}

fun keyboardRangeLabel(startWhite: Float, visibleWhiteKeys: Float): String =
    keyboardRangeLabel(startWhite.roundToInt(), visibleWhiteKeys.roundToInt())

/** Computes a comfortable first-launch white key count targeting ~48dp per white key. */
fun responsiveDefaultVisibleWhiteKeys(screenWidthDp: Float): Float {
    val estimated = (screenWidthDp / 48f).roundToInt()
    return estimated.coerceIn(14, DEFAULT_VISIBLE_WHITE_KEYS).toFloat()
}

/** Returns the white-key center coordinate (0..52) for any MIDI note (21..108). */
fun whitePositionForMidi(midi: Int): Float {
    val clamped = midi.coerceIn(KEYBOARD_LOWEST_MIDI, KEYBOARD_HIGHEST_MIDI)
    val whiteIndex = KEYBOARD_WHITE_INDEX_BY_MIDI[clamped]
    if (whiteIndex != null) return whiteIndex + 0.5f
    val black = KEYBOARD_BLACK_KEY_BY_MIDI[clamped]
    return black?.anchorWhiteIndex?.toFloat() ?: 23.5f
}

/** Anchors physical keyboard `Z` to the lowest C inside the visible window (or nearest C). */
fun nearestCInWindow(startWhite: Float, visibleWhiteKeys: Float): Int {
    val range = keyboardRangeAt(startWhite, visibleWhiteKeys)
    val firstCInRange = (range.first..range.last).firstOrNull { Music.pitchClass(it) == 0 }
    if (firstCInRange != null) return firstCInRange
    // Fallback to nearest C to the start of the range
    val rem = Music.pitchClass(range.first)
    val candidate = if (rem <= 6) range.first - rem else range.first + (12 - rem)
    return candidate.coerceIn(24, 96)
}

/** Frames the keyboard window cleanly around a song's note range. */
fun frameKeyboardWindowForSong(
    minMidi: Int,
    maxMidi: Int,
    currentVisibleWhiteKeys: Float,
): KeyboardWindow {
    val lowWhite = whitePositionForMidi(minMidi).toInt().coerceIn(0, KEYBOARD_WHITE_KEY_COUNT - 1)
    val highWhite = whitePositionForMidi(maxMidi).toInt().coerceIn(lowWhite, KEYBOARD_WHITE_KEY_COUNT - 1)
    val neededSpan = (highWhite - lowWhite + 3).coerceIn(
        MIN_VISIBLE_WHITE_KEYS,
        MAX_VISIBLE_WHITE_KEYS,
    )
    val targetVisible = maxOf(currentVisibleWhiteKeys.roundToInt(), neededSpan)
        .coerceIn(MIN_VISIBLE_WHITE_KEYS, MAX_VISIBLE_WHITE_KEYS)
        .toFloat()
    val centerWhite = (lowWhite + highWhite + 1) * 0.5f
    val targetStart = (centerWhite - targetVisible * 0.5f).roundToInt().toFloat()
    return clampKeyboardWindow(targetStart, targetVisible)
}
