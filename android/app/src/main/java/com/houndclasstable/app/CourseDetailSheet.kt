package com.houndclasstable.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.Rule
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.blockSlots
import com.houndclasstable.core.layoutIdFor
import com.houndclasstable.core.resolveEntry

/** 查看模式下的只读课程详情。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CourseDetailSheet(
    schedule: Schedule,
    dayKey: String,
    slotId: String,
    week: Int,
    onDismiss: () -> Unit,
    onEdit: () -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        CourseDetailContent(
            schedule = schedule,
            dayKey = dayKey,
            slotId = slotId,
            week = week,
            onEdit = onEdit,
            onClose = onDismiss,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

/** 课程详情正文；窄屏放进底部 sheet，阔屏放进固定侧栏。 */
@Composable
fun CourseDetailContent(
    schedule: Schedule,
    dayKey: String,
    slotId: String,
    week: Int,
    onEdit: () -> Unit,
    modifier: Modifier = Modifier,
    onClose: (() -> Unit)? = null,
) {
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[layoutId]
    val resolved = resolveEntry(schedule, dayKey, slotId, week, layoutId)
    val subject = resolved?.let { schedule.subjects[it.subject] }
    val entry = layout?.entries?.firstOrNull { it.id == slotId }
    val blockIds = resolved?.let { blockSlots(schedule, it, dayKey, week, layoutId) }.orEmpty()
    val blockEntries = blockIds.mapNotNull { id ->
        layout?.entries?.firstOrNull { it.id == id }
    }
    val periodLabel = when {
        blockEntries.size > 1 -> "${blockEntries.first().name}–${blockEntries.last().name}"
        else -> entry?.name ?: slotId
    }
    val timeLabel = when {
        blockEntries.size > 1 -> "${blockEntries.first().start}–${blockEntries.last().end}"
        entry != null -> "${entry.start}–${entry.end}"
        else -> ""
    }
    val rules = schedule.grid[dayKey]?.get(slotId).orEmpty()

    Column(
        modifier = modifier
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 18.dp, vertical = 8.dp),
    ) {
        Text("课程详情", fontSize = 18.sp, fontWeight = FontWeight.Bold)
        Text(
            "${weekdayLabel(dayKey)} · 第 $week 周 · $periodLabel",
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )

        Surface(
            modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
            shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
            color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
        ) {
            Column(Modifier.padding(14.dp)) {
                if (resolved != null && subject != null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            Modifier
                                .size(10.dp)
                                .background(parseSubjectColor(subject.color), CircleShape),
                        )
                        Spacer(Modifier.size(8.dp))
                        Text(subject.name, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                    }
                    if (!subject.shortName.isNullOrBlank()) {
                        Text(
                            "简称：${subject.shortName}",
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Text(
                        timeLabel,
                        fontSize = 14.sp,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                    if (!resolved.location.isNullOrBlank()) {
                        Text(
                            "教室：${resolved.location}",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    if (!subject.teacher.isNullOrBlank()) {
                        Text(
                            "教师：${subject.teacher}",
                            fontSize = 13.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                } else {
                    Text("这一节本周没有课", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                }
            }
        }

        Text(
            "规则",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(top = 14.dp),
        )
        if (rules.isEmpty()) {
            Text(
                "没有规则，这一节是空堂。",
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 4.dp),
            )
        } else {
            rules.forEach { rule ->
                Text(
                    description(rule, schedule, week),
                    fontSize = 12.sp,
                    color = if (rule.matches(week)) MaterialTheme.colorScheme.primary
                    else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth().padding(vertical = 14.dp),
            horizontalArrangement = Arrangement.End,
        ) {
            if (onClose != null) {
                TextButton(onClick = onClose) { Text("关闭") }
            }
            TextButton(onClick = onEdit) { Text("编辑") }
        }
    }
}

private fun description(rule: Rule, schedule: Schedule, week: Int): String {
    val parity = when (rule.weekParity) {
        "odd" -> "单周"
        "even" -> "双周"
        else -> null
    }
    val subjectName = schedule.subjects[rule.subject]?.name ?: rule.subject
    val parts = mutableListOf(subjectName, "第 ${rule.weeks} 周")
    if (parity != null) parts += parity
    if (rule.span > 1) parts += "连堂 ${rule.span} 节"
    rule.location?.takeIf { it.isNotBlank() }?.let { parts += it }
    if (rule.matches(week)) parts += "本周生效"
    return parts.joinToString(" · ")
}
