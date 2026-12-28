package com.nocturne.piano.model

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

object Music {
    private val sharpNames = arrayOf("C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B")
    private val solfegeNames = arrayOf("Do", "Di", "Re", "Ri", "Mi", "Fa", "Fi", "Sol", "Si", "La", "Li", "Ti")
    private val blackPitchClasses = setOf(1, 3, 6, 8, 10)
    private val noteOffsets = mapOf(
        'C' to 0, 'D' to 2, 'E' to 4, 'F' to 5, 'G' to 7, 'A' to 9, 'B' to 11,
    )
    private val notePattern = Regex("^([A-G])(#|b)?(-?\\d+)$")

    fun pitchClass(midi: Int): Int = ((midi % 12) + 12) % 12

    fun isBlack(midi: Int): Boolean = pitchClass(midi) in blackPitchClasses

    fun octave(midi: Int): Int = Math.floorDiv(midi, 12) - 1

    fun noteName(midi: Int): String = sharpNames[pitchClass(midi)] + octave(midi)

    fun plainNoteName(midi: Int): String = sharpNames[pitchClass(midi)].replace("♯", "#") + octave(midi)

    fun solfege(midi: Int): String = solfegeNames[pitchClass(midi)]

    fun fullSolfege(midi: Int): String = solfegeNames[pitchClass(midi)] + octave(midi)

    /** Parses note names such as C4, F#5, Bb3. C4 is MIDI 60. */
    fun midi(note: String): Int {
        val match = notePattern.matchEntire(note.trim())
            ?: throw IllegalArgumentException("Invalid note name: $note")
        val base = noteOffsets.getValue(match.groupValues[1][0])
        val accidental = when (match.groupValues[2]) {
            "#" -> 1
            "b" -> -1
            else -> 0
        }
        return (match.groupValues[3].toInt() + 1) * 12 + base + accidental
    }
}

data class BlackKey(val midi: Int, val anchorWhiteIndex: Int)

class KeyboardLayout(val startMidi: Int, val endMidi: Int) {
    val whiteMidis: IntArray
    val blackKeys: List<BlackKey>

    init {
        require(endMidi > startMidi) { "Keyboard range must contain at least two notes" }
        require(!Music.isBlack(startMidi) && !Music.isBlack(endMidi)) {
            "Keyboard ranges must start and end on white keys"
        }
        whiteMidis = (startMidi..endMidi).filterNot { Music.isBlack(it) }.toIntArray()
        blackKeys = (startMidi..endMidi)
            .filter { Music.isBlack(it) }
            .mapNotNull { midi ->
                val anchor = whiteMidis.count { it < midi }
                if (anchor in 1 until whiteMidis.size) BlackKey(midi, anchor) else null
            }
    }
}

class KeyboardGeometry(
    val layout: KeyboardLayout,
    val width: Float,
    val height: Float,
    val sideInset: Float,
    val feltHeight: Float,
    val blackHeightRatio: Float = 0.62f,
    val blackWidthRatio: Float = 0.62f,
) {
    val whiteWidth: Float = (width - sideInset * 2f) / layout.whiteMidis.size
    val keyTop: Float = feltHeight
    val keyHeight: Float = (height - feltHeight).coerceAtLeast(1f)
    val blackWidth: Float = whiteWidth * blackWidthRatio
    val blackHeight: Float = keyHeight * blackHeightRatio

    fun whiteLeft(index: Int): Float = sideInset + index * whiteWidth

    fun blackLeft(anchorWhiteIndex: Int): Float =
        sideInset + anchorWhiteIndex * whiteWidth - blackWidth * 0.5f

    fun hitTest(x: Float, y: Float): Int? {
        if (x < sideInset || x >= width - sideInset) return null
        if (y < 0f || y > height) return null
        val localX = x - sideInset
        if (whiteWidth <= 0.01f) return null
        if (y <= keyTop + blackHeight) {
            for (black in layout.blackKeys) {
                val left = black.anchorWhiteIndex * whiteWidth - blackWidth * 0.5f
                if (localX >= left && localX <= left + blackWidth) return black.midi
            }
        }
        val whiteIndex = floor(localX / whiteWidth).toInt()
            .coerceIn(0, layout.whiteMidis.lastIndex)
        return layout.whiteMidis[whiteIndex]
    }
}

class FullKeyboardGeometry(
    val viewportStartWhite: Float,
    val visibleWhiteKeys: Float,
    val width: Float,
    val height: Float,
    val feltHeight: Float,
    val sideInset: Float = 0f,
    val bottomInset: Float = 0f,
    val blackHeightRatio: Float = 0.62f,
    val blackWidthRatio: Float = 0.62f,
) {
    val keybedLeft: Float = sideInset
    val keybedRight: Float = (width - sideInset).coerceAtLeast(sideInset)
    val keybedWidth: Float = (keybedRight - keybedLeft).coerceAtLeast(1f)
    val whiteWidth: Float = keybedWidth / visibleWhiteKeys.coerceAtLeast(1f)
    val keyTop: Float = feltHeight
    val keyBottom: Float = (height - bottomInset).coerceAtLeast(feltHeight + 1f)
    val keyHeight: Float = (keyBottom - keyTop).coerceAtLeast(1f)
    val blackWidth: Float = whiteWidth * blackWidthRatio
    val blackHeight: Float = keyHeight * blackHeightRatio

    fun whiteLeft(whiteIndex: Int): Float =
        keybedLeft + (whiteIndex - viewportStartWhite) * whiteWidth

    fun blackLeft(anchorWhiteIndex: Int): Float =
        keybedLeft + (anchorWhiteIndex - viewportStartWhite) * whiteWidth - blackWidth * 0.5f

    /** Suppresses half-clipped boundary black keys (< 45% visible inside the keybed opening). */
    fun isBlackKeyVisible(anchorWhiteIndex: Int): Boolean {
        val left = blackLeft(anchorWhiteIndex)
        val right = left + blackWidth
        val visibleOverlap = min(right, keybedRight) - max(left, keybedLeft)
        return visibleOverlap >= blackWidth * 0.45f
    }

    fun hitTest(
        x: Float,
        y: Float,
        previousMidi: Int? = null,
        isInitialPress: Boolean = false,
        blackTolerancePx: Float = 0f,
        seamHysteresisPx: Float = 0f,
    ): Int? {
        if (x < keybedLeft || x >= keybedRight) return null
        if (isInitialPress && y < keyTop) return null
        val maxOvershoot = if (isInitialPress) 0f else keyHeight * 0.35f
        if (y < 0f || y > keyBottom + maxOvershoot) return null
        if (whiteWidth <= 0.01f) return null

        val effectiveY = y.coerceIn(keyTop, keyBottom)
        val blackTol = if (isInitialPress) blackTolerancePx else 0f

        // Seam hysteresis for an already-held black key during slide/glissando
        if (!isInitialPress && previousMidi != null && Music.isBlack(previousMidi) && seamHysteresisPx > 0f) {
            val prevBlack = KEYBOARD_BLACK_KEY_BY_MIDI[previousMidi]
            if (prevBlack != null && isBlackKeyVisible(prevBlack.anchorWhiteIndex)) {
                val prevLeft = blackLeft(prevBlack.anchorWhiteIndex)
                if (effectiveY <= keyTop + blackHeight + seamHysteresisPx &&
                    x >= prevLeft - seamHysteresisPx &&
                    x <= prevLeft + blackWidth + seamHysteresisPx
                ) {
                    return previousMidi
                }
            }
        }

        if (effectiveY <= keyTop + blackHeight + blackTol) {
            var bestMidi: Int? = null
            var bestDist = Float.MAX_VALUE
            for (black in KEYBOARD_BLACK_KEYS) {
                if (!isBlackKeyVisible(black.anchorWhiteIndex)) continue
                val left = blackLeft(black.anchorWhiteIndex)
                if (x >= left - blackTol && x <= left + blackWidth + blackTol) {
                    val center = left + blackWidth * 0.5f
                    val dist = abs(x - center)
                    if (dist < bestDist) {
                        bestDist = dist
                        bestMidi = black.midi
                    }
                }
            }
            if (bestMidi != null) return bestMidi
        }

        val absoluteWhite = viewportStartWhite + (x - keybedLeft) / whiteWidth
        val whiteIndex = floor(absoluteWhite).toInt()
            .coerceIn(0, KEYBOARD_WHITE_MIDIS.lastIndex)
        val candidate = KEYBOARD_WHITE_MIDIS[whiteIndex]

        // Seam hysteresis for an already-held white key to prevent micro-wiggle stutters
        if (!isInitialPress && previousMidi != null && !Music.isBlack(previousMidi) &&
            previousMidi != candidate && seamHysteresisPx > 0f
        ) {
            val prevWhiteIndex = KEYBOARD_WHITE_INDEX_BY_MIDI[previousMidi]
            if (prevWhiteIndex != null && abs(prevWhiteIndex - whiteIndex) == 1) {
                val prevLeft = whiteLeft(prevWhiteIndex)
                val prevRight = prevLeft + whiteWidth
                if (x >= prevLeft - seamHysteresisPx && x <= prevRight + seamHysteresisPx) {
                    return previousMidi
                }
            }
        }
        return candidate
    }
}

fun touchVelocity(y: Float, height: Float, baseVelocity: Float): Float {
    val depth = (y / height.coerceAtLeast(1f)).coerceIn(0f, 1f)
    return (baseVelocity * (0.55f + 0.75f * depth)).coerceIn(0.12f, 1f)
}
