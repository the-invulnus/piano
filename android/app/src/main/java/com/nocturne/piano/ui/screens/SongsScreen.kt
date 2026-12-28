package com.nocturne.piano.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.NocturneViewModel
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.data.SONGS
import com.nocturne.piano.data.Song
import com.nocturne.piano.ui.components.EngineStatusPill
import com.nocturne.piano.ui.components.NocturnePageHeader
import com.nocturne.piano.ui.components.ThinProgressBar
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.Ink
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary
import kotlin.math.roundToInt

@Composable
fun SongsScreen(
    state: PianoUiState,
    viewModel: NocturneViewModel,
    onBack: () -> Unit,
    onSongStarted: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val engineReady = state.enginePhase == EnginePhase.Ready
    val songProgress by viewModel.songProgressState.collectAsStateWithLifecycle()

    Column(
        modifier = modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.safeDrawing),
    ) {
        NocturnePageHeader(
            title = "示范曲库",
            subtitle = "离线曲目 · 播放后返回全屏键盘跟随落键",
            onBack = onBack,
            trailing = {
                Row(
                    modifier = Modifier
                        .heightIn(min = 34.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Gold.copy(alpha = 0.12f))
                        .border(1.dp, Gold.copy(alpha = 0.28f), RoundedCornerShape(8.dp))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "${SONGS.size} 首",
                        style = MaterialTheme.typography.labelMedium.copy(fontSize = 11.sp),
                        color = GoldBright,
                    )
                }
            },
        )

        if (!engineReady) {
            Box(modifier = Modifier.padding(horizontal = 14.dp, vertical = 4.dp)) {
                EngineStatusPill(
                    state = state,
                    onRetry = viewModel::retryAudio,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }

        LazyVerticalGrid(
            columns = GridCells.Adaptive(minSize = 330.dp),
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            contentPadding = PaddingValues(
                start = 14.dp,
                end = 14.dp,
                top = 6.dp,
                bottom = 20.dp,
            ),
        ) {
            items(SONGS, key = { it.id }) { song ->
                val isCurrent = state.playingSongId == song.id
                SongCard(
                    song = song,
                    isCurrent = isCurrent,
                    paused = isCurrent && state.songPaused,
                    progress = if (isCurrent) songProgress else 0f,
                    engineReady = engineReady,
                    onCardClick = {
                        if (isCurrent) {
                            onSongStarted()
                        } else {
                            viewModel.playSong(song)
                            onSongStarted()
                        }
                    },
                    onTogglePause = viewModel::toggleSongPause,
                    onStop = viewModel::stopSong,
                )
            }
        }
    }
}

@Composable
private fun SongCard(
    song: Song,
    isCurrent: Boolean,
    paused: Boolean,
    progress: Float,
    engineReady: Boolean,
    onCardClick: () -> Unit,
    onTogglePause: () -> Unit,
    onStop: () -> Unit,
) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(Color(0xFF15171C))
            .border(
                width = 1.dp,
                color = if (isCurrent) Gold.copy(alpha = 0.56f) else LineSoft,
                shape = shape,
            )
            .clickable(
                enabled = engineReady,
                role = Role.Button,
                onClick = onCardClick,
            )
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(48.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(
                    if (isCurrent) {
                        Brush.verticalGradient(listOf(GoldBright, Gold))
                    } else {
                        Brush.verticalGradient(listOf(Color(0xFF272A31), Color(0xFF16181D)))
                    },
                ),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = if (isCurrent) {
                    Icons.Rounded.GraphicEq
                } else {
                    Icons.AutoMirrored.Rounded.QueueMusic
                },
                contentDescription = null,
                tint = if (isCurrent) Ink else Gold,
                modifier = Modifier.size(22.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = song.title,
                    style = MaterialTheme.typography.headlineMedium.copy(
                        fontFamily = FontFamily.Serif,
                        fontSize = 19.sp,
                    ),
                    color = if (isCurrent) GoldBright else TextPrimary,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = song.level,
                    style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                    color = TextSecondary,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color(0x14FFFFFF))
                        .padding(horizontal = 7.dp, vertical = 3.dp),
                )
            }
            Text(
                text = song.subtitle,
                style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                color = TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = "${song.composer} · ${song.bpm} BPM · ${formatTime(song.durationSeconds)}",
                style = MaterialTheme.typography.labelSmall.copy(
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                ),
                color = TextTertiary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (isCurrent) {
                Spacer(Modifier.height(7.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ThinProgressBar(
                        progress = progress,
                        modifier = Modifier.weight(1f),
                        height = 4,
                    )
                    Spacer(Modifier.width(8.dp))
                    Text(
                        text = if (paused) "已暂停" else "${(progress * 100).roundToInt()}%",
                        style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp),
                        color = GoldBright,
                    )
                }
            }
        }
        Spacer(Modifier.width(10.dp))
        if (isCurrent) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Gold.copy(alpha = 0.16f))
                        .border(1.dp, Gold.copy(alpha = 0.55f), RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button, onClick = onTogglePause),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = if (paused) Icons.Rounded.PlayArrow else Icons.Rounded.Pause,
                        contentDescription = if (paused) "继续示范" else "暂停示范",
                        tint = GoldBright,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(0x16FFFFFF))
                        .border(1.dp, LineSoft, RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button, onClick = onStop),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Stop,
                        contentDescription = "停止示范",
                        tint = TextPrimary,
                        modifier = Modifier.size(20.dp),
                    )
                }
            }
        } else {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .background(if (engineReady) Gold else Color(0x16FFFFFF))
                    .border(
                        width = 1.dp,
                        color = if (engineReady) Color.Transparent else LineSoft,
                        shape = CircleShape,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.PlayArrow,
                    contentDescription = "播放示范 ${song.title}",
                    tint = if (engineReady) Ink else TextTertiary,
                    modifier = Modifier.size(22.dp),
                )
            }
        }
    }
}

private fun formatTime(seconds: Float): String {
    val total = seconds.roundToInt().coerceAtLeast(0)
    return "%d:%02d".format(total / 60, total % 60)
}
