package com.houndclasstable.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.SyncForce
import com.houndclasstable.core.SyncSettings

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SyncSettingsSheet(
    settings: SyncSettings,
    password: String,
    syncing: Boolean,
    status: String?,
    syncError: String?,
    scheduleName: String = "",
    onDismiss: () -> Unit,
    onSave: (SyncSettings, String) -> String?,
    onSync: (SyncForce) -> String?,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var server by remember(settings) { mutableStateOf(settings.server) }
    var username by remember(settings) { mutableStateOf(settings.username) }
    var remotePath by remember(settings) { mutableStateOf(settings.remotePath) }
    var autoSync by remember(settings) { mutableStateOf(settings.autoSync) }
    var passwordValue by remember(password) { mutableStateOf(password) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    fun currentSettings(): SyncSettings = settings.copy(
        server = server.trim(),
        username = username.trim(),
        remotePath = remotePath.trim(),
        autoSync = autoSync,
    )

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
        ) {
            Text("WebDAV 同步", fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text(
                buildString {
                    val name = scheduleName.trim()
                    if (name.isNotEmpty()) append("当前课表：$name。")
                    append("每份课表有独立的同步配置，同步单元是整份课表文件；冲突时不会自动覆盖任何一边。")
                },
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text("建议使用 HTTPS；HTTP 仅建议在可信局域网使用。",
                fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

            OutlinedTextField(
                value = server,
                onValueChange = { server = it },
                label = { Text("服务器") },
                placeholder = { Text("https://example.com/dav") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
            )
            OutlinedTextField(
                value = username,
                onValueChange = { username = it },
                label = { Text("用户名") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = passwordValue,
                onValueChange = { passwordValue = it },
                label = { Text("密码") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = remotePath,
                onValueChange = { remotePath = it },
                label = { Text("远端路径") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("保存后自动同步", fontSize = 13.sp)
                Spacer(Modifier.weight(1f))
                Switch(checked = autoSync, onCheckedChange = { autoSync = it })
            }

            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (syncing) {
                    CircularProgressIndicator(Modifier.padding(4.dp), strokeWidth = 2.dp)
                }
                Text(
                    error ?: syncError ?: message ?: status ?: "",
                    fontSize = 12.sp,
                    color = if (error != null || syncError != null)
                        MaterialTheme.colorScheme.error
                    else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
                horizontalArrangement = Arrangement.End,
            ) {
                TextButton(onClick = onDismiss) { Text("关闭") }
                TextButton(
                    onClick = {
                        val result = onSave(currentSettings(), passwordValue)
                        error = null
                        message = result ?: "已保存"
                        if (result != null) error = result
                    },
                    enabled = !syncing,
                ) { Text("保存") }
                TextButton(
                    onClick = {
                        val result = onSave(currentSettings(), passwordValue)
                        if (result != null) {
                            error = result
                            message = null
                        } else {
                            error = null
                            message = null
                            val syncError = onSync(SyncForce.NONE)
                            if (syncError != null) error = syncError
                        }
                    },
                    enabled = !syncing,
                ) { Text("立即同步") }
            }
        }
    }
}
