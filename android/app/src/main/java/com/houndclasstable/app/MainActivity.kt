package com.houndclasstable.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.houndclasstable.core.ScheduleFileStore
import com.houndclasstable.core.ScheduleSyncService
import com.houndclasstable.core.SyncException
import com.houndclasstable.core.SyncErrorKind
import com.houndclasstable.core.SyncForce
import com.houndclasstable.core.SyncSettings
import com.houndclasstable.core.SyncSettingsStore
import com.houndclasstable.core.defaultSchedulePath
import com.houndclasstable.core.defaultSyncSettingsPath
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {

    private lateinit var scheduleStore: ScheduleFileStore
    private lateinit var settingsStore: SyncSettingsStore
    private lateinit var secretStore: SecretStore

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        scheduleStore = ScheduleFileStore(defaultSchedulePath(filesDir.toPath()))
        settingsStore = SyncSettingsStore(defaultSyncSettingsPath(scheduleStore.path))
        secretStore = SecretStore(this)
        ensureSample()

        val initialSettings = runCatching { settingsStore.load() }.getOrDefault(SyncSettings())
        val initialPassword =
            secretStore.password(initialSettings.server, initialSettings.username) ?: ""

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    ScheduleSyncScreen(
                        initialScheduleName = loadScheduleName(),
                        initialSettings = initialSettings,
                        initialPassword = initialPassword,
                        scheduleStore = scheduleStore,
                        settingsStore = settingsStore,
                        secretStore = secretStore,
                    )
                }
            }
        }
    }

    /// 首次启动把 assets 中的示例课表复制到应用私有目录。
    private fun ensureSample() {
        if (java.nio.file.Files.exists(scheduleStore.path)) return
        val text = assets.open("schedule.jsonc").bufferedReader(Charsets.UTF_8).use { it.readText() }
        scheduleStore.save(text)
    }

    private fun loadScheduleName(): String =
        runCatching { scheduleStore.load()?.schedule?.meta?.name }
            .getOrNull()
            ?: "（课表加载失败）"
}

@Composable
private fun ScheduleSyncScreen(
    initialScheduleName: String,
    initialSettings: SyncSettings,
    initialPassword: String,
    scheduleStore: ScheduleFileStore,
    settingsStore: SyncSettingsStore,
    secretStore: SecretStore,
) {
    var scheduleName by remember { mutableStateOf(initialScheduleName) }
    var settings by remember { mutableStateOf(initialSettings) }
    var password by remember { mutableStateOf(initialPassword) }
    var status by remember { mutableStateOf("未同步") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var conflict by remember { mutableStateOf(false) }
    var showSettings by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    fun reloadName() {
        scheduleName = runCatching { scheduleStore.load()?.schedule?.meta?.name }
            .getOrNull() ?: "（课表加载失败）"
    }

    fun startSync(force: SyncForce) {
        if (busy) return
        busy = true
        error = null
        status = "同步中…"
        val snapshot = settings
        val passwordSnapshot = password
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    secretStore.setPassword(snapshot.server, snapshot.username, passwordSnapshot)
                    val disk = runCatching { settingsStore.load() }.getOrNull()
                    settingsStore.save(mergedSettings(snapshot, disk))
                    ScheduleSyncService(
                        scheduleStore = scheduleStore,
                        settingsStore = settingsStore,
                        passwordProvider = { passwordSnapshot },
                    ).sync(force)
                }
            }
            busy = false
            result.onSuccess { syncResult ->
                conflict = false
                settings = runCatching { settingsStore.load() }.getOrDefault(settings)
                status = when (syncResult.outcome) {
                    com.houndclasstable.core.SyncResult.Outcome.NOOP -> "已是最新"
                    com.houndclasstable.core.SyncResult.Outcome.UPLOADED -> "已上传"
                    com.houndclasstable.core.SyncResult.Outcome.DOWNLOADED -> {
                        reloadName()
                        "已下载远端课表"
                    }
                }
            }.onFailure { throwable ->
                if (throwable is SyncException && throwable.kind == SyncErrorKind.CONFLICT) {
                    conflict = true
                    status = "本地与远端都已修改"
                } else {
                    error = throwable.message ?: "同步失败"
                    status = "同步失败"
                }
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text = scheduleName, style = MaterialTheme.typography.headlineMedium)
        Text(
            text = status,
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.padding(top = 8.dp),
        )
        error?.let {
            Text(
                text = it,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
        Row(
            modifier = Modifier.padding(top = 20.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Button(onClick = { startSync(SyncForce.NONE) }, enabled = !busy) {
                Text("立即同步")
            }
            OutlinedButton(onClick = { showSettings = true }, enabled = !busy) {
                Text("同步设置")
            }
        }
    }

    if (showSettings) {
        SyncSettingsDialog(
            settings = settings,
            password = password,
            onSettingsChange = { settings = it },
            onPasswordChange = { password = it },
            onDismiss = { showSettings = false },
            onSave = {
                secretStore.setPassword(settings.server, settings.username, password)
                val disk = runCatching { settingsStore.load() }.getOrNull()
                val merged = mergedSettings(settings, disk)
                runCatching { settingsStore.save(merged) }
                    .onFailure { error = it.message }
                settings = merged
                showSettings = false
            },
        )
    }

    if (conflict) {
        AlertDialog(
            onDismissRequest = { conflict = false },
            title = { Text("同步冲突") },
            text = { Text("本地与远端都相对上次同步发生了修改。选择保留哪一边。") },
            confirmButton = {
                TextButton(onClick = {
                    conflict = false
                    startSync(SyncForce.UPLOAD)
                }) { Text("上传本地") }
            },
            dismissButton = {
                TextButton(onClick = {
                    conflict = false
                    startSync(SyncForce.DOWNLOAD)
                }) { Text("下载远端") }
            },
        )
    }
}

@Composable
private fun SyncSettingsDialog(
    settings: SyncSettings,
    password: String,
    onSettingsChange: (SyncSettings) -> Unit,
    onPasswordChange: (String) -> Unit,
    onDismiss: () -> Unit,
    onSave: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("WebDAV 同步") },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                OutlinedTextField(
                    value = settings.server,
                    onValueChange = { onSettingsChange(settings.copy(server = it)) },
                    label = { Text("服务器") },
                    placeholder = { Text("https://example.com/dav") },
                    singleLine = true,
                )
                OutlinedTextField(
                    value = settings.username,
                    onValueChange = { onSettingsChange(settings.copy(username = it)) },
                    label = { Text("用户名") },
                    singleLine = true,
                )
                OutlinedTextField(
                    value = password,
                    onValueChange = onPasswordChange,
                    label = { Text("密码") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                )
                OutlinedTextField(
                    value = settings.remotePath,
                    onValueChange = { onSettingsChange(settings.copy(remotePath = it)) },
                    label = { Text("远端路径") },
                    singleLine = true,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(
                        checked = settings.autoSync,
                        onCheckedChange = {
                            onSettingsChange(settings.copy(autoSync = it))
                        },
                    )
                    Text("保存后自动同步")
                }
            }
        },
        confirmButton = { TextButton(onClick = onSave) { Text("保存") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

/// 配置未变时保留磁盘上的同步基线；服务器或远端路径变化后旧基线失效。
private fun mergedSettings(value: SyncSettings, disk: SyncSettings?): SyncSettings {
    if (disk == null) return value.copy(lastSyncedHash = null)
    val sameRemote = disk.server == value.server
        && disk.username == value.username
        && disk.remotePath == value.remotePath
    return if (sameRemote) {
        value.copy(lastSyncedHash = value.lastSyncedHash ?: disk.lastSyncedHash)
    } else {
        value.copy(lastSyncedHash = null)
    }
}
