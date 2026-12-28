package com.nocturne.piano.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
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
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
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
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Piano
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.DrawerState
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.NocturneViewModel
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.model.KeyLabelMode
import com.nocturne.piano.model.SoundProfile
import com.nocturne.piano.ui.components.BrandMark
import com.nocturne.piano.ui.components.GoldPillButton
import com.nocturne.piano.ui.components.IconCircleButton
import com.nocturne.piano.ui.components.NocturneSlider
import com.nocturne.piano.ui.components.SegmentedChips
import com.nocturne.piano.ui.components.SettingsSwitchRow
import com.nocturne.piano.ui.components.SheetSectionTitle
import com.nocturne.piano.ui.screens.MetronomeScreen
import com.nocturne.piano.ui.screens.PerformanceScreen
import com.nocturne.piano.ui.screens.SettingsScreen
import com.nocturne.piano.ui.screens.SongsScreen
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.GoldDeep
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.NocturneBackground
import com.nocturne.piano.ui.theme.NocturneTheme
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

private enum class AppDestination { Play, Metronome, Songs, Settings }

@Composable
fun NocturneRoot(viewModel: NocturneViewModel = viewModel()) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val lifecycleOwner = LocalLifecycleOwner.current
    val view = LocalView.current
    var destinationName by rememberSaveable { mutableStateOf(AppDestination.Play.name) }
    val destination = AppDestination.entries.firstOrNull { it.name == destinationName }
        ?: AppDestination.Play
    var soundPanelVisible by rememberSaveable { mutableStateOf(false) }
    val drawerState = rememberDrawerState(initialValue = DrawerValue.Closed)
    val scope = rememberCoroutineScope()

    val navigate: (AppDestination) -> Unit = { target ->
        if (destination == AppDestination.Play && target != AppDestination.Play) {
            soundPanelVisible = false
            // Clear pedals when leaving Play, but keep demo song active so SongsScreen shows live progress & controls
            viewModel.clearAllPedals()
        }
        destinationName = target.name
    }

    LaunchedEffect(destination, drawerState.isOpen) {
        viewModel.isPlayScreenActive = destination == AppDestination.Play && !drawerState.isOpen
    }

    // LifecycleEventObserver automatically replays ON_START if already STARTED — no manual duplicate call
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> viewModel.onAppForeground()
                Lifecycle.Event.ON_STOP -> viewModel.onAppBackground()
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    DisposableEffect(destination, view) {
        val activity = view.context.findActivity()
        if (activity != null) {
            val controller = WindowCompat.getInsetsController(activity.window, view)
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (destination == AppDestination.Play) {
                controller.hide(WindowInsetsCompat.Type.systemBars())
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
        }
        onDispose {}
    }

    // Do NOT include activeNotes in BackHandler so accidental edge grazes never kill ringing notes mid-performance
    val hasLatchedOrLoopingActivity =
        state.playingSongId != null ||
            state.metronome.running ||
            state.sustainLatched ||
            state.sostenutoLatched ||
            state.softLatched

    BackHandler(
        enabled = drawerState.isOpen ||
            soundPanelVisible ||
            destination != AppDestination.Play ||
            hasLatchedOrLoopingActivity,
    ) {
        when {
            drawerState.isOpen -> scope.launch { drawerState.close() }
            soundPanelVisible -> soundPanelVisible = false
            destination != AppDestination.Play -> navigate(AppDestination.Play)
            hasLatchedOrLoopingActivity -> viewModel.stopEverything()
        }
    }

    NocturneTheme {
        NocturneBackground {
            when (destination) {
                AppDestination.Play -> {
                    ModalNavigationDrawer(
                        drawerState = drawerState,
                        gesturesEnabled = false,
                        scrimColor = Color.Black.copy(alpha = 0.68f),
                        drawerContent = {
                            NocturneDrawer(
                                drawerState = drawerState,
                                state = state,
                                onOpenPlay = {
                                    scope.launch { drawerState.close() }
                                },
                                onOpenSongs = {
                                    scope.launch { drawerState.close() }
                                    navigate(AppDestination.Songs)
                                },
                                onOpenMetronome = {
                                    scope.launch { drawerState.close() }
                                    navigate(AppDestination.Metronome)
                                },
                                onOpenSound = {
                                    scope.launch { drawerState.close() }
                                    soundPanelVisible = true
                                },
                                onOpenSettings = {
                                    scope.launch { drawerState.close() }
                                    navigate(AppDestination.Settings)
                                },
                            )
                        },
                    ) {
                        Box(Modifier.fillMaxSize()) {
                            PerformanceScreen(
                                state = state,
                                viewModel = viewModel,
                                onOpenMenu = {
                                    soundPanelVisible = false
                                    scope.launch { drawerState.open() }
                                },
                                onOpenSongs = { navigate(AppDestination.Songs) },
                                onOpenMetronome = { navigate(AppDestination.Metronome) },
                                onOpenSound = { soundPanelVisible = !soundPanelVisible },
                                modifier = Modifier.fillMaxSize(),
                            )

                            // Non-blocking docked side panel: pianists can play the keyboard live while adjusting tone/volume/velocity!
                            AnimatedVisibility(
                                visible = soundPanelVisible,
                                enter = slideInHorizontally(initialOffsetX = { it }) + fadeIn(),
                                exit = slideOutHorizontally(targetOffsetX = { it }) + fadeOut(),
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .windowInsetsPadding(
                                        WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal),
                                    ),
                            ) {
                                SoundControlPanel(
                                    state = state,
                                    viewModel = viewModel,
                                    onDismiss = { soundPanelVisible = false },
                                    onOpenSettings = {
                                        soundPanelVisible = false
                                        navigate(AppDestination.Settings)
                                    },
                                )
                            }
                        }
                    }
                }
                AppDestination.Metronome -> MetronomeScreen(
                    state = state,
                    viewModel = viewModel,
                    onBack = { navigate(AppDestination.Play) },
                    modifier = Modifier.fillMaxSize(),
                )
                AppDestination.Songs -> SongsScreen(
                    state = state,
                    viewModel = viewModel,
                    onBack = { navigate(AppDestination.Play) },
                    onSongStarted = { navigate(AppDestination.Play) },
                    modifier = Modifier.fillMaxSize(),
                )
                AppDestination.Settings -> SettingsScreen(
                    state = state,
                    viewModel = viewModel,
                    onBack = { navigate(AppDestination.Play) },
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
    }
}

@Composable
private fun NocturneDrawer(
    drawerState: DrawerState,
    state: PianoUiState,
    onOpenPlay: () -> Unit,
    onOpenSongs: () -> Unit,
    onOpenMetronome: () -> Unit,
    onOpenSound: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val sampleCount = state.diagnostics.samples.takeIf { it > 0 } ?: 30
    ModalDrawerSheet(
        drawerState = drawerState,
        modifier = Modifier.width(312.dp),
        drawerContainerColor = Color(0xFF101217),
        drawerContentColor = TextPrimary,
        windowInsets = WindowInsets.safeDrawing,
    ) {
        Column(
            modifier = Modifier
                .fillMaxHeight()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 14.dp, vertical = 14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                BrandMark(Modifier.size(40.dp))
                Spacer(Modifier.width(11.dp))
                Column {
                    Text(
                        text = "NOCTURNE",
                        style = MaterialTheme.typography.titleLarge.copy(
                            fontFamily = FontFamily.Serif,
                            fontSize = 19.sp,
                            letterSpacing = 3.sp,
                        ),
                        color = TextPrimary,
                    )
                    Text(
                        text = "夜曲钢琴 · 全屏乐器",
                        style = MaterialTheme.typography.labelSmall.copy(
                            fontSize = 10.5.sp,
                            letterSpacing = 1.sp,
                        ),
                        color = TextTertiary,
                    )
                }
            }

            Spacer(Modifier.height(18.dp))
            DrawerAction(
                icon = Icons.Rounded.Piano,
                title = "演奏",
                caption = "返回全屏键盘",
                selected = true,
                onClick = onOpenPlay,
            )
            Spacer(Modifier.height(6.dp))
            DrawerAction(
                icon = Icons.Rounded.LibraryMusic,
                title = "示范曲库",
                caption = if (state.songTitle != null) {
                    "当前：${state.songTitle}"
                } else {
                    "跟随落键与旋律练习"
                },
                onClick = onOpenSongs,
            )
            Spacer(Modifier.height(6.dp))
            DrawerAction(
                icon = Icons.Rounded.Timer,
                title = "节拍器",
                caption = "${state.metronome.bpm} BPM · ${state.metronome.signature.label}",
                onClick = onOpenMetronome,
            )
            Spacer(Modifier.height(6.dp))
            DrawerAction(
                icon = Icons.Rounded.Tune,
                title = "声音与触控",
                caption = "${state.profile.title} · 实时试弹调音",
                onClick = onOpenSound,
            )
            Spacer(Modifier.height(6.dp))
            DrawerAction(
                icon = Icons.Rounded.Devices,
                title = "设备与关于",
                caption = "音频引擎、键位与音源署名",
                onClick = onOpenSettings,
            )

            Spacer(Modifier.height(18.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color(0x0FFFFFFF))
                    .border(1.dp, LineSoft, RoundedCornerShape(10.dp))
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(
                            if (state.enginePhase == EnginePhase.Ready) Gold else GoldDeep,
                        ),
                )
                Spacer(Modifier.width(8.dp))
                Column(Modifier.weight(1f)) {
                    Text(
                        text = if (state.enginePhase == EnginePhase.Ready) {
                            "音频引擎已就绪"
                        } else {
                            state.engineMessage
                        },
                        style = MaterialTheme.typography.labelMedium.copy(fontSize = 11.5.sp),
                        color = TextSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = "96 复音 · $sampleCount 根采样 · 三踏板",
                        style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                        color = TextTertiary,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

@Composable
private fun DrawerAction(
    icon: ImageVector,
    title: String,
    caption: String,
    onClick: () -> Unit,
    selected: Boolean = false,
) {
    val shape = RoundedCornerShape(10.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .clip(shape)
            .background(if (selected) Gold.copy(alpha = 0.12f) else Color.Transparent)
            .border(
                width = 1.dp,
                color = if (selected) Gold.copy(alpha = 0.32f) else Color.Transparent,
                shape = shape,
            )
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(if (selected) Gold.copy(alpha = 0.17f) else Color(0x12FFFFFF)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (selected) GoldBright else Gold,
                modifier = Modifier.size(19.dp),
            )
        }
        Spacer(Modifier.width(11.dp))
        Column(Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleMedium.copy(fontSize = 14.sp),
                color = if (selected) GoldBright else TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = caption,
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                color = TextTertiary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Non-blocking docked sound panel positioned cleanly in the upper-right corner without a modal scrim,
 * allowing pianists to play keys live while auditioning Space Profile, Volume, Velocity, and Key Labels.
 */
@Composable
private fun SoundControlPanel(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onDismiss: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    BoxWithConstraints {
        val panelWidth = if (maxWidth >= 700.dp) 326.dp else (maxWidth * 0.56f).coerceIn(270.dp, 316.dp)
        val panelShape = RoundedCornerShape(12.dp)

        Column(
            modifier = Modifier
                .padding(top = 50.dp, end = 8.dp, bottom = 60.dp)
                .width(panelWidth)
                .shadow(16.dp, panelShape, clip = false)
                .clip(panelShape)
                .background(Color(0xF212141A))
                .border(1.dp, Gold.copy(alpha = 0.34f), panelShape)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 14.dp, vertical = 12.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SheetSectionTitle(
                    title = "声音与触控",
                    caption = "可直接在左侧试弹对比音色",
                    modifier = Modifier.weight(1f),
                )
                IconCircleButton(
                    icon = Icons.Rounded.Close,
                    contentDescription = "关闭声音面板",
                    onClick = onDismiss,
                    size = 38.dp,
                    containerColor = Color(0x14FFFFFF),
                )
            }

            Spacer(Modifier.height(12.dp))
            Text(
                text = "空间音色",
                style = MaterialTheme.typography.labelMedium.copy(
                    fontSize = 11.sp,
                    letterSpacing = 1.sp,
                ),
                color = TextSecondary,
            )
            Spacer(Modifier.height(6.dp))
            SegmentedChips(
                options = SoundProfile.entries,
                selected = state.profile,
                onSelected = viewModel::setProfile,
                label = { it.title },
                modifier = Modifier.fillMaxWidth(),
                height = 38.dp,
                fontSize = 12.sp,
            )
            Spacer(Modifier.height(5.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = Icons.Rounded.GraphicEq,
                    contentDescription = null,
                    tint = Gold,
                    modifier = Modifier.size(14.dp),
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = state.profile.description,
                    style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                    color = TextSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            Spacer(Modifier.height(12.dp))
            NocturneSlider(
                label = "主音量",
                valueText = "${(state.volume * 100).roundToInt()}%",
                value = state.volume,
                onValueChange = viewModel::setVolume,
                onValueChangeFinished = viewModel::flushSliderPreferences,
            )
            Spacer(Modifier.height(6.dp))
            NocturneSlider(
                label = "基准触键力度",
                valueText = "${(state.baseVelocity * 100).roundToInt()}%",
                value = state.baseVelocity,
                onValueChange = viewModel::setBaseVelocity,
                onValueChangeFinished = viewModel::flushSliderPreferences,
                valueRange = 0.35f..1f,
            )

            Spacer(Modifier.height(6.dp))
            Text(
                text = "键面标注",
                style = MaterialTheme.typography.labelMedium.copy(
                    fontSize = 11.sp,
                    letterSpacing = 1.sp,
                ),
                color = TextSecondary,
            )
            Spacer(Modifier.height(5.dp))
            SegmentedChips(
                options = KeyLabelMode.entries,
                selected = state.keyLabelMode,
                onSelected = viewModel::setKeyLabelMode,
                label = { it.label },
                modifier = Modifier.fillMaxWidth(),
                height = 36.dp,
                fontSize = 11.sp,
            )

            Spacer(Modifier.height(6.dp))
            SettingsSwitchRow(
                title = "触键动态力度",
                subtitle = "按触键纵向位置控制强弱",
                checked = state.dynamicVelocityEnabled,
                onCheckedChange = viewModel::setDynamicVelocityEnabled,
            )
            SettingsSwitchRow(
                title = "琴键触感反馈",
                subtitle = "触键与踏板轻微振动反馈",
                checked = state.hapticsEnabled,
                onCheckedChange = viewModel::setHapticsEnabled,
            )

            Spacer(Modifier.height(10.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                GoldPillButton(
                    text = "更多设置",
                    icon = Icons.Rounded.Devices,
                    onClick = onOpenSettings,
                    active = true,
                    modifier = Modifier.weight(1f),
                )
                GoldPillButton(
                    text = "完成",
                    onClick = onDismiss,
                    modifier = Modifier.weight(0.78f),
                )
            }
        }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
