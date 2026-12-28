package com.nocturne.piano.ui.screens

import android.content.pm.PackageManager
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nocturne.piano.EngineDiagnostics
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.NocturneViewModel
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.model.KeyLabelMode
import com.nocturne.piano.model.SoundProfile
import com.nocturne.piano.model.keyboardRangeLabel
import com.nocturne.piano.ui.components.NocturnePageHeader
import com.nocturne.piano.ui.components.NocturneSlider
import com.nocturne.piano.ui.components.SegmentedChips
import com.nocturne.piano.ui.components.SettingsDivider
import com.nocturne.piano.ui.components.SettingsGroup
import com.nocturne.piano.ui.components.SettingsSwitchRow
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.Rose
import com.nocturne.piano.ui.theme.SuccessGreen
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    LaunchedEffect(Unit) {
        viewModel.refreshDiagnostics()
    }

    val context = LocalContext.current
    val versionName = remember(context) {
        runCatching {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
            info.versionName
        }.getOrNull().orEmpty().ifBlank { "1.2.2" }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.safeDrawing),
    ) {
        val twoColumns = maxWidth >= 680.dp
        val screenWidthDp = maxWidth.value

        Column(Modifier.fillMaxSize()) {
            NocturnePageHeader(
                title = "设备与关于",
                subtitle = "声音、触控、键面标注、音频引擎与键位",
                onBack = onBack,
            )

            if (twoColumns) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, bottom = 18.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(11.dp),
                    ) {
                        SoundProfileGroup(
                            selected = state.profile,
                            onSelect = viewModel::setProfile,
                        )
                        TouchAndOutputGroup(state, viewModel)
                        KeyboardDisplayAndFeedbackGroup(
                            state = state,
                            viewModel = viewModel,
                            onResetRange = { viewModel.resetKeyboardWindow(screenWidthDp) },
                        )
                    }
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(11.dp),
                    ) {
                        KeyboardMappingGroup()
                        EngineGroup(
                            state = state,
                            onRefresh = viewModel::refreshDiagnostics,
                            onRetry = viewModel::retryAudio,
                        )
                        PianoAndSourceGroup(
                            sampleCount = state.diagnostics.samples.takeIf { it > 0 } ?: 30,
                            versionName = versionName,
                        )
                    }
                }
            } else {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.TopCenter,
                ) {
                    Column(
                        modifier = Modifier
                            .widthIn(max = 640.dp)
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(start = 14.dp, end = 14.dp, bottom = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(11.dp),
                    ) {
                        SoundProfileGroup(
                            selected = state.profile,
                            onSelect = viewModel::setProfile,
                        )
                        TouchAndOutputGroup(state, viewModel)
                        KeyboardDisplayAndFeedbackGroup(
                            state = state,
                            viewModel = viewModel,
                            onResetRange = { viewModel.resetKeyboardWindow(screenWidthDp) },
                        )
                        KeyboardMappingGroup()
                        EngineGroup(
                            state = state,
                            onRefresh = viewModel::refreshDiagnostics,
                            onRetry = viewModel::retryAudio,
                        )
                        PianoAndSourceGroup(
                            sampleCount = state.diagnostics.samples.takeIf { it > 0 } ?: 30,
                            versionName = versionName,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TouchAndOutputGroup(
    state: PianoUiState,
    viewModel: NocturneViewModel,
) {
    SettingsGroup(
        title = "触键与输出",
        caption = "开启触键动态力度后，越靠近琴键前沿击弦越有力",
    ) {
        NocturneSlider(
            label = "基准触键力度",
            valueText = "${(state.baseVelocity * 100).roundToInt()}%",
            value = state.baseVelocity,
            onValueChange = viewModel::setBaseVelocity,
            onValueChangeFinished = viewModel::flushSliderPreferences,
            valueRange = 0.35f..1f,
        )
        Spacer(Modifier.height(6.dp))
        SettingsSwitchRow(
            title = "触键动态力度",
            subtitle = "根据触键纵向位置自动映射强弱；关闭则统一使用基准力度。",
            checked = state.dynamicVelocityEnabled,
            onCheckedChange = viewModel::setDynamicVelocityEnabled,
        )
        SettingsDivider()
        NocturneSlider(
            label = "主音量",
            valueText = "${(state.volume * 100).roundToInt()}%",
            value = state.volume,
            onValueChange = viewModel::setVolume,
            onValueChangeFinished = viewModel::flushSliderPreferences,
        )
    }
}

@Composable
private fun KeyboardDisplayAndFeedbackGroup(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onResetRange: () -> Unit,
) {
    val currentRange = keyboardRangeLabel(
        state.keyboardStartWhite,
        state.keyboardVisibleWhiteKeys,
    )
    SettingsGroup(title = "键盘显示与反馈") {
        Text(
            text = "键面标注",
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.5.sp,
                letterSpacing = 0.6.sp,
            ),
            color = TextSecondary,
        )
        Spacer(Modifier.height(6.dp))
        SegmentedChips(
            options = KeyLabelMode.entries,
            selected = state.keyLabelMode,
            onSelected = viewModel::setKeyLabelMode,
            label = { it.label },
            modifier = Modifier.fillMaxWidth(),
            fontSize = 11.5.sp,
        )
        SettingsDivider()
        SettingsSwitchRow(
            title = "琴键与踏板触感反馈",
            subtitle = "触键、滑奏换音与踩踏板时提供轻微系统振动。",
            checked = state.hapticsEnabled,
            onCheckedChange = viewModel::setHapticsEnabled,
        )
        SettingsDivider()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text(
                    text = "当前显示音域",
                    style = MaterialTheme.typography.titleMedium.copy(fontSize = 13.5.sp),
                    color = TextPrimary,
                )
                Text(
                    text = "$currentRange · ${state.keyboardVisibleWhiteKeys.roundToInt()} 白键",
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                    color = TextSecondary,
                )
            }
            Spacer(Modifier.width(8.dp))
            InlineAction(
                text = "重置音域",
                icon = Icons.Rounded.RestartAlt,
                onClick = onResetRange,
            )
        }
    }
}

@Composable
private fun SoundProfileGroup(
    selected: SoundProfile,
    onSelect: (SoundProfile) -> Unit,
) {
    SettingsGroup(
        title = "空间音色",
        caption = "不同房间与反射尾音，不改变琴键响应逻辑",
    ) {
        Column(modifier = Modifier.selectableGroup()) {
            SoundProfile.entries.forEachIndexed { index, profile ->
                val active = profile == selected
                val accent = when (profile) {
                    SoundProfile.Studio -> Gold
                    SoundProfile.Hall -> Color(0xFFE7B56B)
                    SoundProfile.Chamber -> Color(0xFF9FB8A6)
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(if (active) accent.copy(alpha = 0.1f) else Color.Transparent)
                        .selectable(
                            selected = active,
                            role = Role.RadioButton,
                            onClick = { onSelect(profile) },
                        )
                        .padding(horizontal = 9.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .background(accent.copy(alpha = if (active) 0.2f else 0.09f)),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (active) {
                            Icon(
                                imageVector = Icons.Rounded.Check,
                                contentDescription = null,
                                tint = accent,
                                modifier = Modifier.size(17.dp),
                            )
                        } else {
                            Box(
                                Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(accent.copy(alpha = 0.58f)),
                            )
                        }
                    }
                    Spacer(Modifier.width(11.dp))
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                text = profile.title,
                                style = MaterialTheme.typography.titleMedium.copy(fontSize = 13.5.sp),
                                color = if (active) GoldBright else TextPrimary,
                                maxLines = 1,
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = profile.english,
                                style = MaterialTheme.typography.labelSmall.copy(
                                    fontSize = 10.5.sp,
                                    letterSpacing = 0.8.sp,
                                ),
                                color = accent.copy(alpha = if (active) 1f else 0.78f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Text(
                            text = profile.description,
                            style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                            color = TextSecondary,
                        )
                    }
                }
                if (index != SoundProfile.entries.lastIndex) {
                    SettingsDivider()
                }
            }
        }
    }
}

@Composable
private fun KeyboardMappingGroup() {
    SettingsGroup(
        title = "实体键盘",
        caption = "以当前可见音域内最近的 C 音为 Z 键基准，支持多音和弦演奏",
    ) {
        KeyMapRow(label = "低八度", keys = "Z  S  X  D  C  V  G  B  H  N  J  M")
        SettingsDivider()
        KeyMapRow(label = "高八度", keys = "Q  2  W  3  E  R  5  T  6  Y  7  U  I")
        SettingsDivider()
        KeyMapRow(label = "延音踏板", keys = "空格键（按住踩下，松手释放；轻点锁定）")
        SettingsDivider()
        KeyMapRow(
            label = "音域与缩放",
            keys = "上方迷你键盘拖动或点按定位，双指捏合缩放，±8va 快速移调",
        )
    }
}

@Composable
private fun KeyMapRow(label: String, keys: String) {
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp),
            color = TextTertiary,
        )
        Text(
            text = keys,
            style = MaterialTheme.typography.labelMedium.copy(
                fontFamily = FontFamily.Monospace,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                letterSpacing = 0.3.sp,
            ),
            color = GoldBright,
        )
    }
}

@Composable
private fun EngineGroup(
    state: PianoUiState,
    onRefresh: () -> Unit,
    onRetry: () -> Unit,
) {
    val sampleCount = state.diagnostics.samples.takeIf { it > 0 } ?: 30
    val statusColor = when (state.enginePhase) {
        EnginePhase.Ready -> SuccessGreen
        EnginePhase.Loading -> Gold
        EnginePhase.Error -> Rose
    }
    SettingsGroup(
        title = "原生音频引擎",
        caption = "Oboe · 浮点 DSP · 离线 $sampleCount 根采样",
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(statusColor.copy(alpha = 0.08f))
                .border(1.dp, statusColor.copy(alpha = 0.24f), RoundedCornerShape(8.dp))
                .padding(horizontal = 11.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(statusColor),
            )
            Spacer(Modifier.width(8.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = when (state.enginePhase) {
                        EnginePhase.Ready -> "音频引擎就绪"
                        EnginePhase.Loading -> "正在载入采样"
                        EnginePhase.Error -> "音频引擎异常"
                    },
                    style = MaterialTheme.typography.labelLarge,
                    color = statusColor,
                )
                Text(
                    text = state.engineMessage,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                    color = TextSecondary,
                )
            }
            InlineAction(
                text = if (state.enginePhase == EnginePhase.Error) "重试" else "刷新",
                icon = if (state.enginePhase != EnginePhase.Error) Icons.Rounded.Refresh else null,
                onClick = if (state.enginePhase == EnginePhase.Error) onRetry else onRefresh,
            )
        }
        Spacer(Modifier.height(10.dp))
        DiagnosticGrid(state.diagnostics)
    }
}

@Composable
private fun InlineAction(
    text: String,
    onClick: () -> Unit,
    icon: androidx.compose.ui.graphics.vector.ImageVector? = null,
) {
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = Modifier
            .heightIn(min = 40.dp)
            .clip(shape)
            .background(Color(0x16FFFFFF))
            .border(1.dp, LineSoft, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = Gold,
                modifier = Modifier.size(14.dp),
            )
            Spacer(Modifier.width(5.dp))
        }
        Text(
            text = text,
            style = MaterialTheme.typography.labelMedium.copy(fontSize = 11.5.sp),
            color = GoldBright,
            maxLines = 1,
        )
    }
}

@Composable
private fun DiagnosticGrid(diagnostics: EngineDiagnostics) {
    val entries = listOf(
        "采样根音" to diagnostics.samples.toString(),
        "输出采样率" to diagnostics.sampleRateLabel,
        "流模式" to diagnostics.mode,
        "音频缓冲" to if (diagnostics.bufferFrames > 0) {
            "${diagnostics.bufferFrames} 帧"
        } else {
            "—"
        },
        "XRuns" to if (diagnostics.xRuns >= 0) diagnostics.xRuns.toString() else "—",
        "运行状态" to if (diagnostics.running) "运行中" else "已暂停",
    )
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        entries.chunked(2).forEach { rowEntries ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                rowEntries.forEach { (label, value) ->
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(8.dp))
                            .background(Color(0x0DFFFFFF))
                            .padding(horizontal = 9.dp, vertical = 8.dp),
                    ) {
                        Text(
                            text = label,
                            style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                            color = TextTertiary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = value,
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
            }
        }
    }
}

@Composable
private fun PianoAndSourceGroup(
    sampleCount: Int,
    versionName: String,
) {
    SettingsGroup(
        title = "琴声与音源",
        caption = "松键后按低音区更长的真实衰减收尾；同音重击替换旧弦；三踏板独立建模。",
    ) {
        Row(verticalAlignment = Alignment.Top) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(Gold.copy(alpha = 0.12f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.Verified,
                    contentDescription = null,
                    tint = Gold,
                    modifier = Modifier.size(19.dp),
                )
            }
            Spacer(Modifier.width(11.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = "Salamander Grand Piano V3",
                    style = MaterialTheme.typography.titleMedium.copy(fontSize = 13.5.sp),
                    color = TextPrimary,
                )
                Text(
                    text = "采样：Alexander Holm · Creative Commons Attribution 3.0。$sampleCount 个根音已转为应用内离线 PCM 资源，无需网络即可演奏。",
                    style = MaterialTheme.typography.bodySmall.copy(
                        fontSize = 11.5.sp,
                        lineHeight = 17.sp,
                    ),
                    color = TextSecondary,
                )
                Spacer(Modifier.height(5.dp))
                Text(
                    text = "NOCTURNE ANDROID · 独立原生应用 v$versionName",
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                    color = TextTertiary,
                )
            }
        }
    }
}
