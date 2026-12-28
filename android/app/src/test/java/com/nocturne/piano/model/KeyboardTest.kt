package com.nocturne.piano.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardTest {
    @Test
    fun twoOctaveLayoutBuildsExpectedKeys() {
        val layout = KeyboardLayout(Music.midi("C3"), Music.midi("C5"))
        assertEquals(15, layout.whiteMidis.size)
        assertEquals(48, layout.whiteMidis.first())
        assertEquals(72, layout.whiteMidis.last())
        assertEquals(10, layout.blackKeys.size)
        assertTrue(layout.blackKeys.all { Music.isBlack(it.midi) })
    }

    @Test
    fun hitTestPrefersBlackKeysOnlyInTheirUpperZone() {
        val layout = KeyboardLayout(Music.midi("C3"), Music.midi("C5"))
        val geometry = KeyboardGeometry(
            layout = layout,
            width = 750f,
            height = 212f,
            sideInset = 0f,
            feltHeight = 12f,
        )

        assertEquals(Music.midi("C#3"), geometry.hitTest(50f, 40f))
        assertEquals(Music.midi("D3"), geometry.hitTest(80f, 190f))
        assertEquals(Music.midi("C3"), geometry.hitTest(10f, 190f))
        assertNull(geometry.hitTest(-1f, 100f))
        assertNull(geometry.hitTest(100f, 240f))
    }

    @Test
    fun touchPositionIncreasesVelocity() {
        val soft = touchVelocity(10f, 200f, 0.72f)
        val hard = touchVelocity(190f, 200f, 0.72f)
        assertTrue(hard > soft)
        assertTrue(soft >= 0.12f)
        assertTrue(hard <= 1f)
    }

    @Test
    fun keyboardRangeSupportsContinuousWindow() {
        assertEquals(Music.midi("C3")..Music.midi("C6"), keyboardRangeAt(16, 22))
        assertEquals("C3 – C6", keyboardRangeLabel(16, 22))
        assertEquals(Music.midi("A0")..Music.midi("A4"), keyboardRangeAt(-5, 100))
        assertEquals("C3 – C6", keyboardRangeLabel(16.4f, 21.6f))
    }

    @Test
    fun keyboardWindowClampsZoomAndPan() {
        val clamped = clampKeyboardWindow(100f, 100f)
        assertEquals(23f, clamped.startWhite)
        assertEquals(29f, clamped.visibleWhiteKeys)

        val transformed = transformKeyboardWindow(
            current = KeyboardWindow(16f, 22f),
            zoom = 2f,
            panWhiteKeys = 3f,
            anchorFraction = 0.5f,
        )
        assertEquals(24.5f, transformed.startWhite)
        assertEquals(11f, transformed.visibleWhiteKeys)
    }

    @Test
    fun fractionalViewportHitTestsAndScalesContinuously() {
        val geometry = FullKeyboardGeometry(
            viewportStartWhite = 16.5f,
            visibleWhiteKeys = 20f,
            width = 1000f,
            height = 212f,
            feltHeight = 12f,
        )
        assertEquals(50f, geometry.whiteWidth)
        assertEquals(Music.midi("C3"), geometry.hitTest(20f, 150f))
        assertEquals(Music.midi("D3"), geometry.hitTest(30f, 150f))

        val aligned = FullKeyboardGeometry(
            viewportStartWhite = 16f,
            visibleWhiteKeys = 20f,
            width = 1000f,
            height = 212f,
            feltHeight = 12f,
        )
        assertEquals(Music.midi("C#3"), aligned.hitTest(50f, 40f))
    }

    @Test
    fun cheekBlocksFeltRejectionAndBoundaryBlackSuppressionWork() {
        val geometry = FullKeyboardGeometry(
            viewportStartWhite = 16f,
            visibleWhiteKeys = 20f,
            width = 1020f,
            height = 212f,
            feltHeight = 12f,
            sideInset = 10f,
            bottomInset = 2f,
        )
        assertEquals(50f, geometry.whiteWidth)
        // Presses on left/right cheek blocks are rejected
        assertNull(geometry.hitTest(5f, 120f, isInitialPress = true))
        assertNull(geometry.hitTest(1015f, 120f, isInitialPress = true))
        // Initial press on red felt strip is rejected
        assertNull(geometry.hitTest(60f, 6f, isInitialPress = true))
        // Normal press inside keybed works
        assertEquals(Music.midi("C3"), geometry.hitTest(25f, 160f, isInitialPress = true))
        // Nearest C anchor and responsive width helpers
        assertEquals(Music.midi("C3"), nearestCInWindow(16f, 22f))
        assertEquals(Music.midi("C4"), nearestCInWindow(17f, 15f))
        assertTrue(responsiveDefaultVisibleWhiteKeys(720f) in 14f..16f)
        assertEquals(22f, responsiveDefaultVisibleWhiteKeys(1200f))
    }
}
