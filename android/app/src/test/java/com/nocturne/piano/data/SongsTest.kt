package com.nocturne.piano.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class SongsTest {
    @Test
    fun libraryContainsCompletePlayableTracks() {
        assertEquals(5, SONGS.size)
        assertEquals(SONGS.size, SONGS.map { it.id }.distinct().size)
        assertEquals("安和桥", SONGS.single { it.id == "anheqiao" }.title)

        SONGS.forEach { song ->
            assertTrue(song.title.isNotBlank())
            assertTrue(song.events.isNotEmpty())
            assertTrue(song.bpm in 40..220)
            assertTrue(song.totalBeats > 0f)
            assertTrue(song.events.all { it.midi in 21..108 })
            assertTrue(song.events.all { it.durationBeats > 0f })
            assertTrue(song.events.all { it.velocity in 0.05f..1f })
            assertTrue(song.events.zipWithNext().all { (a, b) -> a.beat <= b.beat })
        }
    }

    @Test
    fun durationMatchesTempoAndBeatLength() {
        SONGS.forEach { song ->
            val expected = song.totalBeats * 60f / song.bpm
            assertTrue(abs(song.durationSeconds - expected) < 0.001f)
        }
    }
}
