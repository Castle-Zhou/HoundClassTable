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
import androidx.compose.material3.Switch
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
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.TimeEntry
import com.houndclasstable.core.TimeLayout
import java.time.LocalTime
import java.time.format.DateTimeFormatter

private val timeFormat: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

private fun parseTime(value: String): LocalTime? =
    runCatching { LocalTime.parse(value, timeFormat) }.getOrNull()

private fun plusMinutes(value: String, minutes: Long): String {
    val time = parseTime(value) ?: LocalTime.of(8, 0)
    val next = time.plusMinutes(minutes)
    if (next <= time) return "23:59"
    return next.format(timeFormat)
}

/** 编辑多套作息时间表、默认时间表与每个时间点。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeLayoutEditorSheet(
    schedule: Schedule,
    onDismiss: () -> Unit,
    onApply: (Map<String, TimeLayout>, String) -> String?,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var layouts by remember(schedule) { mutableStateOf(schedule.timeLayouts) }
    var defaultId by remember(schedule) { mutableStateOf(schedule.meta.defaultTimeLayout) }
    var selectedId by remember(schedule) {
        mutableStateOf(schedule.meta.defaultTimeLayout)
    }
    var error by remember { mutableStateOf<String?>(null) }

    val selected = layouts[selectedId]
    val options = layouts.entries.sortedBy { it.key }
        .map { it.key to it.value.name }

    fun updateSelected(transform: (TimeLayout) -> TimeLayout) {
        val current = layouts[selectedId] ?: return
        layouts = layouts + (selectedId to transform(current))
    }

    fun updateEntry(index: Int, transform: (TimeEntry) -> TimeEntry) {
        updateSelected { layout ->
            val entries = layout.entries.toMutableList()
            entries[index] = transform(entries[index])
            layout.copy(entries = entries)
        }
    }

    fun nextEntryId(prefix: String): String {
        val entries = layouts[selectedId]?.entries.orEmpty()
        var index = entries.size + 1
        while (entries.any { it.id == "$prefix$index" }) index += 1
        return "$prefix$index"
    }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Text("时间表", fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text("每套作息有独立的 class / break 时间点；class 的 id 也是课表格子的 key。",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

            LayoutPicker(
                options = options,
                selected = selectedId,
                onSelected = { selectedId = it },
            )

            Row(
                modifier = Modifier.padding(top = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                TextButton(onClick = {
                    var index = layouts.size + 1
                    while (layouts.containsKey("layout-$index")) index += 1
                    val id = "layout-$index"
                    val base = layouts[selectedId]
                    val created = base?.copy(name = "新时间表") ?: TimeLayout(
                        "新时间表",
                        listOf(TimeEntry("p1", "第1节", "class", "08:00", "08:45")),
                    )
                    layouts = layouts + (id to created)
                    selectedId = id
                    error = null
                }) { Text("新建") }

                TextButton(
                    onClick = {
                        if (selectedId == defaultId) {
                            error = "默认时间表不能删除"
                            return@TextButton
                        }
                        val referenced = schedule.dayLayouts.values
                            .flatten()
                            .any { it.layout == selectedId }
                        if (referenced) {
                            error = "仍有星期规则引用该时间表，先修改星期规则"
                            return@TextButton
                        }
                        layouts = layouts - selectedId
                        selectedId = defaultId
                        error = null
                    },
                    enabled = selected != null,
                ) { Text("删除") }

                TextButton(
                    onClick = { defaultId = selectedId; error = null },
                    enabled = selected != null && selectedId != defaultId,
                ) { Text("设为默认") }
            }

            if (selected != null) {
                OutlinedTextField(
                    value = selected.name,
                    onValueChange = { value ->
                        updateSelected { it.copy(name = value) }
                    },
                    label = { Text("时间表名称") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                )

                selected.entries.forEachIndexed { index, entry ->
                    Surface(
                        modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
                        shape = RoundedCornerShape(12.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
                    ) {
                        Column(Modifier.padding(12.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text("时间点 ${index + 1}", fontWeight = FontWeight.Bold,
                                    fontSize = 13.sp)
                                Spacer(Modifier.weight(1f))
                                TextButton(onClick = {
                                    updateSelected { layout ->
                                        layout.copy(
                                            entries = layout.entries.toMutableList().also {
                                                it.removeAt(index)
                                            }
                                        )
                                    }
                                    error = null
                                }) { Text("删除") }
                            }

                            OutlinedTextField(
                                value = entry.name,
                                onValueChange = { value ->
                                    updateEntry(index) { it.copy(name = value) }
                                },
                                label = { Text("名称") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth(),
                            )

                            Row(
                                modifier = Modifier.padding(top = 6.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                FilterChip(
                                    selected = entry.type == TimeEntry.TYPE_CLASS,
                                    onClick = {
                                        updateEntry(index) {
                                            it.copy(type = TimeEntry.TYPE_CLASS,
                                                interruptsSpan = true)
                                        }
                                    },
                                    label = { Text("上课") },
                                )
                                FilterChip(
                                    selected = entry.type == TimeEntry.TYPE_BREAK,
                                    onClick = {
                                        updateEntry(index) {
                                            it.copy(type = TimeEntry.TYPE_BREAK)
                                        }
                                    },
                                    label = { Text("课间") },
                                )
                            }

                            Row(
                                modifier = Modifier.padding(top = 6.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                OutlinedTextField(
                                    value = entry.start,
                                    onValueChange = { value ->
                                        updateEntry(index) { it.copy(start = value) }
                                    },
                                    label = { Text("开始") },
                                    singleLine = true,
                                    isError = parseTime(entry.start) == null,
                                    modifier = Modifier.weight(1f),
                                )
                                OutlinedTextField(
                                    value = entry.end,
                                    onValueChange = { value ->
                                        updateEntry(index) { it.copy(end = value) }
                                    },
                                    label = { Text("结束") },
                                    singleLine = true,
                                    isError = parseTime(entry.end) == null,
                                    modifier = Modifier.weight(1f),
                                )
                            }

                            if (entry.type == TimeEntry.TYPE_BREAK) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(top = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("打断连堂", fontSize = 13.sp)
                                    Spacer(Modifier.weight(1f))
                                    Switch(
                                        checked = entry.interruptsSpan,
                                        onCheckedChange = { checked ->
                                            updateEntry(index) {
                                                it.copy(interruptsSpan = checked)
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }

                Row(
                    modifier = Modifier.padding(top = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    TextButton(onClick = {
                        val layout = layouts[selectedId] ?: return@TextButton
                        val lastEnd = layout.entries.lastOrNull()?.end ?: "08:00"
                        val start = plusMinutes(lastEnd, 10)
                        val end = plusMinutes(start, 45)
                        val classCount = layout.entries.count {
                            it.type == TimeEntry.TYPE_CLASS
                        }
                        val entry = TimeEntry(
                            id = nextEntryId("p"),
                            name = "第${classCount + 1}节",
                            type = TimeEntry.TYPE_CLASS,
                            start = start,
                            end = end,
                        )
                        updateSelected { it.copy(entries = it.entries + entry) }
                        error = null
                    }) { Text("添加上课") }

                    TextButton(onClick = {
                        val layout = layouts[selectedId] ?: return@TextButton
                        val lastEnd = layout.entries.lastOrNull()?.end ?: "08:00"
                        val start = plusMinutes(lastEnd, 0)
                        val end = plusMinutes(start, 10)
                        val entry = TimeEntry(
                            id = nextEntryId("b"),
                            name = "课间",
                            type = TimeEntry.TYPE_BREAK,
                            start = start,
                            end = end,
                            interruptsSpan = true,
                        )
                        updateSelected { it.copy(entries = it.entries + entry) }
                        error = null
                    }) { Text("添加课间") }
                }
            }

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
                        layouts.mapValues { (_, layout) ->
                            val sorted = layout.entries.sortedBy {
                                parseTime(it.start) ?: error("时间格式非法: ${it.start}")
                            }
                            TimeLayout(layout.name, sorted)
                        }
                    } catch (exception: Exception) {
                        error = exception.message ?: "时间表格式非法"
                        return@TextButton
                    }
                    if (!built.containsKey(defaultId)) {
                        error = "默认时间表不存在"
                        return@TextButton
                    }
                    val result = onApply(built, defaultId)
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
    Box(Modifier.fillMaxWidth().padding(top = 8.dp)) {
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
