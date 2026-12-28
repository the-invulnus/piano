package com.nocturne.piano.ui.components

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.GoldDeep
import com.nocturne.piano.ui.theme.Ink
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.TextTertiary

@Composable
fun PianoPedals(
    state: PianoUiState,
    onSoftDown: () -> Unit,
    onSoftUp: () -> Unit,
    onSostenutoDown: () -> Unit,
    onSostenutoUp: () -> Unit,
    onSustainDown: () -> Unit,
    onSustainUp: () -> Unit,
    onSoftAccessibility: () -> Unit,
    onSostenutoAccessibility: () -> Unit,
    onSustainAccessibility: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 50.dp,
) {
    // Recessed dark pedal tray with concentric radii (outer 12.dp, padding 4.dp -> inner buttons 8.dp)
    val trayShape = RoundedCornerShape(12.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(trayShape)
            .background(Color(0xFF07080B))
            .border(1.dp, Color(0x16FFFFFF), trayShape)
            .padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        // Standard grand piano pedal order: Left = Soft (柔音), Center = Sostenuto (选择延音), Right = Sustain (延音)
        PedalButton(
            title = "柔音",
            status = when {
                state.softLatched -> "已锁定"
                state.softOn -> "柔化中"
                else -> "轻点锁定"
            },
            active = state.softOn,
            latched = state.softLatched,
            hapticsEnabled = state.hapticsEnabled,
            stateDescription = when {
                state.softLatched -> "已锁定"
                state.softOn -> "踩下中"
                else -> "未踩下"
            },
            onDown = onSoftDown,
            onUp = onSoftUp,
            onAccessibilityClick = onSoftAccessibility,
            height = height,
            modifier = Modifier.weight(0.9f),
        )
        PedalButton(
            title = "选择延音",
            status = when {
                state.sostenutoLatched -> "已锁定"
                state.sostenutoOn -> "保持中"
                else -> "轻点锁定"
            },
            active = state.sostenutoOn,
            latched = state.sostenutoLatched,
            hapticsEnabled = state.hapticsEnabled,
            stateDescription = when {
                state.sostenutoLatched -> "已锁定"
                state.sostenutoOn -> "踩下中"
                else -> "未踩下"
            },
            onDown = onSostenutoDown,
            onUp = onSostenutoUp,
            onAccessibilityClick = onSostenutoAccessibility,
            height = height,
            modifier = Modifier.weight(0.96f),
        )
        PedalButton(
            title = "延音",
            status = when {
                state.sustainLatched -> "已锁定"
                state.sustainOn -> "踩下中"
                else -> "轻点锁定"
            },
            active = state.sustainOn,
            latched = state.sustainLatched,
            hapticsEnabled = state.hapticsEnabled,
            stateDescription = when {
                state.sustainLatched -> "已锁定"
                state.sustainOn -> "踩下中"
                else -> "未踩下"
            },
            onDown = onSustainDown,
            onUp = onSustainUp,
            onAccessibilityClick = onSustainAccessibility,
            height = height,
            modifier = Modifier.weight(1.14f),
        )
    }
}

@Composable
private fun PedalButton(
    title: String,
    status: String,
    active: Boolean,
    latched: Boolean,
    hapticsEnabled: Boolean,
    stateDescription: String,
    onDown: () -> Unit,
    onUp: () -> Unit,
    onAccessibilityClick: () -> Unit,
    height: Dp,
    modifier: Modifier = Modifier,
) {
    val view = LocalView.current
    val shape = RoundedCornerShape(8.dp)
    val latestDown by rememberUpdatedState(onDown)
    val latestUp by rememberUpdatedState(onUp)
    val latestAccessibility by rememberUpdatedState(onAccessibilityClick)
    val latestHaptics by rememberUpdatedState(hapticsEnabled)

    val background = if (active) {
        Brush.verticalGradient(listOf(Color(0xFF3A2E1F), Color(0xFF1D1711)))
    } else {
        Brush.verticalGradient(listOf(Color(0xFF1A1D23), Color(0xFF0E1014)))
    }

    Row(
        modifier = modifier
            .heightIn(min = height)
            .clip(shape)
            .background(background)
            .border(
                width = 1.dp,
                color = if (active) Gold.copy(alpha = 0.72f) else LineSoft,
                shape = shape,
            )
            .semantics(mergeDescendants = true) {
                role = Role.Button
                contentDescription = "${title}踏板，$status"
                this.stateDescription = stateDescription
                onClick(label = title) {
                    latestAccessibility()
                    true
                }
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    latestDown()
                    if (latestHaptics) {
                        view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    }
                    try {
                        waitForUpOrCancellation()?.consume()
                    } finally {
                        latestUp()
                        if (latestHaptics) {
                            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        }
                    }
                }
            }
            .padding(horizontal = 9.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        PedalGlyph(active)
        Spacer(Modifier.width(7.dp))
        Column(Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleMedium.copy(
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                ),
                color = if (active) GoldBright else Color(0xFFE7E3DC),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = status,
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                color = if (active) Color(0xFFE2D1B3) else TextTertiary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (active) {
            Box(
                Modifier
                    .size(if (latched) 7.dp else 6.dp)
                    .clip(CircleShape)
                    .background(if (latched) GoldBright else Gold),
            )
        }
    }
}

@Composable
private fun PedalGlyph(active: Boolean) {
    Box(
        modifier = Modifier
            .size(width = 22.dp, height = 30.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(if (active) Gold.copy(alpha = 0.14f) else Color(0x0DFFFFFF)),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.size(width = 14.dp, height = 22.dp)) {
            val brush = if (active) {
                Brush.verticalGradient(listOf(GoldBright, GoldDeep))
            } else {
                Brush.verticalGradient(listOf(Color(0xFF7A6C55), Color(0xFF372F25)))
            }
            drawRoundRect(
                brush = brush,
                topLeft = Offset(size.width * 0.28f, 0f),
                size = Size(size.width * 0.44f, size.height * 0.56f),
                cornerRadius = CornerRadius(size.width * 0.2f),
            )
            drawRoundRect(
                brush = brush,
                topLeft = Offset(0f, size.height * 0.43f),
                size = Size(size.width, size.height * 0.57f),
                cornerRadius = CornerRadius(size.width * 0.34f),
            )
            if (active) {
                drawRoundRect(
                    color = Ink.copy(alpha = 0.32f),
                    topLeft = Offset(size.width * 0.18f, size.height * 0.74f),
                    size = Size(size.width * 0.64f, size.height * 0.1f),
                    cornerRadius = CornerRadius(2f),
                )
            }
        }
    }
}
