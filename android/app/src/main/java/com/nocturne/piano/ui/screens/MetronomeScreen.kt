package com.nocturne.piano.ui.screens

import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.NocturneViewModel
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.model.MetronomeTone
import com.nocturne.piano.model.metronomeSignatures
import com.nocturne.piano.ui.components.GoldPillButton
import com.nocturne.piano.ui.components.NocturnePageHeader
import com.nocturne.piano.ui.components.NocturneSlider
import com.nocturne.piano.ui.components.SectionLabel
import com.nocturne.piano.ui.components.SegmentedChips
import com.nocturne.piano.ui.components.SettingsGroup
import com.nocturne.piano.ui.components.ToggleChip
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.GoldDeep
import com.nocturne.piano.ui.theme.Ink
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

private data class MetronomeFrame(
    val running: Boolean = false,
    val pulseIndex: Int = 0,
    val pulseFraction: Float = 0f,
    val swingIndex: Int = 0,
    val swingFraction: Float = 0f,
)

@Composable
fun MetronomeScreen(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.safeDrawing),
    ) {
        // Side-by-side split on all landscape phones & tablets (>= 600dp)
        val split = maxWidth >= 600.dp
        val compactLandscape = maxHeight < 460.dp
        val pendulumHeight = when {
            compactLandscape -> 104.dp
            maxHeight < 620.dp -> 148.dp
            else -> 210.dp
        }

        Column(Modifier.fillMaxSize()) {
            NocturnePageHeader(
                title = "节拍器",
                subtitle = "40–220 BPM · 与琴声共用同一音频时钟",
                onBack = onBack,
            )
            if (split) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, bottom = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .weight(0.92f)
                            .fillMaxHeight()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        BeatStage(
                            state = state,
                            viewModel = viewModel,
                            pendulumHeight = pendulumHeight,
                            compact = compactLandscape,
                        )
                        if (!compactLandscape) {
                            SyncNote()
                        }
                    }
                    Column(
                        modifier = Modifier
                            .weight(1.08f)
                            .fillMaxHeight()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        TempoControls(state, viewModel)
                        SignatureAndTone(state, viewModel)
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(start = 14.dp, end = 14.dp, bottom = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    BeatStage(
                        state = state,
                        viewModel = viewModel,
                        pendulumHeight = pendulumHeight,
                        compact = false,
                    )
                    TempoControls(state, viewModel)
                    SignatureAndTone(state, viewModel)
                    SyncNote()
                }
            }
        }
    }
}

@Composable
private fun BeatStage(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    pendulumHeight: Dp,
    compact: Boolean,
) {
    val settings = state.metronome
    // Return State<MetronomeFrame> without delegating here; read ONLY inside Canvas draw scopes -> 0 recompositions at 120Hz!
    val frameState = rememberMetronomeFrameState(
        running = settings.running,
        signatureId = settings.signatureId,
        bpm = settings.bpm,
        subdivision = settings.subdivision,
        toneId = settings.toneId,
        accent = settings.accent,
        readState = viewModel::readMetronomeState,
    )
    val pulseCount = settings.signature.pulses
    val shape = RoundedCornerShape(12.dp)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(
                Brush.verticalGradient(
                    listOf(Color(0xFF1B1E24), Color(0xFF0E1014)),
                ),
            )
            .border(1.dp, LineSoft, shape)
            .padding(horizontal = 16.dp, vertical = if (compact) 11.dp else 15.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SectionLabel(
                title = "TEMPO",
                caption = if (settings.running) "同一音频时钟 · 稳定同步" else "准备开始合拍练习",
                modifier = Modifier.weight(1f),
            )
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(
                        if (settings.running) Gold.copy(alpha = 0.14f) else Color(0x12FFFFFF),
                    )
                    .padding(horizontal = 9.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    Modifier
                        .size(6.dp)
                        .clip(CircleShape)
                        .background(if (settings.running) GoldBright else TextTertiary),
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = if (settings.running) "运行中" else "待机",
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                    color = if (settings.running) GoldBright else TextTertiary,
                )
            }
        }

        Spacer(Modifier.height(if (compact) 2.dp else 6.dp))

        BeatPendulum(
            frameProvider = { frameState.value },
            modifier = Modifier
                .fillMaxWidth()
                .height(pendulumHeight),
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.Bottom,
        ) {
            Text(
                text = settings.bpm.toString(),
                style = MaterialTheme.typography.displayLarge.copy(
                    fontFamily = FontFamily.Serif,
                    fontWeight = FontWeight.Medium,
                    fontSize = if (compact) 42.sp else 54.sp,
                    lineHeight = if (compact) 46.sp else 58.sp,
                ),
                color = if (settings.running) GoldBright else TextPrimary,
            )
            Spacer(Modifier.width(8.dp))
            Text(
                text = "BPM",
                style = MaterialTheme.typography.labelMedium.copy(
                    fontSize = 11.sp,
                    letterSpacing = 1.3.sp,
                ),
                color = Gold,
                modifier = Modifier.padding(bottom = if (compact) 6.dp else 10.dp),
            )
            Spacer(Modifier.weight(1f))
            Column(horizontalAlignment = Alignment.End) {
                Text(
                    text = settings.signature.label,
                    style = MaterialTheme.typography.headlineMedium.copy(
                        fontFamily = FontFamily.Serif,
                        fontSize = if (compact) 20.sp else 22.sp,
                    ),
                    color = TextPrimary,
                )
                Text(
                    text = settings.signature.caption,
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                    color = TextTertiary,
                )
            }
        }

        Spacer(Modifier.height(if (compact) 6.dp else 8.dp))

        // Draw-phase beat dots (zero recomposition at 120Hz; 6/8 shows 3+3 grouping with medium accent on beat 4)
        BeatDotsCanvas(
            pulseCount = pulseCount,
            isCompoundSixEight = settings.signatureId == 3,
            accentEnabled = settings.accent,
            frameProvider = { frameState.value },
            modifier = Modifier
                .fillMaxWidth()
                .height(22.dp),
        )

        Spacer(Modifier.height(if (compact) 8.dp else 12.dp))
        GoldPillButton(
            text = if (settings.running) "停止节拍器" else "开始节拍器",
            icon = if (settings.running) Icons.Rounded.Stop else Icons.Rounded.PlayArrow,
            onClick = viewModel::toggleMetronome,
            active = settings.running,
            enabled = state.enginePhase == EnginePhase.Ready,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun BeatDotsCanvas(
    pulseCount: Int,
    isCompoundSixEight: Boolean,
    accentEnabled: Boolean,
    frameProvider: () -> MetronomeFrame,
    modifier: Modifier = Modifier,
) {
    Canvas(modifier) {
        val frame = frameProvider()
        val dotSpacing = 22.dp.toPx()
        val groupGap = if (isCompoundSixEight) 12.dp.toPx() else 0f
        val totalSpan = (pulseCount - 1) * dotSpacing + groupGap
        val startX = (size.width - totalSpan) * 0.5f
        val cy = size.height * 0.5f

        for (index in 0 until pulseCount) {
            val extraGap = if (isCompoundSixEight && index >= 3) groupGap else 0f
            val cx = startX + index * dotSpacing + extraGap
            val isActive = frame.running && frame.pulseIndex == index
            val isDownbeat = index == 0
            val isSecondaryAccent = isCompoundSixEight && index == 3
            val baseRadius = when {
                isDownbeat && accentEnabled -> 6.8.dp.toPx()
                isSecondaryAccent && accentEnabled -> 5.8.dp.toPx()
                else -> 5.0.dp.toPx()
            }
            val scale = if (isActive) {
                1.22f - frame.pulseFraction.coerceIn(0f, 1f) * 0.28f
            } else {
                0.82f
            }
            val r = baseRadius * scale

            val fillColor = when {
                isActive && isDownbeat -> GoldBright
                isActive && isSecondaryAccent -> GoldBright.copy(alpha = 0.9f)
                isActive -> Gold
                else -> Color(0x28FFFFFF)
            }
            drawCircle(color = fillColor, radius = r, center = Offset(cx, cy))

            if (isDownbeat && accentEnabled) {
                drawCircle(
                    color = if (isActive) GoldBright else Gold.copy(alpha = 0.52f),
                    radius = r + 1.5.dp.toPx(),
                    center = Offset(cx, cy),
                    style = Stroke(width = 1.1.dp.toPx()),
                )
            } else if (isSecondaryAccent && accentEnabled) {
                drawCircle(
                    color = if (isActive) Gold else Gold.copy(alpha = 0.34f),
                    radius = r + 1.3.dp.toPx(),
                    center = Offset(cx, cy),
                    style = Stroke(width = 0.95.dp.toPx()),
                )
            }
        }
    }
}

@Composable
private fun BeatPendulum(
    frameProvider: () -> MetronomeFrame,
    modifier: Modifier = Modifier,
) {
    Canvas(modifier) {
        val frame = frameProvider()
        val pivot = Offset(size.width * 0.5f, size.height * 0.14f)
        val rodLength = size.height * 0.64f

        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(
                    Gold.copy(alpha = if (frame.running) 0.15f else 0.06f),
                    Color.Transparent,
                ),
                center = pivot + Offset(0f, rodLength * 0.55f),
                radius = size.minDimension * 0.64f,
            ),
            radius = size.minDimension * 0.64f,
            center = pivot + Offset(0f, rodLength * 0.55f),
        )

        drawArc(
            color = LineSoft,
            startAngle = 58f,
            sweepAngle = 64f,
            useCenter = false,
            topLeft = Offset(pivot.x - rodLength, pivot.y - rodLength),
            size = Size(rodLength * 2f, rodLength * 2f),
            style = Stroke(width = 1.4.dp.toPx(), cap = StrokeCap.Round),
        )

        val tickHalf = (rodLength * 0.09f).coerceIn(5.dp.toPx(), 9.dp.toPx())
        listOf(-32f, 0f, 32f).forEach { degrees ->
            val angle = (90f + degrees) * Math.PI / 180.0
            val inner = rodLength - tickHalf
            val outer = rodLength + tickHalf
            drawLine(
                color = if (degrees == 0f) Gold.copy(alpha = 0.55f) else LineSoft,
                start = Offset(
                    pivot.x + (cos(angle) * inner).toFloat(),
                    pivot.y + (sin(angle) * inner).toFloat(),
                ),
                end = Offset(
                    pivot.x + (cos(angle) * outer).toFloat(),
                    pivot.y + (sin(angle) * outer).toFloat(),
                ),
                strokeWidth = if (degrees == 0f) 2.dp.toPx() else 1.dp.toPx(),
                cap = StrokeCap.Round,
            )
        }

        val direction = if (frame.swingIndex % 2 == 0) 1f else -1f
        val progress = frame.swingFraction.coerceIn(0f, 1f)
        val angleDegrees = if (frame.running) {
            (-32f + 64f * progress) * direction
        } else {
            0f
        }
        val radians = Math.toRadians(90.0 + angleDegrees)
        val bob = Offset(
            pivot.x + (cos(radians) * rodLength).toFloat(),
            pivot.y + (sin(radians) * rodLength).toFloat(),
        )
        val bobRadius = (size.height * 0.088f).coerceIn(9.dp.toPx(), 14.dp.toPx())

        drawLine(
            brush = Brush.linearGradient(
                colors = listOf(GoldDeep, Gold, GoldBright),
                start = pivot,
                end = bob,
            ),
            start = pivot,
            end = bob,
            strokeWidth = 2.8.dp.toPx(),
            cap = StrokeCap.Round,
        )
        drawCircle(
            color = GoldDeep.copy(alpha = 0.36f),
            radius = bobRadius * 1.35f,
            center = bob,
        )
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(GoldBright, Gold, Color(0xFF4F371D)),
                center = bob - Offset(bobRadius * 0.22f, bobRadius * 0.22f),
                radius = bobRadius * 1.15f,
            ),
            radius = bobRadius,
            center = bob,
        )
        drawCircle(
            color = Ink.copy(alpha = 0.28f),
            radius = bobRadius * 0.28f,
            center = bob,
            style = Stroke(width = 1.1.dp.toPx()),
        )
        drawCircle(
            color = GoldDeep,
            radius = 4.5.dp.toPx(),
            center = pivot,
        )
        drawCircle(
            color = GoldBright,
            radius = 2.dp.toPx(),
            center = pivot - Offset(1.dp.toPx(), 1.dp.toPx()),
        )
    }
}

@Composable
private fun rememberMetronomeFrameState(
    running: Boolean,
    signatureId: Int,
    bpm: Int,
    subdivision: Boolean,
    toneId: Int,
    accent: Boolean,
    readState: (FloatArray) -> Unit,
): State<MetronomeFrame> {
    val frameState = remember { mutableStateOf(MetronomeFrame()) }
    val latestRead by rememberUpdatedState(readState)

    LaunchedEffect(running, signatureId, bpm, subdivision, toneId, accent) {
        if (!running) {
            frameState.value = MetronomeFrame()
            return@LaunchedEffect
        }
        val buffer = FloatArray(5)
        while (isActive) {
            withFrameNanos { }
            latestRead(buffer)
            frameState.value = MetronomeFrame(
                running = buffer[0] > 0.5f,
                pulseIndex = buffer[1].roundToInt(),
                pulseFraction = buffer[2],
                swingIndex = buffer[3].roundToInt(),
                swingFraction = buffer[4],
            )
        }
    }
    return frameState
}

@Composable
private fun TempoControls(state: PianoUiState, viewModel: NocturneViewModel) {
    val settings = state.metronome
    SettingsGroup(
        title = "速度与定速",
        caption = "40–220 BPM · 连续 TAP 两次以上自动识别，长按 ± 连续调节",
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TempoNudgeButton(
                text = "-5",
                contentDescription = "速度减 5 BPM",
                hapticsEnabled = state.hapticsEnabled,
                onNudge = { viewModel.nudgeBpm(-5) },
                modifier = Modifier.weight(0.72f),
            )
            TempoNudgeButton(
                text = "-1",
                contentDescription = "速度减 1 BPM",
                hapticsEnabled = state.hapticsEnabled,
                onNudge = { viewModel.nudgeBpm(-1) },
                modifier = Modifier.weight(0.72f),
            )
            TapTempoButton(
                hapticsEnabled = state.hapticsEnabled,
                onClick = viewModel::tapTempo,
                modifier = Modifier.weight(1.36f),
            )
            TempoNudgeButton(
                text = "+1",
                contentDescription = "速度加 1 BPM",
                hapticsEnabled = state.hapticsEnabled,
                onNudge = { viewModel.nudgeBpm(1) },
                modifier = Modifier.weight(0.72f),
            )
            TempoNudgeButton(
                text = "+5",
                contentDescription = "速度加 5 BPM",
                hapticsEnabled = state.hapticsEnabled,
                onNudge = { viewModel.nudgeBpm(5) },
                modifier = Modifier.weight(0.72f),
            )
        }
        Spacer(Modifier.height(8.dp))
        NocturneSlider(
            label = "每分钟拍数",
            valueText = "${settings.bpm} BPM",
            value = settings.bpm.toFloat(),
            onValueChange = { viewModel.setBpm(it.roundToInt()) },
            onValueChangeFinished = viewModel::flushSliderPreferences,
            valueRange = 40f..220f,
        )
        Spacer(Modifier.height(4.dp))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            listOf(60, 80, 96, 104, 120, 144, 168).forEach { bpm ->
                ToggleChip(
                    label = bpm.toString(),
                    checked = settings.bpm == bpm,
                    onClick = { viewModel.setBpm(bpm) },
                )
            }
        }
    }
}

@Composable
private fun TapTempoButton(
    hapticsEnabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val pulseScale = remember { Animatable(1f) }
    val shape = RoundedCornerShape(8.dp)

    Box(
        modifier = modifier
            .heightIn(min = 44.dp)
            .graphicsLayer {
                scaleX = pulseScale.value
                scaleY = pulseScale.value
            }
            .clip(shape)
            .background(Brush.verticalGradient(listOf(GoldBright, Gold)))
            .clickable(role = Role.Button) {
                onClick()
                if (hapticsEnabled) {
                    view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                }
                scope.launch {
                    pulseScale.snapTo(0.92f)
                    pulseScale.animateTo(1f, animationSpec = tween(durationMillis = 140))
                }
            }
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = "TAP 定速",
            style = MaterialTheme.typography.labelLarge.copy(
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = Ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun TempoNudgeButton(
    text: String,
    contentDescription: String,
    hapticsEnabled: Boolean,
    onNudge: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val latestNudge by rememberUpdatedState(onNudge)
    val latestHaptics by rememberUpdatedState(hapticsEnabled)
    val shape = RoundedCornerShape(8.dp)

    Box(
        modifier = modifier
            .heightIn(min = 44.dp)
            .clip(shape)
            .background(Color(0x14FFFFFF))
            .border(1.dp, LineSoft, shape)
            .semantics {
                role = Role.Button
                this.contentDescription = contentDescription
                onClick(label = contentDescription) {
                    latestNudge()
                    true
                }
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    latestNudge()
                    if (latestHaptics) {
                        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    }
                    val repeatJob = scope.launch {
                        delay(360L)
                        while (isActive) {
                            latestNudge()
                            if (latestHaptics) {
                                view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                            }
                            delay(85L)
                        }
                    }
                    try {
                        waitForUpOrCancellation()?.consume()
                    } finally {
                        repeatJob.cancel()
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.labelLarge,
            color = TextPrimary,
            maxLines = 1,
        )
    }
}

@Composable
private fun SignatureAndTone(state: PianoUiState, viewModel: NocturneViewModel) {
    val settings = state.metronome
    val subdivisionLabel = if (settings.signatureId == 3) "十六分细分" else "八分细分"

    SettingsGroup(
        title = "拍号、音色与音量",
        caption = "小节首拍可加重音；6/8 复合二拍第 4 拍带次重音",
    ) {
        SegmentedChips(
            options = metronomeSignatures,
            selected = settings.signature,
            onSelected = { viewModel.setSignature(it.id) },
            label = { it.label },
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(9.dp))
        SegmentedChips(
            options = MetronomeTone.entries,
            selected = MetronomeTone.entries.firstOrNull { it.id == settings.toneId }
                ?: MetronomeTone.Wood,
            onSelected = { viewModel.setTone(it.id) },
            label = { it.label },
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(9.dp))
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            ToggleChip(
                label = subdivisionLabel,
                checked = settings.subdivision,
                onClick = { viewModel.setSubdivision(!settings.subdivision) },
                modifier = Modifier.weight(1f),
            )
            ToggleChip(
                label = "小节重音",
                checked = settings.accent,
                onClick = { viewModel.setAccent(!settings.accent) },
                modifier = Modifier.weight(1f),
            )
        }
        Spacer(Modifier.height(10.dp))
        NocturneSlider(
            label = "节拍器音量",
            valueText = "${(settings.volume * 100).roundToInt()}%",
            value = settings.volume,
            onValueChange = viewModel::setMetronomeVolume,
            onValueChangeFinished = viewModel::flushSliderPreferences,
            valueRange = 0f..1.5f,
        )
    }
}

@Composable
private fun SyncNote() {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Canvas(Modifier.size(28.dp)) {
            drawCircle(
                color = Gold.copy(alpha = 0.12f),
                radius = size.minDimension * 0.5f,
            )
            drawCircle(
                color = Gold,
                radius = size.minDimension * 0.27f,
                style = Stroke(width = 1.6.dp.toPx()),
            )
            drawLine(
                color = GoldBright,
                start = Offset(size.width * 0.5f, size.height * 0.5f),
                end = Offset(size.width * 0.68f, size.height * 0.34f),
                strokeWidth = 1.6.dp.toPx(),
                cap = StrokeCap.Round,
            )
        }
        Spacer(Modifier.width(10.dp))
        Text(
            text = "节拍器与琴声共用同一条音频管线；应用退到后台时会自动停止，避免耗电与串音。",
            style = MaterialTheme.typography.bodySmall,
            color = TextSecondary,
            modifier = Modifier.weight(1f),
        )
    }
}
