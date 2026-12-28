package com.nocturne.piano.ui.components

import android.graphics.Paint as AndroidPaint
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nocturne.piano.KeyboardVisualState
import com.nocturne.piano.model.FullKeyboardGeometry
import com.nocturne.piano.model.KEYBOARD_BLACK_KEYS
import com.nocturne.piano.model.KEYBOARD_WHITE_MIDIS
import com.nocturne.piano.model.KeyLabelMode
import com.nocturne.piano.model.Music
import com.nocturne.piano.model.keyboardRangeAt
import com.nocturne.piano.model.touchVelocity
import com.nocturne.piano.ui.theme.Burgundy
import com.nocturne.piano.ui.theme.BurgundyDeep
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.GoldDeep
import com.nocturne.piano.ui.theme.Ink
import com.nocturne.piano.ui.theme.InkDeep
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.SongBlue
import com.nocturne.piano.ui.theme.SongBlueBright
import com.nocturne.piano.ui.theme.SongBlueDeep
import com.nocturne.piano.ui.theme.SustainAmber
import kotlin.math.max

/** Populates [this] path with sharp 90° top corners and micro-rounded bottom corners. */
private fun Path.setBottomRoundedRect(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    bottomRadius: Float,
) {
    reset()
    val r = CornerRadius(bottomRadius, bottomRadius)
    addRoundRect(
        RoundRect(
            left = left,
            top = top,
            right = right,
            bottom = bottom,
            topLeftCornerRadius = CornerRadius.Zero,
            topRightCornerRadius = CornerRadius.Zero,
            bottomRightCornerRadius = r,
            bottomLeftCornerRadius = r,
        ),
    )
}

@Composable
fun PianoKeyboard(
    startWhite: Float,
    visibleWhiteKeys: Float,
    visualStateProvider: () -> KeyboardVisualState,
    keyLabelMode: KeyLabelMode,
    baseVelocity: Float,
    dynamicVelocityEnabled: Boolean,
    hapticsEnabled: Boolean,
    onNoteOn: (Int, Float) -> Unit,
    onNoteOff: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val view = LocalView.current
    val density = LocalDensity.current

    val outerRadiusDp = 10.dp
    val feltPx = with(density) { 12.dp.toPx() }
    val cheekPx = with(density) { 6.dp.toPx() }
    val bottomRailPx = with(density) { 2.dp.toPx() }
    val keyGapPx = max(1f, with(density) { 0.85.dp.toPx() })
    val whiteBottomCornerPx = with(density) { 3.5.dp.toPx() }
    val blackBottomCornerPx = with(density) { 2.5.dp.toPx() }
    val lipHeightPx = with(density) { 4.5.dp.toPx() }
    val pressedLipHeightPx = with(density) { 2.5.dp.toPx() }
    val bottomPadPx = with(density) { 9.dp.toPx() }
    val labelAllThreshold = with(density) { 28.dp.toPx() }
    val labelTextPx = with(density) { 10.5.sp.toPx() }
    val compactLabelTextPx = with(density) { 11.sp.toPx() }
    val blackTolerancePx = with(density) { 2.dp.toPx() }
    val seamHysteresisPx = with(density) { 3.dp.toPx() }

    val range = keyboardRangeAt(startWhite, visibleWhiteKeys)

    val latestOnNoteOn by rememberUpdatedState(onNoteOn)
    val latestOnNoteOff by rememberUpdatedState(onNoteOff)
    val latestVelocity by rememberUpdatedState(baseVelocity)
    val latestDynamicVelocity by rememberUpdatedState(dynamicVelocityEnabled)
    val latestHaptics by rememberUpdatedState(hapticsEnabled)
    val latestStartWhite by rememberUpdatedState(startWhite)
    val latestVisibleWhiteKeys by rememberUpdatedState(visibleWhiteKeys)
    val latestVisualStateProvider by rememberUpdatedState(visualStateProvider)
    val latestLabelMode by rememberUpdatedState(keyLabelMode)

    val whiteLabelPaint = remember {
        AndroidPaint(AndroidPaint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = AndroidPaint.Align.CENTER
        }
    }

    Box(
        modifier = modifier
            .clip(RoundedCornerShape(outerRadiusDp))
            .background(InkDeep)
            .systemGestureExclusion()
            .semantics {
                contentDescription =
                    "钢琴键盘，${Music.plainNoteName(range.first)} 到 ${Music.plainNoteName(range.last)}，支持多指触控与滑奏"
            }
            .pointerInput(Unit) {
                val tracked = mutableMapOf<PointerId, Int?>()
                var cachedGeometry: FullKeyboardGeometry? = null
                var cachedStart = Float.NaN
                var cachedVisible = Float.NaN
                var cachedW = 0
                var cachedH = 0

                try {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            val curStart = latestStartWhite
                            val curVisible = latestVisibleWhiteKeys
                            val geometry = if (
                                cachedGeometry != null &&
                                cachedStart == curStart &&
                                cachedVisible == curVisible &&
                                cachedW == size.width &&
                                cachedH == size.height
                            ) {
                                cachedGeometry!!
                            } else {
                                FullKeyboardGeometry(
                                    viewportStartWhite = curStart,
                                    visibleWhiteKeys = curVisible,
                                    width = size.width.toFloat(),
                                    height = size.height.toFloat(),
                                    feltHeight = feltPx,
                                    sideInset = cheekPx,
                                    bottomInset = bottomRailPx,
                                ).also {
                                    cachedGeometry = it
                                    cachedStart = curStart
                                    cachedVisible = curVisible
                                    cachedW = size.width
                                    cachedH = size.height
                                }
                            }

                            for (change in event.changes) {
                                val pointerId = change.id
                                if (!change.pressed) {
                                    if (tracked.containsKey(pointerId)) {
                                        tracked.remove(pointerId)?.let { latestOnNoteOff(it) }
                                    }
                                    continue
                                }

                                val wasTracked = tracked.containsKey(pointerId)
                                val previous = tracked[pointerId]
                                val hit = geometry.hitTest(
                                    x = change.position.x,
                                    y = change.position.y,
                                    previousMidi = previous,
                                    isInitialPress = !wasTracked,
                                    blackTolerancePx = blackTolerancePx,
                                    seamHysteresisPx = seamHysteresisPx,
                                )

                                if (!wasTracked || previous != hit) {
                                    if (previous != null) latestOnNoteOff(previous)
                                    if (hit != null) {
                                        // Normalize Y against blackHeight for black keys so they aren't 25-35% quieter
                                        val keySpan = if (Music.isBlack(hit)) {
                                            geometry.blackHeight
                                        } else {
                                            geometry.keyHeight
                                        }
                                        val localY = (change.position.y - geometry.keyTop)
                                            .coerceIn(0f, keySpan)
                                        val velocity = if (latestDynamicVelocity) {
                                            touchVelocity(localY, keySpan, latestVelocity)
                                        } else {
                                            latestVelocity
                                        }
                                        latestOnNoteOn(hit, velocity)
                                        if (latestHaptics) {
                                            view.performHapticFeedback(
                                                HapticFeedbackConstants.KEYBOARD_TAP,
                                            )
                                        }
                                    }
                                    tracked[pointerId] = hit
                                }
                                change.consume()
                            }
                        }
                    }
                } finally {
                    tracked.values.filterNotNull().forEach(latestOnNoteOff)
                }
            }
            .drawWithCache {
                // Pre-allocate paths and cache height-dependent brushes for zero per-frame allocations
                val keyPath = Path()
                val shadowPath = Path()
                val lipPath = Path()

                val keyTop = feltPx
                val keyBottom = (size.height - bottomRailPx).coerceAtLeast(feltPx + 1f)
                val keyHeight = (keyBottom - keyTop).coerceAtLeast(1f)
                val blackTop = keyTop
                val blackHeight = keyHeight * 0.62f

                val chassisBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFF191518), Color(0xFF0A0B0E)),
                    startY = 0f,
                    endY = size.height,
                )
                val feltBrush = Brush.horizontalGradient(
                    colors = listOf(BurgundyDeep, Burgundy, Color(0xFF733943), BurgundyDeep),
                    startX = cheekPx,
                    endX = (size.width - cheekPx).coerceAtLeast(cheekPx + 1f),
                )
                val cheekBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFF23252C), Color(0xFF13151A), Color(0xFF0A0B0E)),
                    startY = 0f,
                    endY = size.height,
                )
                val whiteIdleBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFFFCF8F0), Color(0xFFF1E8D8), Color(0xFFDED3C0)),
                    startY = keyTop,
                    endY = keyBottom,
                )
                val whiteUserBrush = Brush.verticalGradient(
                    colors = listOf(GoldBright, Gold, Color(0xFFC89F65)),
                    startY = keyTop,
                    endY = keyBottom,
                )
                val whiteSongBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFFE3F2FF), SongBlueBright, SongBlue),
                    startY = keyTop,
                    endY = keyBottom,
                )
                val blackIdleBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFF32363E), Color(0xFF16181D), Color(0xFF060709)),
                    startY = blackTop,
                    endY = blackTop + blackHeight,
                )
                val blackUserBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFFA68859), Color(0xFF5E4930), Color(0xFF2B2118)),
                    startY = blackTop,
                    endY = blackTop + blackHeight,
                )
                val blackSongBrush = Brush.verticalGradient(
                    colors = listOf(Color(0xFF66A8F5), Color(0xFF2E5C99), Color(0xFF142847)),
                    startY = blackTop,
                    endY = blackTop + blackHeight,
                )
                val sustainRimBrush = Brush.verticalGradient(
                    colors = listOf(Color.Transparent, SustainAmber.copy(alpha = 0.55f)),
                    startY = keyBottom - 16.dp.toPx(),
                    endY = keyBottom,
                )
                val activeGlowBrush = Brush.horizontalGradient(
                    colors = listOf(Color.Transparent, Gold.copy(alpha = 0.22f), Color.Transparent),
                )

                val outerRadiusPx = outerRadiusDp.toPx()
                val stroke1Dp = 1.dp.toPx()
                val stroke08Dp = 0.8.dp.toPx()
                val stroke2Dp = 2.dp.toPx()
                val shadowOffsetX = 1.2.dp.toPx()
                val blackShadowX = 1.6.dp.toPx()
                val blackShadowY = 2.4.dp.toPx()
                val blackSpecTopOffset = 3.dp.toPx()
                val blackBevelInset = 5.dp.toPx()
                val c4DotRadius = 2.8.dp.toPx()
                val sustainDotRadius = 2.4.dp.toPx()

                onDrawBehind {
                    val curStart = latestStartWhite
                    val curVisible = latestVisibleWhiteKeys
                    val visual = latestVisualStateProvider()
                    val labelMode = latestLabelMode

                    val geometry = FullKeyboardGeometry(
                        viewportStartWhite = curStart,
                        visibleWhiteKeys = curVisible,
                        width = size.width,
                        height = size.height,
                        feltHeight = feltPx,
                        sideInset = cheekPx,
                        bottomInset = bottomRailPx,
                    )
                    val whiteWidth = geometry.whiteWidth
                    val kbLeft = geometry.keybedLeft
                    val kbRight = geometry.keybedRight
                    val kbWidth = geometry.keybedWidth

                    // 1. Ebony outer chassis background
                    drawRect(brush = chassisBrush)

                    // 2. Crisp rectangular inner keybed opening (keys never chewed by outer rounded corners)
                    clipRect(
                        left = kbLeft,
                        top = keyTop,
                        right = kbRight,
                        bottom = keyBottom,
                    ) {
                        // Dark keybed well behind white-key gaps
                        drawRect(
                            color = Color(0xFF0A0B0E),
                            topLeft = Offset(kbLeft, keyTop),
                            size = Size(kbWidth, keyHeight),
                        )

                        val showAllWhiteLabels = whiteWidth >= labelAllThreshold

                        // 2a. White keys (sharp 90° top corners flush against red felt, 3.5dp bottom corners)
                        for (index in KEYBOARD_WHITE_MIDIS.indices) {
                            val midi = KEYBOARD_WHITE_MIDIS[index]
                            val left = geometry.whiteLeft(index)
                            if (left + whiteWidth <= kbLeft || left >= kbRight) continue

                            val isUser = midi in visual.userActiveNotes
                            val isSong = !isUser && (midi in visual.songActiveNotes)
                            val isPressed = isUser || isSong
                            val isSustained = !isPressed && (midi in visual.sustainedNotes)

                            val kLeft = left + keyGapPx * 0.5f
                            val kWidth = (whiteWidth - keyGapPx).coerceAtLeast(1f)
                            val kRight = kLeft + kWidth
                            val kTop = keyTop
                            val kBottom = keyBottom

                            // Subtle key-dip shadow reduction when pressed
                            if (!isPressed) {
                                shadowPath.setBottomRoundedRect(
                                    left = kLeft + shadowOffsetX,
                                    top = kTop + 1f,
                                    right = kRight + shadowOffsetX * 0.5f,
                                    bottom = kBottom,
                                    bottomRadius = whiteBottomCornerPx,
                                )
                                drawPath(path = shadowPath, color = Color.Black.copy(alpha = 0.42f))
                            }

                            keyPath.setBottomRoundedRect(
                                left = kLeft,
                                top = kTop,
                                right = kRight,
                                bottom = kBottom,
                                bottomRadius = whiteBottomCornerPx,
                            )
                            val bodyBrush = when {
                                isUser -> whiteUserBrush
                                isSong -> whiteSongBrush
                                else -> whiteIdleBrush
                            }
                            drawPath(path = keyPath, brush = bodyBrush)

                            // Sustained / Sostenuto warm amber bottom rim glow
                            if (isSustained) {
                                drawPath(path = keyPath, brush = sustainRimBrush)
                            }

                            // Bottom lip (shorter when depressed to simulate key dip)
                            val curLipH = if (isPressed) pressedLipHeightPx else lipHeightPx
                            lipPath.setBottomRoundedRect(
                                left = kLeft,
                                top = kBottom - curLipH,
                                right = kRight,
                                bottom = kBottom,
                                bottomRadius = whiteBottomCornerPx,
                            )
                            val lipColor = when {
                                isUser -> GoldDeep.copy(alpha = 0.52f)
                                isSong -> SongBlueDeep.copy(alpha = 0.55f)
                                isSustained -> SustainAmber.copy(alpha = 0.85f)
                                else -> Color(0xFFB8AC97)
                            }
                            drawPath(path = lipPath, color = lipColor)

                            // Subtle top specular highlight when unpressed
                            if (!isPressed) {
                                drawLine(
                                    color = Color.White.copy(alpha = 0.55f),
                                    start = Offset(kLeft + kWidth * 0.14f, kTop + 1f),
                                    end = Offset(kRight - kWidth * 0.14f, kTop + 1f),
                                    strokeWidth = stroke1Dp,
                                    cap = StrokeCap.Round,
                                )
                            }

                            // Middle C (C4 = MIDI 60) gold reference dot
                            val isMiddleC = midi == 60
                            val dotY = kBottom - bottomPadPx - compactLabelTextPx - 5.dp.toPx()
                            if (isMiddleC) {
                                drawCircle(
                                    color = if (isUser) Ink.copy(alpha = 0.72f) else GoldDeep,
                                    radius = c4DotRadius,
                                    center = Offset(kLeft + kWidth * 0.5f, dotY),
                                )
                                drawCircle(
                                    color = GoldBright,
                                    radius = c4DotRadius * 0.55f,
                                    center = Offset(kLeft + kWidth * 0.5f, dotY),
                                )
                            } else if (isSustained) {
                                drawCircle(
                                    color = SustainAmber,
                                    radius = sustainDotRadius,
                                    center = Offset(kLeft + kWidth * 0.5f, dotY),
                                )
                            }

                            // White key labels respecting KeyLabelMode
                            val isC = Music.pitchClass(midi) == 0
                            val label: String? = when (labelMode) {
                                KeyLabelMode.Off -> null
                                KeyLabelMode.COnly -> if (isC) Music.plainNoteName(midi) else null
                                KeyLabelMode.All -> when {
                                    showAllWhiteLabels -> Music.plainNoteName(midi)
                                    isC -> Music.plainNoteName(midi)
                                    else -> null
                                }
                                KeyLabelMode.Solfege -> when {
                                    isC -> "Do${Music.octave(midi)}"
                                    showAllWhiteLabels -> Music.solfege(midi)
                                    else -> null
                                }
                            }
                            if (label != null) {
                                whiteLabelPaint.textSize =
                                    if (showAllWhiteLabels) labelTextPx else compactLabelTextPx
                                whiteLabelPaint.color = when {
                                    isUser -> Ink.toArgb()
                                    isSong -> Color(0xFF0A1B33).toArgb()
                                    isMiddleC -> Color(0xFF7A5622).toArgb()
                                    else -> Color(0xFF3F3830).toArgb()
                                }
                                whiteLabelPaint.alpha = 255
                                drawContext.canvas.nativeCanvas.drawText(
                                    label,
                                    kLeft + kWidth * 0.5f,
                                    kBottom - bottomPadPx,
                                    whiteLabelPaint,
                                )
                            }
                        }

                        // 2b. Black keys (sharp 90° top corners flush against red felt, 2.5dp bottom corners)
                        // Half-clipped boundary black keys (< 45% visible) are suppressed
                        for (key in KEYBOARD_BLACK_KEYS) {
                            if (!geometry.isBlackKeyVisible(key.anchorWhiteIndex)) continue
                            val left = geometry.blackLeft(key.anchorWhiteIndex)
                            val bWidth = geometry.blackWidth
                            val right = left + bWidth
                            val bBottom = blackTop + geometry.blackHeight

                            val isUser = key.midi in visual.userActiveNotes
                            val isSong = !isUser && (key.midi in visual.songActiveNotes)
                            val isPressed = isUser || isSong
                            val isSustained = !isPressed && (key.midi in visual.sustainedNotes)

                            // Drop shadow (smaller when depressed)
                            val sX = if (isPressed) blackShadowX * 0.45f else blackShadowX
                            val sY = if (isPressed) blackShadowY * 0.45f else blackShadowY
                            shadowPath.setBottomRoundedRect(
                                left = left + sX,
                                top = blackTop,
                                right = right + sX,
                                bottom = bBottom + sY,
                                bottomRadius = blackBottomCornerPx,
                            )
                            drawPath(
                                path = shadowPath,
                                color = Color.Black.copy(alpha = if (isPressed) 0.38f else 0.56f),
                            )

                            keyPath.setBottomRoundedRect(
                                left = left,
                                top = blackTop,
                                right = right,
                                bottom = bBottom,
                                bottomRadius = blackBottomCornerPx,
                            )
                            val blackBrush = when {
                                isUser -> blackUserBrush
                                isSong -> blackSongBrush
                                else -> blackIdleBrush
                            }
                            drawPath(path = keyPath, brush = blackBrush)

                            // Vertical specular facet
                            drawRoundRect(
                                color = when {
                                    isUser -> GoldBright.copy(alpha = 0.52f)
                                    isSong -> SongBlueBright.copy(alpha = 0.55f)
                                    else -> Color.White.copy(alpha = 0.14f)
                                },
                                topLeft = Offset(left + bWidth * 0.16f, blackTop + blackSpecTopOffset),
                                size = Size(bWidth * 0.18f, geometry.blackHeight * 0.64f),
                                cornerRadius = CornerRadius(bWidth * 0.09f),
                            )

                            // Bottom bevel highlight (amber when sustained)
                            drawRoundRect(
                                color = when {
                                    isUser -> Gold.copy(alpha = 0.55f)
                                    isSong -> SongBlueBright.copy(alpha = 0.6f)
                                    isSustained -> SustainAmber.copy(alpha = 0.85f)
                                    else -> Color.White.copy(alpha = 0.11f)
                                },
                                topLeft = Offset(left + bWidth * 0.1f, bBottom - blackBevelInset),
                                size = Size(bWidth * 0.8f, stroke2Dp),
                                cornerRadius = CornerRadius(1f),
                            )
                        }

                        // Subtle bottom golden reflection when notes are sounding
                        if (visual.userActiveNotes.isNotEmpty() || visual.songActiveNotes.isNotEmpty()) {
                            drawRect(
                                brush = activeGlowBrush,
                                topLeft = Offset(kbLeft, keyBottom - 8.dp.toPx()),
                                size = Size(kbWidth, 8.dp.toPx()),
                            )
                        }
                    }

                    // 3. Top burgundy felt strip across the keybed opening
                    drawRect(
                        brush = feltBrush,
                        topLeft = Offset(kbLeft, 0f),
                        size = Size(kbWidth, feltPx),
                    )
                    drawLine(
                        color = Gold.copy(alpha = 0.48f),
                        start = Offset(kbLeft, feltPx - 1.25.dp.toPx()),
                        end = Offset(kbRight, feltPx - 1.25.dp.toPx()),
                        strokeWidth = stroke08Dp,
                    )
                    drawLine(
                        color = Color.Black.copy(alpha = 0.52f),
                        start = Offset(kbLeft, feltPx),
                        end = Offset(kbRight, feltPx),
                        strokeWidth = stroke2Dp,
                    )

                    // 4. Left & right ebony cheek blocks framing the keybed opening
                    drawRect(
                        brush = cheekBrush,
                        topLeft = Offset.Zero,
                        size = Size(cheekPx, size.height),
                    )
                    drawRect(
                        brush = cheekBrush,
                        topLeft = Offset(kbRight, 0f),
                        size = Size(cheekPx, size.height),
                    )
                    // Inner cheek-block vertical bevel seams
                    drawLine(
                        color = Color.White.copy(alpha = 0.08f),
                        start = Offset(cheekPx - stroke08Dp, 0f),
                        end = Offset(cheekPx - stroke08Dp, size.height),
                        strokeWidth = stroke08Dp,
                    )
                    drawLine(
                        color = Color.White.copy(alpha = 0.08f),
                        start = Offset(kbRight + stroke08Dp, 0f),
                        end = Offset(kbRight + stroke08Dp, size.height),
                        strokeWidth = stroke08Dp,
                    )

                    // 5. Slim bottom ebony rail
                    drawRect(
                        color = Color(0xFF0C0D11),
                        topLeft = Offset(0f, keyBottom),
                        size = Size(size.width, bottomRailPx),
                    )

                    // 6. Crisp outer frame border
                    drawRoundRect(
                        color = LineSoft,
                        style = Stroke(width = stroke1Dp),
                        cornerRadius = CornerRadius(outerRadiusPx),
                    )
                }
            },
    )
}
