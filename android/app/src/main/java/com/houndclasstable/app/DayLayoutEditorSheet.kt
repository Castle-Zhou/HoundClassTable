package com.houndclasstable.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.DayLayoutRule
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.parseWeeks

private data class DayRuleDraft(
    val weeks: String,
    val parity: String?,
    val layout: String,
)

/** 编辑某个星期按周次切换时间表的规则。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DayLayoutEditorSheet(
    schedule: Schedule,
    dayKey: String,
    week: Int,
    onDismiss: () -> Unit,
    onApply: (List<DayLayoutRule>) -> String?,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val layoutOptions = remember(schedule.timeLayouts) {
        schedule.timeLayouts.entries
            .sortedBy { it.key }
            .map { it.key to it.value.name }
    }
    var drafts by remember(schedule, dayKey) {
        mutableStateOf(
            schedule.dayLayouts[dayKey].orEmpty().map {
                DayRuleDraft(it.weeks, it.weekParity, it.layout)
            }
        )
    }
    var error by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Text("${weekdayLabel(dayKey)} 的时间表规则",
                fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text("按顺序取第一条命中当前周的规则；没有规则时使用默认时间表「${
                schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.name
                    ?: schedule.meta.defaultTimeLayout
            }」。",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

            drafts.forEachIndexed { index, draft ->
                Surface(
                    modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
                ) {
                    Column(Modifier.padding(12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("规则 ${index + 1}", fontWeight = FontWeight.Bold, fontSize = 13.sp)
                            Spacer(Modifier.weight(1f))
                            TextButton(onClick = {
                                drafts = drafts.toMutableList().also { it.removeAt(index) }
                                error = null
                            }) { Text("删除") }
                        }
                        OutlinedTextField(
                            value = draft.weeks,
                            onValueChange = { value ->
                                drafts = drafts.toMutableList().also {
                                    it[index] = it[index].copy(weeks = value)
                                }
                            },
                            label = { Text("周次") },
                            singleLine = true,
                            isError = runCatching { parseWeeks(draft.weeks) }.isFailure,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Row(
                            modifier = Modifier.padding(top = 6.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            FilterChip(
                                selected = draft.parity == null,
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = it[index].copy(parity = null)
                                    }
                                },
                                label = { Text("不限") },
                            )
                            FilterChip(
                                selected = draft.parity == "odd",
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = it[index].copy(parity = "odd")
                                    }
                                },
                                label = { Text("单周") },
                            )
                            FilterChip(
                                selected = draft.parity == "even",
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = it[index].copy(parity = "even")
                                    }
                                },
                                label = { Text("双周") },
                            )
                        }
                        Spacer(Modifier.padding(top = 4.dp))
                        LayoutPicker(
                            options = layoutOptions,
                            selected = draft.layout,
                            onSelected = { layout ->
                                drafts = drafts.toMutableList().also {
                                    it[index] = it[index].copy(layout = layout)
                                }
                            },
                        )
                    }
                }
            }

            TextButton(
                onClick = {
                    drafts = drafts + DayRuleDraft(
                        weeks = week.toString(),
                        parity = null,
                        layout = schedule.meta.defaultTimeLayout,
                    )
                },
                modifier = Modifier.padding(top = 6.dp),
            ) { Text("添加规则") }

            if (error != null) {
                Text(error!!, color = MaterialTheme.colorScheme.error, fontSize = 12.sp,
                    modifier = Modifier.padding(vertical = 4.dp))
            }

            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
                horizontalArrangement = Arrangement.End,
            ) {
                TextButton(onClick = onDismiss) { Text("取消") }
                TextButton(onClick = {
                    val built = try {
                        drafts.map {
                            DayLayoutRule(
                                weeks = it.weeks.trim(),
                                weekParity = it.parity,
                                layout = it.layout,
                            )
                        }
                    } catch (exception: Exception) {
                        error = exception.message ?: "规则格式非法"
                        return@TextButton
                    }
                    val result = onApply(built)
                    if (result == null) onDismiss() else error = result
                }) { Text("应用") }
            }
        }
    }
}

@Composable
private fun LayoutPicker(
    options: List<Pair<String, String>>,
    selected: String,
    onSelected: (String) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    val label = options.firstOrNull { it.first == selected }?.second ?: selected

    Box(Modifier.fillMaxWidth()) {
        OutlinedButton(
            onClick = { expanded = true },
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text(label, modifier = Modifier.weight(1f),
                textAlign = androidx.compose.ui.text.style.TextAlign.Start)
            Text("▾")
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { (id, name) ->
                DropdownMenuItem(
                    text = { Text(name) },
                    onClick = {
                        expanded = false
                        onSelected(id)
                    },
                )
            }
        }
    }
}
