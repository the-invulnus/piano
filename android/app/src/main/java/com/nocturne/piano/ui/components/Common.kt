package com.nocturne.piano.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nocturne.piano.EnginePhase
import com.nocturne.piano.PianoUiState
import com.nocturne.piano.ui.theme.Gold
import com.nocturne.piano.ui.theme.GoldBright
import com.nocturne.piano.ui.theme.GoldDeep
import com.nocturne.piano.ui.theme.Ink
import com.nocturne.piano.ui.theme.Ivory
import com.nocturne.piano.ui.theme.LineSoft
import com.nocturne.piano.ui.theme.Rose
import com.nocturne.piano.ui.theme.TextPrimary
import com.nocturne.piano.ui.theme.TextSecondary
import com.nocturne.piano.ui.theme.TextTertiary

@Composable
fun BrandMark(modifier: Modifier = Modifier, light: Boolean = true) {
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        val barWidth = w * 0.135f
        val gap = w * 0.065f
        val startX = (w - (barWidth * 5 + gap * 4)) / 2f
        val heights = listOf(0.46f, 0.66f, 0.88f, 0.66f, 0.46f)
        val colors = if (light) {
            listOf(GoldDeep, Gold, GoldBright, Gold, GoldDeep)
        } else {
            listOf(Gold, GoldBright, Ivory, GoldBright, Gold)
        }
        heights.forEachIndexed { index, ratio ->
            val barHeight = h * ratio
            val left = startX + index * (barWidth + gap)
            drawRoundRect(
                color = colors[index],
                topLeft = Offset(left, h - barHeight),
                size = Size(barWidth, barHeight),
                cornerRadius = CornerRadius(barWidth * 0.42f, barWidth * 0.42f),
            )
        }
        drawCircle(
            color = GoldBright.copy(alpha = 0.9f),
            radius = w * 0.035f,
            center = Offset(startX + barWidth * 2.5f + gap * 2, h * 0.035f),
        )
    }
}

@Composable
fun EngineStatusPill(
    state: PianoUiState,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val isError = state.enginePhase == EnginePhase.Error
    val accent = if (isError) Rose else Gold
    val label = if (isError) "音频异常 · 重试" else "正在载入音源…"
    val shape = RoundedCornerShape(8.dp)

    Row(
        modifier = modifier
            .heightIn(min = 38.dp)
            .clip(shape)
            .background(accent.copy(alpha = 0.14f))
            .border(1.dp, accent.copy(alpha = 0.5f), shape)
            .then(
                if (isError) {
                    Modifier.clickable(role = Role.Button, onClick = onRetry)
                } else {
                    Modifier
                },
            )
            .semantics {
                contentDescription = if (isError) {
                    "音频引擎异常：${state.engineMessage}，点按重试"
                } else {
                    "正在载入钢琴音源"
                }
            }
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (isError) {
            Icon(
                imageVector = Icons.Rounded.Refresh,
                contentDescription = null,
                tint = Rose,
                modifier = Modifier.size(14.dp),
            )
        } else {
            Box(
                Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(Gold),
            )
        }
        Spacer(Modifier.width(6.dp))
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = if (isError) Rose else GoldBright,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
fun SectionLabel(
    title: String,
    modifier: Modifier = Modifier,
    caption: String? = null,
) {
    Column(modifier) {
        Text(
            text = title,
            style = MaterialTheme.typography.labelMedium.copy(
                letterSpacing = 1.4.sp,
                fontSize = 11.sp,
            ),
            color = Gold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (caption != null) {
            Spacer(Modifier.height(2.dp))
            Text(
                text = caption,
                style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp),
                color = TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
fun <T> SegmentedChips(
    options: List<T>,
    selected: T,
    onSelected: (T) -> Unit,
    label: (T) -> String,
    modifier: Modifier = Modifier,
    height: Dp = 40.dp,
    fontSize: TextUnit = 12.sp,
) {
    val outerShape = RoundedCornerShape(8.dp)
    val innerShape = RoundedCornerShape(6.dp)
    Row(
        modifier = modifier
            .heightIn(min = height)
            .height(height)
            .clip(outerShape)
            .background(Color(0x14FFFFFF))
            .border(1.dp, LineSoft, outerShape)
            .padding(2.dp)
            .selectableGroup(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEach { option ->
            val isSelected = option == selected
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(innerShape)
                    .background(
                        if (isSelected) {
                            Brush.verticalGradient(listOf(GoldBright, Gold))
                        } else {
                            Brush.verticalGradient(listOf(Color.Transparent, Color.Transparent))
                        },
                    )
                    .selectable(
                        selected = isSelected,
                        role = Role.Tab,
                        onClick = { onSelected(option) },
                    )
                    .padding(horizontal = 4.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label(option),
                    color = if (isSelected) Ink else TextSecondary,
                    fontSize = fontSize,
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
fun ToggleChip(
    label: String,
    checked: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = modifier
            .heightIn(min = 40.dp)
            .clip(shape)
            .background(if (checked) Gold.copy(alpha = 0.16f) else Color(0x12FFFFFF))
            .border(1.dp, if (checked) Gold.copy(alpha = 0.6f) else LineSoft, shape)
            .selectable(selected = checked, role = Role.Checkbox, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (checked) {
            Icon(
                imageVector = Icons.Rounded.Check,
                contentDescription = null,
                tint = Gold,
                modifier = Modifier.size(13.dp),
            )
            Spacer(Modifier.width(4.dp))
        }
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(fontSize = 11.5.sp),
            color = if (checked) GoldBright else TextSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
fun IconCircleButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
    enabled: Boolean = true,
    containerColor: Color = Color(0x14FFFFFF),
    contentColor: Color = TextPrimary,
    borderColor: Color = LineSoft,
) {
    val shape = RoundedCornerShape(8.dp)
    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(if (enabled) containerColor else Color(0x0AFFFFFF))
            .border(1.dp, borderColor, shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = if (enabled) contentColor else TextTertiary,
            modifier = Modifier.size(size * 0.48f),
        )
    }
}

@Composable
fun GoldPillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    active: Boolean = false,
    enabled: Boolean = true,
) {
    val shape = RoundedCornerShape(10.dp)
    val background: Brush = when {
        !enabled -> Brush.verticalGradient(listOf(Color(0x1AFFFFFF), Color(0x1AFFFFFF)))
        active -> Brush.verticalGradient(listOf(Color(0xFF2A2319), Color(0xFF18140F)))
        else -> Brush.verticalGradient(listOf(GoldBright, Gold))
    }
    val contentColor = when {
        !enabled -> TextTertiary
        active -> GoldBright
        else -> Ink
    }
    val borderColor = when {
        active -> Gold.copy(alpha = 0.65f)
        !enabled -> LineSoft
        else -> Color.Transparent
    }
    Row(
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(shape)
            .background(background)
            .border(1.dp, borderColor, shape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = contentColor,
                modifier = Modifier.size(18.dp),
            )
            Spacer(Modifier.width(8.dp))
        }
        Text(
            text = text,
            style = MaterialTheme.typography.titleMedium.copy(
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.4.sp,
            ),
            color = contentColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
