package com.houndclasstable.app

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.houndclasstable.core.DayLayoutRule
import com.houndclasstable.core.Evaluation
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.ScheduleEditor
import com.houndclasstable.core.ScheduleFileStore
import com.houndclasstable.core.ScheduleSyncService
import com.houndclasstable.core.Subject
import com.houndclasstable.core.SyncErrorKind
import com.houndclasstable.core.SyncException
import com.houndclasstable.core.SyncForce
import com.houndclasstable.core.SyncResult
import com.houndclasstable.core.SyncSettings
import com.houndclasstable.core.SyncSettingsStore
import com.houndclasstable.core.TimeLayout
import com.houndclasstable.core.currentAndNext
import com.houndclasstable.core.defaultSchedulePath
import com.houndclasstable.core.defaultSyncSettingsPath
import com.houndclasstable.core.parseWeeks
import com.houndclasstable.core.serializeSchedule
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.OffsetDateTime

data class ScheduleUiState(
    val schedule: Schedule? = null,
    val evaluation: Evaluation? = null,
    val displayWeek: Int = 1,
    val followsCurrentWeek: Boolean = true,
    val maxWeek: Int = 1,
    val todayKey: String = "mon",
    /** 当前时刻的分钟数，独立于 evaluation 变化，用于驱动“还剩 N 分钟”刷新。 */
    val nowMinute: Int = 0,
    val isDirty: Boolean = false,
    val saving: Boolean = false,
    val loadError: String? = null,
    val saveError: String? = null,
    val pendingSaveConflict: Boolean = false,
    val syncSettings: SyncSettings = SyncSettings(),
    val syncPassword: String = "",
    val syncing: Boolean = false,
    val syncStatus: String? = null,
    val syncError: String? = null,
    val syncConflict: Boolean = false,
) {
    val currentWeek: Int get() = evaluation?.week ?: displayWeek
}

/**
 * Android 端的课表状态与编辑入口。
 * 文件读写、同步都在后台线程；每次编辑先构造新的不可变 Schedule，校验通过才落地。
 */
class ScheduleViewModel(application: Application) : AndroidViewModel(application) {

    private val filesDir = application.filesDir.toPath()
    val scheduleStore = ScheduleFileStore(defaultSchedulePath(filesDir))
    val settingsStore = SyncSettingsStore(defaultSyncSettingsPath(scheduleStore.path))
    private val secretStore = SecretStore(application)

    private val _state = MutableStateFlow(ScheduleUiState())
    val state: StateFlow<ScheduleUiState> = _state.asStateFlow()

    private var loadedText: String? = null
    private var saveInFlight = false

    init {
        ensureSample()
        loadFromDisk(force = true)
        loadSyncSettings()
        viewModelScope.launch {
            while (isActive) {
                delay(30_000)
                refreshNow()
            }
        }
    }

    // MARK: - 加载与时间

    private fun ensureSample() {
        if (java.nio.file.Files.exists(scheduleStore.path)) return
        var text = getApplication<Application>().assets
            .open("schedule.jsonc")
            .bufferedReader(Charsets.UTF_8)
            .use { it.readText() }
        // 示例课表以 2025 秋为锚点；首次启动时对齐到当前周的周一，
        // 避免新安装用户看到一个没有课程的空周。
        val today = LocalDate.now()
        val currentMonday = today.minusDays((today.dayOfWeek.value - 1).toLong())
        text = text.replaceFirst(
            Regex("\"semesterStart\"\\s*:\\s*\"[^\"]*\""),
            "\"semesterStart\": \"$currentMonday\"",
        )
        scheduleStore.save(text)
    }

    /** 回到前台时调用；有未保存修改时不覆盖内存。 */
    fun reloadIfClean() {
        if (_state.value.isDirty) return
        loadFromDisk(force = false)
        loadSyncSettings()
    }

    fun reload() {
        loadFromDisk(force = true)
    }

    private fun loadFromDisk(force: Boolean) {
        try {
            val text = scheduleStore.readText()
            if (text == null) {
                _state.update { it.copy(loadError = "课表文件不存在") }
                return
            }
            if (!force && text == loadedText) {
                refreshNow()
                return
            }
            val schedule = Schedule.parse(text)
            loadedText = text
            val nowTime = OffsetDateTime.now()
            val now = currentAndNext(schedule, nowTime)
            val maxWeek = computeMaxWeek(schedule, now.week)
            _state.update {
                it.copy(
                    schedule = schedule,
                    evaluation = now,
                    displayWeek = now.week.coerceIn(1, maxWeek),
                    followsCurrentWeek = true,
                    maxWeek = maxWeek,
                    todayKey = todayKey(),
                    nowMinute = nowTime.hour * 60 + nowTime.minute,
                    isDirty = false,
                    loadError = null,
                    saveError = null,
                )
            }
        } catch (error: Exception) {
            _state.update { it.copy(loadError = error.message ?: "无法加载课表") }
        }
    }

    private fun refreshNow() {
        val schedule = _state.value.schedule ?: return
        val nowTime = OffsetDateTime.now()
        val now = currentAndNext(schedule, nowTime)
        val maxWeek = computeMaxWeek(schedule, now.week)
        _state.update {
            val week = if (it.followsCurrentWeek) {
                now.week
            } else {
                it.displayWeek.coerceIn(1, maxWeek)
            }
            it.copy(
                evaluation = now,
                displayWeek = week,
                maxWeek = maxWeek,
                todayKey = todayKey(),
                nowMinute = nowTime.hour * 60 + nowTime.minute,
            )
        }
    }

    private fun computeMaxWeek(schedule: Schedule, currentWeek: Int): Int {
        var maximum = maxOf(1, currentWeek)
        for (cells in schedule.grid.values) {
            for (rules in cells.values) {
                for (rule in rules) {
                    for (range in parseWeeks(rule.weeks)) {
                        maximum = maxOf(maximum, range.last)
                    }
                }
            }
        }
        return maximum
    }

    fun selectWeek(week: Int) {
        _state.update {
            val target = week.coerceIn(1, it.maxWeek)
            it.copy(
                displayWeek = target,
                followsCurrentWeek = target == it.currentWeek,
            )
        }
    }

    fun goToPreviousWeek() = selectWeek(_state.value.displayWeek - 1)

    fun goToNextWeek() = selectWeek(_state.value.displayWeek + 1)

    fun backToCurrentWeek() {
        _state.update {
            it.copy(displayWeek = it.currentWeek, followsCurrentWeek = true)
        }
    }

    // MARK: - 保存

    fun save() {
        val schedule = _state.value.schedule ?: return
        if (saveInFlight) return
        saveInFlight = true
        _state.update { it.copy(saving = true, saveError = null) }
        val text = serializeSchedule(schedule)
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val disk = scheduleStore.readText()
                    if (disk != loadedText) {
                        SaveOutcome.Conflict
                    } else {
                        scheduleStore.save(text)
                        SaveOutcome.Saved
                    }
                }
            }
            saveInFlight = false
            result.onSuccess { outcome ->
                when (outcome) {
                    SaveOutcome.Conflict -> _state.update {
                        it.copy(saving = false, pendingSaveConflict = true)
                    }
                    SaveOutcome.Saved -> {
                        loadedText = text
                        _state.update {
                            it.copy(
                                saving = false,
                                isDirty = false,
                                pendingSaveConflict = false,
                                saveError = null,
                            )
                        }
                        autoSyncAfterSave()
                    }
                }
            }.onFailure { error ->
                _state.update {
                    it.copy(saving = false, saveError = error.message ?: "保存失败")
                }
            }
        }
    }

    fun forceSave() {
        val schedule = _state.value.schedule ?: return
        val text = serializeSchedule(schedule)
        _state.update { it.copy(saving = true, pendingSaveConflict = false) }
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { scheduleStore.save(text) }
            }
            result.onSuccess {
                loadedText = text
                _state.update {
                    it.copy(saving = false, isDirty = false, saveError = null)
                }
                autoSyncAfterSave()
            }.onFailure { error ->
                _state.update {
                    it.copy(saving = false, saveError = error.message ?: "保存失败")
                }
            }
        }
    }

    fun cancelSaveConflict() {
        _state.update { it.copy(pendingSaveConflict = false) }
    }

    fun clearSaveError() {
        _state.update { it.copy(saveError = null) }
    }

    private enum class SaveOutcome { Saved, Conflict }

    // MARK: - 编辑

    private fun edit(block: (ScheduleEditor) -> Unit): String? {
        val current = _state.value.schedule ?: return "课表尚未加载"
        return try {
            val editor = ScheduleEditor(current)
            block(editor)
            _state.update {
                it.copy(schedule = editor.schedule, isDirty = true, saveError = null)
            }
            refreshNow()
            null
        } catch (error: Exception) {
            error.message ?: "修改失败"
        }
    }

    fun setRules(dayKey: String, slotId: String,
                 rules: List<com.houndclasstable.core.Rule>): String? =
        edit { it.setRules(dayKey, slotId, rules) }

    fun upsertSubject(id: String, subject: Subject): String? =
        edit { it.upsertSubject(id, subject) }

    fun deleteSubject(id: String): String? =
        edit { it.deleteSubject(id) }

    fun replaceTimeLayouts(layouts: Map<String, TimeLayout>,
                           defaultLayoutId: String): String? =
        edit { it.replaceTimeLayouts(layouts, defaultLayoutId) }

    fun replaceDayLayouts(dayKey: String, rules: List<DayLayoutRule>): String? =
        edit { it.replaceDayLayouts(dayKey, rules) }

    // MARK: - 同步

    fun loadSyncSettings() {
        val settings = runCatching { settingsStore.load() }.getOrDefault(SyncSettings())
        val password = secretStore.password(settings.server, settings.username) ?: ""
        _state.update { it.copy(syncSettings = settings, syncPassword = password) }
    }

    fun saveSyncSettings(settings: SyncSettings, password: String): String? {
        return try {
            val disk = runCatching { settingsStore.load() }.getOrNull()
            val sameRemote = disk != null
                && disk.server == settings.server
                && disk.username == settings.username
                && disk.remotePath == settings.remotePath
            val merged = if (sameRemote) {
                settings.copy(lastSyncedHash = settings.lastSyncedHash ?: disk?.lastSyncedHash)
            } else {
                settings.copy(lastSyncedHash = null)
            }
            secretStore.setPassword(settings.server, settings.username, password)
            settingsStore.save(merged)
            _state.update { it.copy(syncSettings = merged, syncPassword = password) }
            null
        } catch (error: Exception) {
            error.message ?: "保存同步设置失败"
        }
    }

    fun syncNow(force: SyncForce = SyncForce.NONE): String? {
        val snapshot = _state.value
        if (snapshot.syncing) return "同步正在进行中"
        if (snapshot.isDirty) {
            val message = "有未保存的修改，请先保存课表"
            _state.update { it.copy(syncError = message) }
            return message
        }
        if (!snapshot.syncSettings.isConfigured) {
            val message = "尚未配置 WebDAV 同步"
            _state.update { it.copy(syncError = message) }
            return message
        }
        if (snapshot.syncPassword.isEmpty()) {
            val message = "缺少 WebDAV 密码"
            _state.update { it.copy(syncError = message) }
            return message
        }

        _state.update {
            it.copy(syncing = true, syncError = null, syncConflict = false,
                syncStatus = "同步中…")
        }
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    ScheduleSyncService(
                        scheduleStore = scheduleStore,
                        settingsStore = settingsStore,
                        passwordProvider = { snapshot.syncPassword },
                    ).sync(force)
                }
            }
            result.onSuccess { syncResult ->
                if (syncResult.outcome == SyncResult.Outcome.DOWNLOADED) {
                    loadFromDisk(force = true)
                }
                _state.update {
                    it.copy(
                        syncing = false,
                        syncConflict = false,
                        syncStatus = when (syncResult.outcome) {
                            SyncResult.Outcome.NOOP -> "已是最新"
                            SyncResult.Outcome.UPLOADED -> "已上传"
                            SyncResult.Outcome.DOWNLOADED -> "已下载远端课表"
                        },
                    )
                }
            }.onFailure { error ->
                android.util.Log.e("HoundSync", "sync failed", error)
                if (error is SyncException && error.kind == SyncErrorKind.CONFLICT) {
                    _state.update {
                        it.copy(syncing = false, syncConflict = true,
                            syncStatus = "本地与远端都已修改")
                    }
                } else {
                    _state.update {
                        it.copy(syncing = false, syncError = error.message ?: "同步失败",
                            syncStatus = "同步失败")
                    }
                }
            }
        }
        return null
    }

    fun resolveSyncConflict(uploadLocal: Boolean) {
        _state.update { it.copy(syncConflict = false) }
        syncNow(if (uploadLocal) SyncForce.UPLOAD else SyncForce.DOWNLOAD)
    }

    fun clearSyncConflict() {
        _state.update { it.copy(syncConflict = false) }
    }

    private fun autoSyncAfterSave() {
        val snapshot = _state.value
        if (!snapshot.syncSettings.autoSync || !snapshot.syncSettings.isConfigured) return
        if (snapshot.syncPassword.isEmpty()) return
        syncNow()
    }

    fun clearSyncError() {
        _state.update { it.copy(syncError = null) }
    }

    private fun todayKey(): String {
        val keys = arrayOf("mon", "tue", "wed", "thu", "fri", "sat", "sun")
        return keys[LocalDate.now().dayOfWeek.value - 1]
    }
}
