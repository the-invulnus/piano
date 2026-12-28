package com.nocturne.piano.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class MusicTest {
    @Test
    fun parsesNoteNamesToMidi() {
        assertEquals(21, Music.midi("A0"))
        assertEquals(60, Music.midi("C4"))
        assertEquals(69, Music.midi("A4"))
        assertEquals(78, Music.midi("F#5"))
        assertEquals(58, Music.midi("Bb3"))
        assertEquals(108, Music.midi("C8"))
    }

    @Test
    fun formatsNoteNamesAndSolfege() {
        assertEquals("C4", Music.noteName(60))
        assertEquals("C♯4", Music.noteName(61))
        assertEquals("Do", Music.solfege(60))
        assertEquals("Di", Music.solfege(61))
        assertEquals("Si", Music.solfege(68))
        assertEquals("La", Music.solfege(69))
        assertEquals("Ti", Music.solfege(71))
        assertEquals(4, Music.octave(60))
        assertEquals(0, Music.octave(21))
    }

    @Test
    fun identifiesBlackKeys() {
        assertTrue(Music.isBlack(61))
        assertTrue(Music.isBlack(70))
        assertFalse(Music.isBlack(60))
        assertFalse(Music.isBlack(64))
    }

    @Test
    fun rejectsInvalidNoteNames() {
        assertThrows(IllegalArgumentException::class.java) { Music.midi("H4") }
        assertThrows(IllegalArgumentException::class.java) { Music.midi("C") }
        assertThrows(IllegalArgumentException::class.java) { Music.midi("C##4") }
    }
}
