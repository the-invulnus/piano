package com.nocturne.piano.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Menu
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.KeyboardVisualState
import com.nocturne.piano.NocturneViewModel
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.model.KEYBOARD_BLACK_KEYS
import com.nocturne.piano.model.KEYBOARD_WHITE_KEY_COUNT
import com.nocturne.piano.model.SoundProfile
import com.nocturne.piano.model.keyboardRangeAt
import com.nocturne.piano.model.keyboardRangeLabel
import com.nocturne.piano.model.whitePositionForMidi
import com.nocturne.piano.ui.components.BrandMark
import com.nocturne.piano.ui.components.EngineStatusPill
import com.nocturne.piano.ui.components.IconCircleButton
import com.nocturne.piano.ui.components.PianoKeyboard
import com.nocturne.piano.ui.components.PianoPedals
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.SongBlue
import com.nocturne.piano.ui.theme.SongBlueBright
import com.nocturne.piano.ui.theme.SustainAmber
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt

private val OCTAVE_C_WHITE_INDICES = intArrayOf(2, 9, 16, 23, 30, 37, 44) // C1..C7

@Composable
fun PerformanceScreen(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onOpenMenu: () -> Unit,
    onOpenSongs: () -> Unit,
    onOpenMetronome: () -> Unit,
    onOpenSound: () -> Unit,
    modifier: Modifier = Modifier,
) {
    // Keep State objects unwrapped here so reading .value inside Canvas draw phases avoids parent recompositions
    val visualStateHolder = viewModel.keyboardVisualState.collectAsStateWithLifecycle()

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal)),
    ) {
        LaunchedEffect(maxWidth) {
            viewModel.applyResponsiveDefaultIfNeeded(maxWidth.value)
        }

        val startWhite = state.keyboardStartWhite
        val visibleWhiteKeys = state.keyboardVisibleWhiteKeys
        val compact = maxHeight < 360.dp
        val toolbarHeight = if (compact) 44.dp else 46.dp
        val songBarHeight = if (compact) 36.dp else 40.dp
        val navigationHeight = if (compact) 38.dp else 44.dp
        val pedalHeight = if (compact) 46.dp else 52.dp
        val topGap = if (compact) 4.dp else 5.dp
        val pedalSeparation = if (compact) 8.dp else 10.dp
        val toolbarWide = maxWidth >= 700.dp
        val showNavigatorHint = maxWidth >= 640.dp

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(start = 6.dp, end = 6.dp, top = 2.dp, bottom = 4.dp),
        ) {
            PerformanceToolbar(
                state = state,
                viewModel = viewModel,
                wide = toolbarWide,
                height = toolbarHeight,
                onOpenMenu = onOpenMenu,
                onOpenSongs = onOpenSongs,
                onOpenMetronome = onOpenMetronome,
                onOpenSound = onOpenSound,
            )

            if (state.playingSongId != null) {
                Spacer(Modifier.height(3.dp))
                SongTransportBar(
                    state = state,
                    viewModel = viewModel,
                    height = songBarHeight,
                )
            }

            Spacer(Modifier.height(3.dp))
            KeyboardNavigator(
                startWhite = startWhite,
                visibleWhiteKeys = visibleWhiteKeys,
                visualStateProvider = { visualStateHolder.value },
                showHint = showNavigatorHint,
                onTransform = viewModel::transformKeyboardWindow,
                onGestureEnd = viewModel::snapKeyboardWindow,
                onJumpToWhite = viewModel::jumpKeyboardToWhite,
                onShiftOctave = viewModel::shiftOctave,
                height = navigationHeight,
            )

            Spacer(Modifier.height(topGap))

            PianoKeyboard(
                startWhite = startWhite,
                visibleWhiteKeys = visibleWhiteKeys,
                visualStateProvider = { visualStateHolder.value },
                keyLabelMode = state.keyLabelMode,
                baseVelocity = state.baseVelocity,
                dynamicVelocityEnabled = state.dynamicVelocityEnabled,
                hapticsEnabled = state.hapticsEnabled,
                onNoteOn = viewModel::userNoteOn,
                onNoteOff = viewModel::userNoteOff,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            )

            // Generous separation between white-key front edge and recessed pedal tray
            Spacer(Modifier.height(pedalSeparation))

            PianoPedals(
                state = state,
                onSoftDown = viewModel::softPointerDown,
                onSoftUp = viewModel::softPointerUp,
                onSostenutoDown = viewModel::sostenutoPointerDown,
                onSostenutoUp = viewModel::sostenutoPointerUp,
                onSustainDown = viewModel::sustainPointerDown,
                onSustainUp = viewModel::sustainPointerUp,
                onSoftAccessibility = viewModel::toggleSoftLatch,
                onSostenutoAccessibility = viewModel::toggleSostenutoLatch,
                onSustainAccessibility = viewModel::toggleSustainLatch,
                modifier = Modifier.fillMaxWidth(),
                height = pedalHeight,
            )
        }
    }
}

@Composable
private fun PerformanceToolbar(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    wide: Boolean,
    height: Dp,
    onOpenMenu: () -> Unit,
    onOpenSongs: () -> Unit,
    onOpenMetronome: () -> Unit,
    onOpenSound: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .background(Color(0xCC090B0E))
            .padding(horizontal = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconCircleButton(
            icon = Icons.Rounded.Menu,
            contentDescription = "打开菜单",
            onClick = onOpenMenu,
            size = 42.dp,
            containerColor = Color.Transparent,
            borderColor = Color.Transparent,
        )
        if (wide) {
            Spacer(Modifier.width(4.dp))
            BrandMark(Modifier.size(24.dp))
            Spacer(Modifier.width(7.dp))
            Text(
                text = "NOCTURNE",
                style = MaterialTheme.typography.titleMedium.copy(
                    fontFamily = FontFamily.Serif,
                    fontSize = 13.5.sp,
                    letterSpacing = 2.4.sp,
                ),
                color = TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (state.enginePhase != EnginePhase.Ready) {
            Spacer(Modifier.width(8.dp))
            EngineStatusPill(
                state = state,
                onRetry = viewModel::retryAudio,
            )
        }
        Spacer(Modifier.weight(1f))
        ProfileToolbarPill(
            profile = state.profile,
            onClick = onOpenSound,
        )
        Spacer(Modifier.width(6.dp))
        // Separated Metronome Open and Metronome Play/Stop controls (no 0.75dp divider trap)
        MetronomeOpenButton(
            state = state,
            onOpen = onOpenMetronome,
        )
        Spacer(Modifier.width(5.dp))
        MetronomePlayButton(
            state = state,
            onToggle = viewModel::toggleMetronome,
        )
        Spacer(Modifier.width(6.dp))
        IconCircleButton(
            icon = Icons.Rounded.LibraryMusic,
            contentDescription = "打开示范曲库",
            onClick = onOpenSongs,
            size = 42.dp,
            containerColor = Color(0x16FFFFFF),
        )
    }
}

@Composable
private fun ProfileToolbarPill(
    profile: SoundProfile,
    onClick: () -> Unit,
) {
    val dotColor = when (profile) {
        SoundProfile.Studio -> Gold
        SoundProfile.Hall -> Color(0xFFE7B56B)
        SoundProfile.Chamber -> Color(0xFF9FB8A6)
    }
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = Modifier
            .height(42.dp)
            .clip(shape)
            .background(Color(0x16FFFFFF))
            .border(1.dp, LineSoft, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = "空间音色：${profile.title}，点按调整声音与触控" }
            .padding(horizontal = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(dotColor),
        )
        Spacer(Modifier.width(6.dp))
        Text(
            text = profile.title,
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = TextPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun MetronomeOpenButton(
    state: PianoUiState,
    onOpen: () -> Unit,
) {
    val running = state.metronome.running
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = Modifier
            .height(42.dp)
            .clip(shape)
            .background(if (running) Gold.copy(alpha = 0.16f) else Color(0x16FFFFFF))
            .border(1.dp, if (running) Gold.copy(alpha = 0.58f) else LineSoft, shape)
            .clickable(role = Role.Button, onClick = onOpen)
            .semantics {
                contentDescription =
                    "打开节拍器，当前 ${state.metronome.bpm} BPM，${state.metronome.signature.label}"
            }
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = Icons.Rounded.Timer,
            contentDescription = null,
            tint = if (running) GoldBright else Gold,
            modifier = Modifier.size(15.dp),
        )
        Spacer(Modifier.width(5.dp))
        Text(
            text = "${state.metronome.bpm}",
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = if (running) GoldBright else TextPrimary,
            maxLines = 1,
        )
    }
}

@Composable
private fun MetronomePlayButton(
    state: PianoUiState,
    onToggle: () -> Unit,
) {
    val running = state.metronome.running
    val enabled = state.enginePhase == EnginePhase.Ready
    val shape = RoundedCornerShape(8.dp)
    Box(
        modifier = Modifier
            .size(42.dp)
            .clip(shape)
            .background(
                when {
                    !enabled -> Color(0x0DFFFFFF)
                    running -> Gold.copy(alpha = 0.22f)
                    else -> Color(0x16FFFFFF)
                },
            )
            .border(
                width = 1.dp,
                color = when {
                    !enabled -> LineSoft
                    running -> Gold.copy(alpha = 0.68f)
                    else -> LineSoft
                },
                shape = shape,
            )
            .clickable(
                enabled = enabled,
                role = Role.Button,
                onClick = onToggle,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = if (running) Icons.Rounded.Stop else Icons.Rounded.PlayArrow,
            contentDescription = if (running) "停止节拍器" else "启动节拍器",
            tint = when {
                !enabled -> TextTertiary
                running -> GoldBright
                else -> TextPrimary
            },
            modifier = Modifier.size(18.dp),
        )
    }
}

@Composable
private fun KeyboardNavigator(
    startWhite: Float,
    visibleWhiteKeys: Float,
    visualStateProvider: () -> KeyboardVisualState,
    showHint: Boolean,
    onTransform: (zoom: Float, panWhiteKeys: Float, anchorFraction: Float) -> Unit,
    onGestureEnd: () -> Unit,
    onJumpToWhite: (centerWhite: Float) -> Unit,
    onShiftOctave: (octaves: Int) -> Unit,
    height: Dp,
) {
    val density = LocalDensity.current
    val outerShape = RoundedCornerShape(10.dp)
    val trackShape = RoundedCornerShape(6.dp)
    val trackPadPx = with(density) { 3.dp.toPx() }
    val selectionCornerPx = with(density) { 2.5.dp.toPx() }

    val rangeLabel = keyboardRangeLabel(startWhite, visibleWhiteKeys)
    val range = keyboardRangeAt(startWhite, visibleWhiteKeys)
    val visibleKeyCount = range.last - range.first + 1

    val latestStartWhite by rememberUpdatedState(startWhite)
    val latestVisibleWhiteKeys by rememberUpdatedState(visibleWhiteKeys)
    val latestVisualProvider by rememberUpdatedState(visualStateProvider)
    val latestOnTransform by rememberUpdatedState(onTransform)
    val latestOnGestureEnd by rememberUpdatedState(onGestureEnd)
    val latestOnJumpToWhite by rememberUpdatedState(onJumpToWhite)
    val latestOnShiftOctave by rememberUpdatedState(onShiftOctave)

    val selectionPath = remember { Path() }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(height)
            .clip(outerShape)
            .background(Color(0x14FFFFFF))
            .border(1.dp, LineSoft, outerShape)
            .padding(horizontal = 4.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(
            modifier = Modifier
                .widthIn(min = 96.dp, max = 128.dp)
                .padding(start = 6.dp, end = 4.dp),
            verticalArrangement = Arrangement.Center,
        ) {
            Text(
                text = "$rangeLabel · ${visibleKeyCount}键",
                style = MaterialTheme.typography.labelMedium.copy(
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 0.2.sp,
                ),
                color = GoldBright,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (showHint && height >= 42.dp) {
                Text(
                    text = "拖动 · 点按定位 · 捏合缩放",
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.sp),
                    color = TextTertiary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        OctaveShiftButton(
            label = "-8va",
            contentDescription = "降低一个八度",
            enabled = startWhite > 0.5f,
            onClick = { latestOnShiftOctave(-1) },
        )

        Spacer(Modifier.width(4.dp))

        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .clip(trackShape)
                .background(Color(0xFF0A0C10))
                .border(1.dp, Color(0x1AFFFFFF), trackShape)
                .semantics {
                    contentDescription = "音域导航，$rangeLabel，$visibleKeyCount 个琴键"
                    stateDescription = "左右拖动或点按定位音域，双指捏合缩放琴键数量"
                    customActions = listOf(
                        CustomAccessibilityAction("降低八度") {
                            latestOnShiftOctave(-1)
                            true
                        },
                        CustomAccessibilityAction("升高八度") {
                            latestOnShiftOctave(1)
                            true
                        },
                        CustomAccessibilityAction("放大琴键") {
                            latestOnTransform(1.22f, 0f, 0.5f)
                            latestOnGestureEnd()
                            true
                        },
                        CustomAccessibilityAction("缩小琴键") {
                            latestOnTransform(0.82f, 0f, 0.5f)
                            latestOnGestureEnd()
                            true
                        },
                    )
                }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        val downPos = down.position
                        var moved = false
                        var multiTouch = false
                        var pressed = true
                        val slop = viewConfiguration.touchSlop

                        while (pressed) {
                            val event = awaitPointerEvent()
                            val activeChanges = event.changes.filter { it.pressed }
                            if (activeChanges.size > 1) multiTouch = true
                            pressed = activeChanges.isNotEmpty()
                            if (pressed) {
                                val zoom = event.calculateZoom()
                                val pan = event.calculatePan()
                                val centroid = event.calculateCentroid(useCurrent = true)
                                val innerTrackWidth =
                                    (size.width.toFloat() - trackPadPx * 2f).coerceAtLeast(1f)

                                val distFromDown = if (!multiTouch && activeChanges.size == 1) {
                                    hypot(
                                        activeChanges[0].position.x - downPos.x,
                                        activeChanges[0].position.y - downPos.y,
                                    )
                                } else {
                                    slop + 1f
                                }

                                if (moved || distFromDown >= slop || abs(zoom - 1f) > 0.01f) {
                                    if (abs(pan.x) > 0.02f || abs(zoom - 1f) > 0.001f) {
                                        // Exact 1:1 thumb tracking across the full 52 white keys
                                        val panWhiteKeys =
                                            pan.x / innerTrackWidth * KEYBOARD_WHITE_KEY_COUNT
                                        // Anchor zoom cleanly relative to the current visible window
                                        val anchorFraction = if (centroid == Offset.Unspecified) {
                                            0.5f
                                        } else {
                                            val centroidWhite =
                                                ((centroid.x - trackPadPx) / innerTrackWidth)
                                                    .coerceIn(0f, 1f) * KEYBOARD_WHITE_KEY_COUNT
                                            ((centroidWhite - latestStartWhite) /
                                                latestVisibleWhiteKeys.coerceAtLeast(1f))
                                                .coerceIn(0f, 1f)
                                        }
                                        latestOnTransform(zoom, panWhiteKeys, anchorFraction)
                                        moved = true
                                    }
                                }
                                event.changes.forEach { change ->
                                    if (change.positionChanged()) change.consume()
                                }
                            }
                        }

                        if (moved) {
                            latestOnGestureEnd()
                        } else if (!multiTouch) {
                            // Tap-to-jump: center visible window on tapped white key position
                            val innerTrackWidth =
                                (size.width.toFloat() - trackPadPx * 2f).coerceAtLeast(1f)
                            val tappedWhite = ((downPos.x - trackPadPx) / innerTrackWidth)
                                .coerceIn(0f, 1f) * KEYBOARD_WHITE_KEY_COUNT
                            latestOnJumpToWhite(tappedWhite)
                        }
                    }
                },
        ) {
            Canvas(Modifier.fillMaxSize()) {
                val padX = trackPadPx
                val innerWidth = (size.width - padX * 2f).coerceAtLeast(1f)
                val xPerWhite = innerWidth / KEYBOARD_WHITE_KEY_COUNT
                val keyTop = 3.dp.toPx()
                val keyHeight = (size.height - keyTop * 2f).coerceAtLeast(2f)
                val keyBottom = keyTop + keyHeight
                val keyGap = 0.75.dp.toPx().coerceAtLeast(0.5f)
                val blackRadius = CornerRadius(1.2.dp.toPx())

                // 1. Dimmed 52-white-key background minimap (padded so A0 and C8 are never clipped)
                for (index in 0 until KEYBOARD_WHITE_KEY_COUNT) {
                    drawRect(
                        color = Color(0xFF282D36),
                        topLeft = Offset(padX + index * xPerWhite + keyGap * 0.5f, keyTop),
                        size = Size((xPerWhite - keyGap).coerceAtLeast(0.5f), keyHeight),
                    )
                }
                for (key in KEYBOARD_BLACK_KEYS) {
                    val centerX = padX + key.anchorWhiteIndex * xPerWhite
                    val halfWidth = (xPerWhite * 0.28f).coerceIn(1.3f, 4.4.dp.toPx())
                    val blackHeight = keyHeight * 0.54f
                    drawRoundRect(
                        color = Color(0xFF07090C),
                        topLeft = Offset(centerX - halfWidth, keyTop),
                        size = Size(halfWidth * 2f, blackHeight),
                        cornerRadius = blackRadius,
                    )
                }

                // 2. Subtle C1–C7 octave ticks along the bottom edge
                val tickH = 2.5.dp.toPx()
                for (cIndex in OCTAVE_C_WHITE_INDICES) {
                    val cx = padX + cIndex * xPerWhite
                    drawLine(
                        color = Gold.copy(alpha = 0.42f),
                        start = Offset(cx, keyBottom - tickH),
                        end = Offset(cx, keyBottom),
                        strokeWidth = 0.9.dp.toPx(),
                    )
                }

                // 3. Illuminated visible viewport clipped with the EXACT same rounded path as the gold border
                val windowLeft = (
                    padX + latestStartWhite / KEYBOARD_WHITE_KEY_COUNT * innerWidth
                    ).coerceIn(padX, padX + innerWidth)
                val windowRight = (
                    padX + (latestStartWhite + latestVisibleWhiteKeys) /
                        KEYBOARD_WHITE_KEY_COUNT * innerWidth
                    ).coerceIn(windowLeft, padX + innerWidth)
                val windowWidth = (windowRight - windowLeft).coerceAtLeast(4f)

                val cr = CornerRadius(selectionCornerPx, selectionCornerPx)
                selectionPath.reset()
                selectionPath.addRoundRect(
                    RoundRect(
                        left = windowLeft,
                        top = keyTop,
                        right = windowRight,
                        bottom = keyBottom,
                        cornerRadius = cr,
                    ),
                )

                clipPath(selectionPath) {
                    drawRect(
                        brush = Brush.verticalGradient(
                            colors = listOf(
                                Color(0xFFFFFBEF),
                                Color(0xFFEDE0C9),
                                Color(0xFFD6C4A7),
                            ),
                            startY = keyTop,
                            endY = keyBottom,
                        ),
                        topLeft = Offset(windowLeft, keyTop),
                        size = Size(windowWidth, keyHeight),
                    )
                    for (index in 0..KEYBOARD_WHITE_KEY_COUNT) {
                        val x = padX + index * xPerWhite
                        if (x >= windowLeft && x <= windowRight) {
                            drawLine(
                                color = Color(0xFF8B7B66).copy(alpha = 0.48f),
                                start = Offset(x, keyTop),
                                end = Offset(x, keyBottom),
                                strokeWidth = 0.65.dp.toPx(),
                            )
                        }
                    }
                    for (key in KEYBOARD_BLACK_KEYS) {
                        val centerX = padX + key.anchorWhiteIndex * xPerWhite
                        val halfWidth = (xPerWhite * 0.28f).coerceIn(1.3f, 4.4.dp.toPx())
                        if (
                            centerX + halfWidth >= windowLeft &&
                            centerX - halfWidth <= windowRight
                        ) {
                            val blackHeight = keyHeight * 0.54f
                            drawRoundRect(
                                brush = Brush.verticalGradient(
                                    colors = listOf(Color(0xFF4B3829), Color(0xFF1B130E)),
                                    startY = keyTop,
                                    endY = keyTop + blackHeight,
                                ),
                                topLeft = Offset(centerX - halfWidth, keyTop),
                                size = Size(halfWidth * 2f, blackHeight),
                                cornerRadius = blackRadius,
                            )
                        }
                    }
                }

                // 4. Crisp inset gold viewport stroke (zero corner bleed)
                val borderStrokePx = 1.5.dp.toPx()
                val insetPx = borderStrokePx * 0.5f
                val insetCorner = (selectionCornerPx - insetPx).coerceAtLeast(1f)
                drawRoundRect(
                    color = GoldBright.copy(alpha = 0.96f),
                    topLeft = Offset(windowLeft + insetPx, keyTop + insetPx),
                    size = Size(
                        (windowWidth - borderStrokePx).coerceAtLeast(1f),
                        (keyHeight - borderStrokePx).coerceAtLeast(1f),
                    ),
                    cornerRadius = CornerRadius(insetCorner, insetCorner),
                    style = Stroke(width = borderStrokePx),
                )

                // 5. Slim vertical gold grip bars tucked inside the left & right edges of the viewport
                if (windowWidth >= 22.dp.toPx()) {
                    val gripInset = 3.2.dp.toPx()
                    val gripHalfH = keyHeight * 0.23f
                    val midY = keyTop + keyHeight * 0.5f
                    val gripStroke = 1.8.dp.toPx()
                    drawLine(
                        color = Color(0xFF1B140C).copy(alpha = 0.72f),
                        start = Offset(windowLeft + gripInset, midY - gripHalfH),
                        end = Offset(windowLeft + gripInset, midY + gripHalfH),
                        strokeWidth = gripStroke + 1.4.dp.toPx(),
                        cap = StrokeCap.Round,
                    )
                    drawLine(
                        color = GoldBright,
                        start = Offset(windowLeft + gripInset, midY - gripHalfH),
                        end = Offset(windowLeft + gripInset, midY + gripHalfH),
                        strokeWidth = gripStroke,
                        cap = StrokeCap.Round,
                    )
                    drawLine(
                        color = Color(0xFF1B140C).copy(alpha = 0.72f),
                        start = Offset(windowRight - gripInset, midY - gripHalfH),
                        end = Offset(windowRight - gripInset, midY + gripHalfH),
                        strokeWidth = gripStroke + 1.4.dp.toPx(),
                        cap = StrokeCap.Round,
                    )
                    drawLine(
                        color = GoldBright,
                        start = Offset(windowRight - gripInset, midY - gripHalfH),
                        end = Offset(windowRight - gripInset, midY + gripHalfH),
                        strokeWidth = gripStroke,
                        cap = StrokeCap.Round,
                    )
                }

                // 6. Glowing active/demo/sustained note indicator dots (including off-screen notes!)
                val visual = latestVisualProvider()
                val dotY = keyBottom - 4.2.dp.toPx()
                val dotRadius = 2.4.dp.toPx()
                val haloRadius = 4.6.dp.toPx()

                for (midi in visual.sustainedNotes) {
                    if (midi in visual.userActiveNotes || midi in visual.songActiveNotes) continue
                    val x = padX + whitePositionForMidi(midi) * xPerWhite
                    drawCircle(
                        color = SustainAmber.copy(alpha = 0.78f),
                        radius = dotRadius * 0.8f,
                        center = Offset(x, dotY),
                    )
                }
                for (midi in visual.songActiveNotes) {
                    if (midi in visual.userActiveNotes) continue
                    val x = padX + whitePositionForMidi(midi) * xPerWhite
                    drawCircle(
                        color = SongBlue.copy(alpha = 0.36f),
                        radius = haloRadius,
                        center = Offset(x, dotY),
                    )
                    drawCircle(
                        color = SongBlueBright,
                        radius = dotRadius,
                        center = Offset(x, dotY),
                    )
                }
                for (midi in visual.userActiveNotes) {
                    val x = padX + whitePositionForMidi(midi) * xPerWhite
                    drawCircle(
                        color = Gold.copy(alpha = 0.42f),
                        radius = haloRadius,
                        center = Offset(x, dotY),
                    )
                    drawCircle(
                        color = GoldBright,
                        radius = dotRadius,
                        center = Offset(x, dotY),
                    )
                }
            }
        }

        Spacer(Modifier.width(4.dp))

        OctaveShiftButton(
            label = "+8va",
            contentDescription = "升高一个八度",
            enabled = startWhite + visibleWhiteKeys < KEYBOARD_WHITE_KEY_COUNT - 0.5f,
            onClick = { latestOnShiftOctave(1) },
        )
    }
}

@Composable
private fun OctaveShiftButton(
    label: String,
    contentDescription: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(6.dp)
    Box(
        modifier = Modifier
            .widthIn(min = 44.dp)
            .fillMaxHeight()
            .clip(shape)
            .background(if (enabled) Color(0x1AFFFFFF) else Color(0x0AFFFFFF))
            .border(1.dp, if (enabled) LineSoft else Color(0x0DFFFFFF), shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { this.contentDescription = contentDescription }
            .padding(horizontal = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 10.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = if (enabled) TextPrimary else TextTertiary,
            maxLines = 1,
        )
    }
}

@Composable
private fun SongTransportBar(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    height: Dp,
) {
    val progress by viewModel.songProgressState.collectAsStateWithLifecycle()
    val shape = RoundedCornerShape(10.dp)
    val speedLabel = when {
        abs(state.songSpeed - 0.5f) < 0.01f -> "0.5×"
        abs(state.songSpeed - 0.75f) < 0.01f -> "0.75×"
        abs(state.songSpeed - 1.25f) < 0.01f -> "1.25×"
        else -> "1.0×"
    }
    val elapsedSec = state.songDurationSeconds * progress

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(height)
            .clip(shape)
            .background(Color(0xFF17140F))
            .border(1.dp, Gold.copy(alpha = 0.45f), shape)
            .padding(horizontal = 5.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // Pause / Resume
        TransportIconButton(
            icon = if (state.songPaused) Icons.Rounded.PlayArrow else Icons.Rounded.Pause,
            contentDescription = if (state.songPaused) "继续示范" else "暂停示范",
            active = !state.songPaused,
            onClick = viewModel::toggleSongPause,
        )
        Spacer(Modifier.width(6.dp))

        Text(
            text = state.songTitle ?: "正在演奏示范",
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = TextPrimary,
            modifier = Modifier.widthIn(min = 52.dp, max = 120.dp),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Spacer(Modifier.width(8.dp))

        // Interactive seekable progress track
        SeekableSongProgressBar(
            progress = progress,
            onSeek = viewModel::seekSong,
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight(),
        )
        Spacer(Modifier.width(8.dp))

        Text(
            text = "${formatMmSs(elapsedSec)}/${formatMmSs(state.songDurationSeconds)}",
            style = MaterialTheme.typography.labelSmall.copy(
                fontFamily = FontFamily.Monospace,
                fontSize = 10.5.sp,
            ),
            color = TextSecondary,
            maxLines = 1,
        )
        Spacer(Modifier.width(6.dp))

        // Speed selector chip
        Box(
            modifier = Modifier
                .widthIn(min = 44.dp)
                .fillMaxHeight()
                .clip(RoundedCornerShape(6.dp))
                .background(if (abs(state.songSpeed - 1f) > 0.01f) Gold.copy(alpha = 0.18f) else Color(0x16FFFFFF))
                .border(
                    1.dp,
                    if (abs(state.songSpeed - 1f) > 0.01f) Gold.copy(alpha = 0.55f) else LineSoft,
                    RoundedCornerShape(6.dp),
                )
                .clickable(role = Role.Button, onClick = viewModel::cycleSongSpeed)
                .semantics { contentDescription = "播放速度 $speedLabel，点按切换" }
                .padding(horizontal = 6.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = speedLabel,
                style = MaterialTheme.typography.labelMedium.copy(
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.SemiBold,
                ),
                color = if (abs(state.songSpeed - 1f) > 0.01f) GoldBright else TextPrimary,
                maxLines = 1,
            )
        }
        Spacer(Modifier.width(4.dp))

        // Loop toggle
        TransportIconButton(
            icon = Icons.Rounded.Repeat,
            contentDescription = if (state.songLoop) "关闭单曲循环" else "开启单曲循环",
            active = state.songLoop,
            onClick = viewModel::toggleSongLoop,
        )
        Spacer(Modifier.width(4.dp))

        // Stop
        TransportIconButton(
            icon = Icons.Rounded.Stop,
            contentDescription = "停止示范",
            active = false,
            onClick = viewModel::stopSong,
        )
    }
}

@Composable
private fun TransportIconButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    active: Boolean,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(6.dp)
    Box(
        modifier = Modifier
            .widthIn(min = 36.dp)
            .fillMaxHeight()
            .clip(shape)
            .background(if (active) Gold.copy(alpha = 0.18f) else Color(0x14FFFFFF))
            .border(1.dp, if (active) Gold.copy(alpha = 0.55f) else LineSoft, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = if (active) GoldBright else TextPrimary,
            modifier = Modifier.size(16.dp),
        )
    }
}

@Composable
private fun SeekableSongProgressBar(
    progress: Float,
    onSeek: (Float) -> Unit,
    modifier: Modifier = Modifier,
) {
    val safe = progress.coerceIn(0f, 1f)
    val latestOnSeek by rememberUpdatedState(onSeek)

    Box(
        modifier = modifier
            .semantics {
                contentDescription = "示范曲进度 ${(safe * 100).roundToInt()}%，左右拖动可跳转"
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    val w = size.width.toFloat().coerceAtLeast(1f)
                    latestOnSeek((down.position.x / w).coerceIn(0f, 1f))
                    var pressed = true
                    while (pressed) {
                        val event = awaitPointerEvent()
                        val active = event.changes.firstOrNull { it.pressed }
                        if (active != null) {
                            latestOnSeek((active.position.x / w).coerceIn(0f, 1f))
                            active.consume()
                        } else {
                            pressed = false
                        }
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(14.dp),
        ) {
            val cy = size.height * 0.5f
            val trackH = 4.dp.toPx()
            val radius = CornerRadius(trackH * 0.5f)
            val fillW = (size.width * safe).coerceIn(0f, size.width)

            drawRoundRect(
                color = LineSoft,
                topLeft = Offset(0f, cy - trackH * 0.5f),
                size = Size(size.width, trackH),
                cornerRadius = radius,
            )
            if (fillW > 0.5f) {
                drawRoundRect(
                    brush = Brush.horizontalGradient(listOf(SongBlue, GoldBright)),
                    topLeft = Offset(0f, cy - trackH * 0.5f),
                    size = Size(fillW, trackH),
                    cornerRadius = radius,
                )
            }
            drawCircle(
                color = GoldBright,
                radius = 5.5.dp.toPx(),
                center = Offset(fillW.coerceIn(5.5.dp.toPx(), (size.width - 5.5.dp.toPx()).coerceAtLeast(5.5.dp.toPx())), cy),
            )
        }
    }
}

private fun formatMmSs(seconds: Float): String {
    val total = seconds.roundToInt().coerceAtLeast(0)
    return "%d:%02d".format(total / 60, total % 60)
}
