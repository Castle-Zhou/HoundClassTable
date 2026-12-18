package com.houndclasstable.app

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.ScheduleLibraryEntry

/** 多课表选择、导入、导出与删除面板。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ScheduleLibrarySheet(
    entries: List<ScheduleLibraryEntry>,
    activeId: String,
    onDismiss: () -> Unit,
    onSelect: (ScheduleLibraryEntry) -> Unit,
    onCreate: () -> Unit,
    onImport: (String, String) -> Unit,
    onDuplicate: (ScheduleLibraryEntry) -> Unit,
    onRename: (ScheduleLibraryEntry) -> Unit,
    onDelete: (ScheduleLibraryEntry) -> Unit,
    textForExport: (ScheduleLibraryEntry) -> String?,
    isCloudConfigured: (ScheduleLibraryEntry) -> Boolean,
    onError: (String) -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val name = queryDisplayName(context, uri) ?: "导入课表.jsonc"
            val text = context.contentResolver.openInputStream(uri)
                ?.bufferedReader(Charsets.UTF_8)
                ?.use { it.readText() }
                ?: error("无法读取课表文件")
            name to text
        }.onSuccess { (name, text) ->
            onImport(name, text)
        }.onFailure { error ->
            onError(error.message ?: "导入课表失败")
        }
    }
    var pendingExport by remember { mutableStateOf<Pair<String, String>?>(null) }
    val exporter = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        val pending = pendingExport
        pendingExport = null
        if (uri == null || pending == null) return@rememberLauncherForActivityResult
        runCatching {
            context.contentResolver.openOutputStream(uri)
                ?.bufferedWriter(Charsets.UTF_8)
                ?.use { it.write(pending.second) }
                ?: error("无法写入导出文件")
        }.onFailure { error ->
            onError(error.message ?: "导出课表失败")
        }
    }

    fun exportEntry(entry: ScheduleLibraryEntry) {
        val text = textForExport(entry)
        if (text == null) {
            onError("无法读取课表文件")
            return
        }
        val fileName = suggestedFileName(entry.name)
        pendingExport = fileName to text
        exporter.launch(fileName)
    }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .padding(bottom = 24.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "课表",
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onCreate) {
                    Text("新建")
                }
                TextButton(onClick = { picker.launch(arrayOf("*/*")) }) {
                    Text("导入课表…")
                }
            }
            Text(
                "选择要加载的课表；每份课表保存在本机，可独立配置 WebDAV 同步。",
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(8.dp))
            Column(Modifier.verticalScroll(rememberScrollState())) {
                entries.forEach { entry ->
                    val active = entry.id == activeId
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clickable(enabled = !active) { onSelect(entry) }
                                .padding(vertical = 10.dp, horizontal = 4.dp),
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Box(
                                    Modifier
                                        .size(6.dp)
                                        .clip(CircleShape)
                                        .background(
                                            if (active) MaterialTheme.colorScheme.primary
                                            else Color.Transparent
                                        ),
                                )
                                Text(
                                    entry.name,
                                    fontSize = 14.sp,
                                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                )
                            }
                            val parts = buildList {
                                entry.semesterStart
                                    ?.takeIf { it.isNotBlank() }
                                    ?.let { add("学期起始 $it") }
                                add(if (isCloudConfigured(entry)) "已配置同步" else "未同步")
                            }
                            Text(
                                parts.joinToString(" · "),
                                fontSize = 11.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        TextButton(
                            onClick = { exportEntry(entry) },
                            modifier = Modifier.width(40.dp),
                            contentPadding = PaddingValues(0.dp),
                        ) {
                            Text("导出", fontSize = 11.sp)
                        }
                        TextButton(
                            onClick = { onDuplicate(entry) },
                            modifier = Modifier.width(40.dp),
                            contentPadding = PaddingValues(0.dp),
                        ) {
                            Text("复制", fontSize = 11.sp)
                        }
                        TextButton(
                            onClick = { onRename(entry) },
                            modifier = Modifier.width(54.dp),
                            contentPadding = PaddingValues(0.dp),
                        ) {
                            Text("重命名", fontSize = 11.sp)
                        }
                        if (entries.size > 1) {
                            TextButton(
                                onClick = { onDelete(entry) },
                                modifier = Modifier.width(40.dp),
                                contentPadding = PaddingValues(0.dp),
                            ) {
                                Text(
                                    "删除",
                                    fontSize = 11.sp,
                                    color = MaterialTheme.colorScheme.error,
                                )
                            }
                        }
                    }
                    HorizontalDivider(
                        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.4f),
                    )
                }
            }
        }
    }
}

private fun queryDisplayName(context: Context, uri: Uri): String? {
    context.contentResolver.query(
        uri,
        arrayOf(OpenableColumns.DISPLAY_NAME),
        null,
        null,
        null,
    )?.use { cursor ->
        if (cursor.moveToFirst()) {
            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0) return cursor.getString(index)
        }
    }
    return null
}

private fun suggestedFileName(name: String): String {
    val cleaned = name.replace(Regex("[/\\\\:*?\"<>|]"), "_").trim()
    return "${cleaned.ifEmpty { "课表" }}.jsonc"
}
