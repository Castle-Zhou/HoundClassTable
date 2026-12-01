package com.houndclasstable.app

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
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
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.Subject

private val colorPresets = listOf(
    "#C0392B", "#2980B9", "#27AE60", "#8E44AD", "#D35400",
    "#16A085", "#E5C07B", "#56B6C2", "#E06C75", "#98C379",
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SubjectManagerSheet(
    schedule: Schedule,
    onDismiss: () -> Unit,
    onSave: (id: String, subject: Subject) -> String?,
    onDelete: (id: String) -> String?,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var editing by remember { mutableStateOf<SubjectEditTarget?>(null) }
    var pendingDelete by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("科目", fontSize = 18.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.weight(1f))
                TextButton(onClick = {
                    var index = schedule.subjects.size + 1
                    while (schedule.subjects.containsKey("subject-$index")) index += 1
                    editing = SubjectEditTarget("subject-$index", null)
                }) { Text("新建科目") }
            }
            Text("删除仍被课表规则引用的科目会被拒绝。",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

            schedule.subjects.entries.sortedBy { it.value.name }.forEach { (id, subject) ->
                Surface(
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    shape = RoundedCornerShape(10.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.28f),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            Modifier
                                .size(12.dp)
                                .background(parseSubjectColor(subject.color), CircleShape),
                        )
                        Column(
                            Modifier
                                .weight(1f)
                                .padding(horizontal = 10.dp),
                        ) {
                            Text(subject.name, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                            val detail = listOfNotNull(
                                subject.shortName?.takeIf { it.isNotBlank() },
                                subject.teacher?.takeIf { it.isNotBlank() },
                            ).joinToString(" · ")
                            if (detail.isNotBlank()) {
                                Text(detail, fontSize = 11.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        TextButton(onClick = {
                            editing = SubjectEditTarget(id, subject)
                        }) { Text("编辑") }
                        TextButton(onClick = { pendingDelete = id }) { Text("删除") }
                    }
                }
            }

            if (error != null) {
                Text(error!!, color = MaterialTheme.colorScheme.error, fontSize = 12.sp,
                    modifier = Modifier.padding(top = 8.dp))
            }
            Spacer(Modifier.padding(bottom = 20.dp))
        }
    }

    editing?.let { target ->
        SubjectEditDialog(
            target = target,
            onDismiss = { editing = null },
            onSave = { id, subject ->
                val result = onSave(id, subject)
                if (result == null) editing = null
                result
            },
        )
    }

    pendingDelete?.let { id ->
        AlertDialog(
            onDismissRequest = { pendingDelete = null },
            title = { Text("删除科目") },
            text = { Text("确定删除「${schedule.subjects[id]?.name ?: id}」吗？") },
            confirmButton = {
                TextButton(onClick = {
                    val result = onDelete(id)
                    pendingDelete = null
                    error = result
                }) { Text("删除") }
            },
            dismissButton = {
                TextButton(onClick = { pendingDelete = null }) { Text("取消") }
            },
        )
    }
}

private data class SubjectEditTarget(val id: String, val subject: Subject?)

@Composable
private fun SubjectEditDialog(
    target: SubjectEditTarget,
    onDismiss: () -> Unit,
    onSave: (id: String, subject: Subject) -> String?,
) {
    val existing = target.subject
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var shortName by remember { mutableStateOf(existing?.shortName.orEmpty()) }
    var color by remember { mutableStateOf(existing?.color ?: colorPresets.first()) }
    var teacher by remember { mutableStateOf(existing?.teacher.orEmpty()) }
    var location by remember { mutableStateOf(existing?.location.orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (existing == null) "新建科目" else "编辑科目") },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("名称") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = shortName,
                    onValueChange = { shortName = it },
                    label = { Text("简称（菜单栏/窄屏用，可选）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = color,
                    onValueChange = { color = it },
                    label = { Text("颜色 #RRGGBB") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                ) {
                    colorPresets.forEach { preset ->
                        Box(
                            Modifier
                                .size(24.dp)
                                .background(parseSubjectColor(preset), CircleShape)
                                .border(
                                    width = if (color.equals(preset, true)) 2.dp else 1.dp,
                                    color = if (color.equals(preset, true))
                                        MaterialTheme.colorScheme.primary
                                    else MaterialTheme.colorScheme.outlineVariant,
                                    shape = CircleShape,
                                )
                                .clickable { color = preset },
                        )
                    }
                }
                OutlinedTextField(
                    value = teacher,
                    onValueChange = { teacher = it },
                    label = { Text("教师（可选）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = location,
                    onValueChange = { location = it },
                    label = { Text("默认教室（可选）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (error != null) {
                    Text(error!!, color = MaterialTheme.colorScheme.error, fontSize = 12.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                if (name.isBlank()) {
                    error = "名称不能为空"
                    return@TextButton
                }
                if (runCatching { android.graphics.Color.parseColor(color) }.isFailure) {
                    error = "颜色格式应为 #RRGGBB"
                    return@TextButton
                }
                val subject = Subject(
                    name = name.trim(),
                    shortName = shortName.trim().ifBlank { null },
                    color = color.trim(),
                    teacher = teacher.trim().ifBlank { null },
                    location = location.trim().ifBlank { null },
                )
                val result = onSave(target.id, subject)
                if (result != null) error = result
            }) { Text("保存") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消") }
        },
    )
}
