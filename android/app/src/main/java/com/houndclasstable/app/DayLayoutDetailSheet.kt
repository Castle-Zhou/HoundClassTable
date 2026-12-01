package com.houndclasstable.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.DayLayoutRule
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.layoutIdFor

/** 查看模式下某天的时间表规则详情。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DayLayoutDetailSheet(
    schedule: Schedule,
    dayKey: String,
    week: Int,
    onDismiss: () -> Unit,
    onEdit: () -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[layoutId]
    val layoutName = layout?.name ?: layoutId
    val isDefault = layoutId == schedule.meta.defaultTimeLayout
    val rules = schedule.dayLayouts[dayKey].orEmpty()

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Text("${weekdayLabel(dayKey)} 的时间表", fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text(
                "第 $week 周",
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            Surface(
                modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
                shape = RoundedCornerShape(12.dp),
                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
            ) {
                Column(Modifier.padding(14.dp)) {
                    Text(layoutName, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                    Text(
                        if (isDefault) "默认时间表" else "按周规则选择的时间表",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    val classCount = layout?.entries?.count {
                        it.type == com.houndclasstable.core.TimeEntry.TYPE_CLASS
                    } ?: 0
                    Text(
                        "$classCount 节上课时间",
                        fontSize = 13.sp,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
            }

            Text(
                "按周规则",
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(top = 14.dp),
            )
            if (rules.isEmpty()) {
                Text(
                    "没有按周规则，始终使用默认时间表。",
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
                TextButton(onClick = onDismiss) { Text("关闭") }
                TextButton(onClick = onEdit) { Text("编辑") }
            }
        }
    }
}

private fun description(rule: DayLayoutRule, schedule: Schedule, week: Int): String {
    val parity = when (rule.weekParity) {
        "odd" -> "单周"
        "even" -> "双周"
        else -> null
    }
    val layoutName = schedule.timeLayouts[rule.layout]?.name ?: rule.layout
    val parts = mutableListOf("第 ${rule.weeks} 周")
    if (parity != null) parts += parity
    parts += "→ $layoutName"
    if (rule.matches(week)) parts += "本周生效"
    return parts.joinToString(" · ")
}
