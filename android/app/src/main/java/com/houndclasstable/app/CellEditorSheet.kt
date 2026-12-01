package com.houndclasstable.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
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
import com.houndclasstable.core.Rule
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.layoutIdFor
import com.houndclasstable.core.maxSpan
import com.houndclasstable.core.parseWeeks
import com.houndclasstable.core.resolveEntry

private data class RuleDraft(
    val weeks: String,
    val parity: String?,
    val subject: String,
    val location: String,
    val span: Int,
)

/** 某天某节的规则编辑器。规则按单元格保存，可包含多个周次/单双周规则。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CellEditorSheet(
    schedule: Schedule,
    dayKey: String,
    slotId: String,
    week: Int,
    onDismiss: () -> Unit,
    onApply: (List<Rule>) -> String?,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val subjectOptions = remember(schedule.subjects) {
        schedule.subjects.entries
            .sortedBy { it.value.name }
            .map { it.key to it.value.name }
    }
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val slotName = schedule.timeLayouts[layoutId]?.entries
        ?.firstOrNull { it.id == slotId }?.name ?: slotId
    val spanLimit = maxSpan(schedule, layoutId, slotId).coerceAtLeast(1)
    val resolved = resolveEntry(schedule, dayKey, slotId, week, layoutId)
    val resolvedSubject = resolved?.let { schedule.subjects[it.subject] }

    var drafts by remember(schedule, dayKey, slotId) {
        mutableStateOf(
            schedule.grid[dayKey]?.get(slotId).orEmpty().map { rule ->
                RuleDraft(
                    weeks = rule.weeks,
                    parity = rule.weekParity,
                    subject = rule.subject,
                    location = rule.location.orEmpty(),
                    span = rule.span,
                )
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
            Text("编辑 ${weekdayLabel(dayKey)} · $slotName",
                fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text("第 $week 周预览；规则可覆盖多个周次。",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

            if (resolved != null) {
                Surface(
                    modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(10.dp),
                    color = MaterialTheme.colorScheme.primary.copy(alpha = 0.08f),
                ) {
                    Column(Modifier.padding(10.dp)) {
                        Text(
                            resolvedSubject?.name ?: resolved.subject,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                        val meta = listOfNotNull(
                            resolved.location?.takeIf { it.isNotBlank() },
                            resolvedSubject?.teacher?.takeIf { it.isNotBlank() },
                        ).joinToString(" · ")
                        if (meta.isNotBlank()) {
                            Text(
                                meta,
                                fontSize = 12.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }

            if (drafts.isEmpty()) {
                Text(
                    "这一格还没有规则。添加一条规则即可排课。",
                    modifier = Modifier.padding(vertical = 14.dp),
                    fontSize = 13.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            drafts.forEachIndexed { index, draft ->
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 12.dp),
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
                ) {
                    Column(Modifier.padding(12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("规则 ${index + 1}", fontWeight = FontWeight.Bold,
                                fontSize = 13.sp)
                            Spacer(Modifier.weight(1f))
                            TextButton(onClick = {
                                drafts = drafts.toMutableList().also { it.removeAt(index) }
                                error = null
                            }) { Text("删除") }
                        }

                        SubjectPicker(
                            options = subjectOptions,
                            selected = draft.subject,
                            onSelected = { subject ->
                                drafts = drafts.toMutableList().also {
                                    it[index] = draft.copy(subject = subject)
                                }
                            },
                        )

                        OutlinedTextField(
                            value = draft.weeks,
                            onValueChange = { value ->
                                drafts = drafts.toMutableList().also {
                                    it[index] = it[index].copy(weeks = value)
                                }
                            },
                            label = { Text("周次") },
                            placeholder = { Text("如 1-8,10,12-16") },
                            singleLine = true,
                            isError = runCatching { parseWeeks(draft.weeks) }.isFailure,
                            modifier = Modifier.fillMaxWidth(),
                        )

                        Row(
                            modifier = Modifier.padding(top = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            FilterChip(
                                selected = draft.parity == null,
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = draft.copy(parity = null)
                                    }
                                },
                                label = { Text("不限") },
                            )
                            FilterChip(
                                selected = draft.parity == "odd",
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = draft.copy(parity = "odd")
                                    }
                                },
                                label = { Text("单周") },
                            )
                            FilterChip(
                                selected = draft.parity == "even",
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = draft.copy(parity = "even")
                                    }
                                },
                                label = { Text("双周") },
                            )
                        }

                        OutlinedTextField(
                            value = draft.location,
                            onValueChange = { value ->
                                drafts = drafts.toMutableList().also {
                                    it[index] = it[index].copy(location = value)
                                }
                            },
                            label = { Text("教室覆盖（可选）") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                        )

                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("连堂", fontSize = 13.sp)
                            TextButton(
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = draft.copy(
                                            span = (draft.span - 1).coerceAtLeast(1)
                                        )
                                    }
                                },
                                enabled = draft.span > 1,
                            ) { Text("-") }
                            Text("${draft.span} 节", fontSize = 13.sp)
                            TextButton(
                                onClick = {
                                    drafts = drafts.toMutableList().also {
                                        it[index] = draft.copy(
                                            span = (draft.span + 1).coerceAtMost(spanLimit)
                                        )
                                    }
                                },
                                enabled = draft.span < spanLimit,
                            ) { Text("+") }
                            Spacer(Modifier.weight(1f))
                            Text("上限 $spanLimit", fontSize = 10.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }

            TextButton(
                onClick = {
                    if (subjectOptions.isEmpty()) {
                        error = "请先创建科目"
                        return@TextButton
                    }
                    drafts = drafts + RuleDraft(
                        weeks = week.toString(),
                        parity = null,
                        subject = subjectOptions.first().first,
                        location = "",
                        span = 1,
                    )
                },
                modifier = Modifier.padding(top = 6.dp),
            ) { Text("添加规则") }

            if (error != null) {
                Text(error!!, color = MaterialTheme.colorScheme.error,
                    fontSize = 12.sp, modifier = Modifier.padding(vertical = 4.dp))
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 12.dp),
                horizontalArrangement = Arrangement.End,
            ) {
                TextButton(onClick = onDismiss) { Text("取消") }
                Spacer(Modifier.width(4.dp))
                TextButton(onClick = {
                    val built = try {
                        drafts.map { draft ->
                            Rule(
                                weeks = draft.weeks.trim(),
                                weekParity = draft.parity,
                                subject = draft.subject,
                                location = draft.location.trim().ifBlank { null },
                                span = draft.span,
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
private fun SubjectPicker(
    options: List<Pair<String, String>>,
    selected: String,
    onSelected: (String) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    val label = options.firstOrNull { it.first == selected }?.second ?: selected

    Box(Modifier.fillMaxWidth().padding(top = 8.dp)) {
        OutlinedButton(
            onClick = { expanded = true },
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text(label, modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Start)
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
