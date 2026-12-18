package com.houndclasstable.app

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.houndclasstable.core.Evaluation
import com.houndclasstable.core.Rule
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.ScheduleLibraryEntry
import com.houndclasstable.core.blockSlots
import kotlinx.coroutines.flow.distinctUntilChanged

private data class CellTarget(val dayKey: String, val slotId: String)

private sealed interface PendingScheduleAction {
    data class Switch(val entry: ScheduleLibraryEntry) : PendingScheduleAction
    data class Import(val fileName: String, val text: String) : PendingScheduleAction
    data class Delete(
        val entry: ScheduleLibraryEntry,
        val deleteCloud: Boolean,
    ) : PendingScheduleAction
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimetableScreen(viewModel: ScheduleViewModel) {
    val state by viewModel.state.collectAsState()
    val snackbar = remember { SnackbarHostState() }
    val lifecycleOwner = LocalLifecycleOwner.current
    val configuration = LocalConfiguration.current
    val isLandscape = configuration.screenWidthDp > configuration.screenHeightDp
    val isWide = configuration.screenWidthDp >= 840
    val isDense = isLandscape && !isWide

    var menuOpen by remember { mutableStateOf(false) }
    var cellTarget by remember { mutableStateOf<CellTarget?>(null) }
    var dayLayoutKey by remember { mutableStateOf<String?>(null) }
    var showSubjects by remember { mutableStateOf(false) }
    var showTimeLayouts by remember { mutableStateOf(false) }
    var showSync by remember { mutableStateOf(false) }
    var showSchedules by remember { mutableStateOf(false) }
    var pendingScheduleAction by remember { mutableStateOf<PendingScheduleAction?>(null) }
    var pendingDeleteSchedule by remember { mutableStateOf<ScheduleLibraryEntry?>(null) }
    var pendingRenameSchedule by remember { mutableStateOf<ScheduleLibraryEntry?>(null) }
    var renameText by remember { mutableStateOf("") }
    var scheduleError by remember { mutableStateOf<String?>(null) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var confirmReload by remember { mutableStateOf(false) }
    var isEditing by rememberSaveable { mutableStateOf(false) }
    var detailTarget by remember { mutableStateOf<CellTarget?>(null) }
    var dayDetailKey by remember { mutableStateOf<String?>(null) }
    var exitDialog by remember { mutableStateOf(false) }
    var pendingExitAfterSave by remember { mutableStateOf(false) }

    // 阔屏两栏：右栏选中项与未应用的草稿。
    var selectedCell by remember { mutableStateOf<CellTarget?>(null) }
    var paneEditing by remember { mutableStateOf(false) }
    var paneDirty by remember { mutableStateOf(false) }
    var pendingCellChange by remember { mutableStateOf<CellTarget?>(null) }
    var discardPaneDialog by remember { mutableStateOf(false) }

    val draftBlocking = isWide && paneDirty

    fun requestExitEdit() {
        when {
            draftBlocking -> discardPaneDialog = true
            !state.isDirty -> isEditing = false
            else -> exitDialog = true
        }
    }

    fun selectCell(target: CellTarget) {
        if (isWide && paneDirty && target != selectedCell) {
            pendingCellChange = target
        } else {
            selectedCell = target
            if (isEditing) paneEditing = true
        }
    }

    fun applyScheduleAction(action: PendingScheduleAction, discardChanges: Boolean) {
        if (action is PendingScheduleAction.Delete) {
            viewModel.deleteSchedule(action.entry.id, action.deleteCloud, discardChanges) { error ->
                if (error != null) scheduleError = error
            }
            return
        }
        val error = when (action) {
            is PendingScheduleAction.Switch ->
                viewModel.switchSchedule(action.entry.id, discardChanges)
            is PendingScheduleAction.Import ->
                viewModel.importSchedule(action.fileName, action.text, discardChanges)
            is PendingScheduleAction.Delete -> null
        }
        if (error != null) {
            scheduleError = error
        } else {
            showSchedules = false
        }
    }

    fun requestScheduleSwitch(entry: ScheduleLibraryEntry) {
        val action = PendingScheduleAction.Switch(entry)
        if (state.isDirty) pendingScheduleAction = action else applyScheduleAction(action, false)
    }

    fun requestScheduleImport(fileName: String, text: String) {
        val action = PendingScheduleAction.Import(fileName, text)
        if (state.isDirty) pendingScheduleAction = action else applyScheduleAction(action, false)
    }

    fun requestDeleteSchedule(entry: ScheduleLibraryEntry) {
        pendingDeleteSchedule = entry
    }

    val hasOverlay = cellTarget != null || dayLayoutKey != null ||
        detailTarget != null || dayDetailKey != null ||
        showSubjects || showTimeLayouts || showSync || showSchedules ||
        pendingScheduleAction != null || pendingDeleteSchedule != null ||
        pendingRenameSchedule != null || scheduleError != null ||
        confirmDiscard || confirmReload ||
        exitDialog || pendingCellChange != null || discardPaneDialog ||
        state.pendingSaveConflict || state.syncConflict
    BackHandler(enabled = isEditing && !hasOverlay) {
        if (isWide && paneEditing) {
            if (paneDirty) discardPaneDialog = true else paneEditing = false
        } else {
            requestExitEdit()
        }
    }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) viewModel.reloadIfClean()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    // 离开编辑模式时收起右栏编辑器，避免残留草稿。
    LaunchedEffect(isEditing) {
        if (!isEditing) {
            paneEditing = false
            paneDirty = false
        }
    }

    LaunchedEffect(state.saveError) {
        val message = state.saveError ?: return@LaunchedEffect
        snackbar.showSnackbar(message)
        viewModel.clearSaveError()
    }
    LaunchedEffect(state.syncError) {
        val message = state.syncError ?: return@LaunchedEffect
        snackbar.showSnackbar(message)
    }
    LaunchedEffect(state.syncStatus) {
        val status = state.syncStatus ?: return@LaunchedEffect
        if (status in setOf("已是最新", "已上传", "已下载远端课表")) {
            snackbar.showSnackbar(status)
        }
    }
    LaunchedEffect(state.isDirty, state.saving, state.pendingSaveConflict,
        state.saveError, pendingExitAfterSave) {
        if (!pendingExitAfterSave) return@LaunchedEffect
        if (state.saving) return@LaunchedEffect
        when {
            !state.isDirty -> {
                pendingExitAfterSave = false
                isEditing = false
            }
            state.pendingSaveConflict || state.saveError != null -> {
                pendingExitAfterSave = false
            }
        }
    }

    val colors = paperColors()
    Scaffold(
        contentWindowInsets = WindowInsets.safeDrawing,
        containerColor = colors.canvas,
        topBar = {
            Column {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.canvas),
                    title = {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                state.schedule?.meta?.name ?: "HoundClassTable",
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = if (isLandscape && isEditing) {
                                    Modifier.weight(1f, fill = false)
                                } else {
                                    Modifier
                                },
                            )
                            if (isLandscape && isEditing) {
                                Spacer(Modifier.width(6.dp))
                                val accent = if (state.isDirty) {
                                    MaterialTheme.colorScheme.error
                                } else {
                                    MaterialTheme.colorScheme.primary
                                }
                                Surface(
                                    color = accent.copy(alpha = 0.12f),
                                    shape = RoundedCornerShape(4.dp),
                                ) {
                                    Text(
                                        if (state.isDirty) "编辑中 · 未保存" else "编辑中",
                                        fontSize = 9.sp,
                                        color = accent,
                                        maxLines = 1,
                                        modifier = Modifier.padding(
                                            horizontal = 4.dp,
                                            vertical = 1.dp,
                                        ),
                                    )
                                }
                            }
                        }
                    },
                    actions = {
                        if (isLandscape) {
                            WeekStepper(state, viewModel, enabled = !draftBlocking)
                            Spacer(Modifier.width(2.dp))
                        }
                        if (isEditing) {
                            TextButton(
                                onClick = { confirmDiscard = true },
                                enabled = state.isDirty && !state.saving,
                            ) { Text("放弃") }
                            TextButton(
                                onClick = { viewModel.save() },
                                enabled = state.isDirty && !state.saving,
                            ) { Text("保存") }
                            TextButton(onClick = { requestExitEdit() }) { Text("完成") }
                        } else {
                            TextButton(onClick = {
                                isEditing = true
                                if (isWide) paneEditing = selectedCell != null
                            }) { Text("编辑") }
                        }
                        Box {
                            TextButton(onClick = { menuOpen = true }) { Text("更多") }
                            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                if (isLandscape && state.displayWeek != state.currentWeek) {
                                    DropdownMenuItem(
                                        text = { Text("回到本周") },
                                        enabled = !draftBlocking,
                                        onClick = {
                                            menuOpen = false
                                            viewModel.backToCurrentWeek()
                                        },
                                    )
                                }
                                if (isEditing) {
                                    DropdownMenuItem(text = { Text("科目") }, onClick = {
                                        menuOpen = false; showSubjects = true
                                    })
                                    DropdownMenuItem(text = { Text("时间表") }, onClick = {
                                        menuOpen = false; showTimeLayouts = true
                                    })
                                }
                                DropdownMenuItem(text = { Text("课表…") }, onClick = {
                                    menuOpen = false; showSchedules = true
                                })
                                DropdownMenuItem(text = { Text("立即同步") }, onClick = {
                                    menuOpen = false; viewModel.syncNow()
                                })
                                DropdownMenuItem(text = { Text("同步设置") }, onClick = {
                                    menuOpen = false; viewModel.loadSyncSettings(); showSync = true
                                })
                                DropdownMenuItem(text = { Text("重新加载") }, onClick = {
                                    menuOpen = false
                                    if (state.isDirty) confirmReload = true else viewModel.reload()
                                })
                            }
                        }
                    },
                    // 横屏时把顶部状态栏和侧边挖孔都算进来，标题不会被摄像头挡住。
                    windowInsets = WindowInsets.statusBars
                        .union(WindowInsets.displayCutout)
                        .only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal),
                )
                if (!isLandscape) {
                    WeekNavigator(state, viewModel, enabled = !draftBlocking)
                    if (isEditing) {
                        Surface(color = MaterialTheme.colorScheme.primary.copy(alpha = 0.08f)) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                val dirty = state.isDirty
                                Box(
                                    Modifier
                                        .size(6.dp)
                                        .background(
                                            if (dirty) MaterialTheme.colorScheme.error
                                            else MaterialTheme.colorScheme.primary,
                                            CircleShape,
                                        ),
                                )
                                Spacer(Modifier.width(6.dp))
                                Text(
                                    if (dirty) "编辑模式 · 有未保存修改"
                                    else "编辑模式 · 点击格子修改课表",
                                    fontSize = 11.sp,
                                    color = if (dirty) MaterialTheme.colorScheme.error
                                    else MaterialTheme.colorScheme.primary,
                                )
                            }
                        }
                    }
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .padding(
                    horizontal = if (isLandscape) 8.dp else 12.dp,
                    vertical = if (isLandscape) 4.dp else 8.dp,
                )
                .fillMaxSize(),
        ) {
            val schedule = state.schedule
            if (schedule == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(state.loadError ?: "课表加载中…")
                        Spacer(Modifier.padding(4.dp))
                        TextButton(onClick = viewModel::reload) { Text("重新加载") }
                    }
                }
            } else {
                if (state.loadError != null) {
                    Text(state.loadError!!, color = MaterialTheme.colorScheme.error,
                        fontSize = 12.sp, modifier = Modifier.padding(bottom = 6.dp))
                }
                Row(Modifier.fillMaxSize()) {
                    Column(Modifier.weight(1f).fillMaxHeight()) {
                        NowBanner(
                            schedule,
                            state.evaluation,
                            dayKey = state.todayKey,
                            compact = isLandscape,
                            nowMinute = state.nowMinute,
                        )
                        Spacer(Modifier.height(if (isLandscape) 4.dp else 6.dp))
                        WeekPagerContent(
                            state = state,
                            viewModel = viewModel,
                            dense = isDense,
                            userScrollEnabled = !draftBlocking,
                            onCellClick = { dayKey, slotId ->
                                val target = CellTarget(dayKey, slotId)
                                when {
                                    isWide -> selectCell(target)
                                    isEditing -> cellTarget = target
                                    else -> detailTarget = target
                                }
                            },
                            onHeaderClick = {
                                if (isEditing) dayLayoutKey = it else dayDetailKey = it
                            },
                            modifier = Modifier
                                .fillMaxWidth()
                                .weight(1f),
                        )
                    }
                    if (isWide) {
                        VerticalDivider(
                            color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f),
                        )
                        CourseSidePane(
                            schedule = schedule,
                            week = state.displayWeek,
                            selected = selectedCell,
                            isEditing = isEditing,
                            paneEditing = paneEditing,
                            onStartEdit = { paneEditing = true },
                            onCancelEdit = { paneEditing = false },
                            onApplied = { paneEditing = false },
                            onDirtyChange = { paneDirty = it },
                            onApplyRules = { target, rules ->
                                viewModel.setRules(target.dayKey, target.slotId, rules)
                            },
                            modifier = Modifier
                                .width(320.dp)
                                .fillMaxHeight(),
                        )
                    }
                }
            }
        }
    }

    detailTarget?.let { target ->
        state.schedule?.let { schedule ->
            CourseDetailSheet(
                schedule = schedule,
                dayKey = target.dayKey,
                slotId = target.slotId,
                week = state.displayWeek,
                onDismiss = { detailTarget = null },
                onEdit = {
                    detailTarget = null
                    isEditing = true
                    cellTarget = target
                },
            )
        }
    }

    dayDetailKey?.let { dayKey ->
        state.schedule?.let { schedule ->
            DayLayoutDetailSheet(
                schedule = schedule,
                dayKey = dayKey,
                week = state.displayWeek,
                onDismiss = { dayDetailKey = null },
                onEdit = {
                    dayDetailKey = null
                    isEditing = true
                    dayLayoutKey = dayKey
                },
            )
        }
    }

    cellTarget?.let { target ->
        val schedule = state.schedule
        if (schedule != null) {
            CellEditorSheet(
                schedule = schedule,
                dayKey = target.dayKey,
                slotId = target.slotId,
                week = state.displayWeek,
                onDismiss = { cellTarget = null },
                onApply = { rules ->
                    viewModel.setRules(target.dayKey, target.slotId, rules)
                },
            )
        }
    }

    dayLayoutKey?.let { dayKey ->
        val schedule = state.schedule
        if (schedule != null) {
            DayLayoutEditorSheet(
                schedule = schedule,
                dayKey = dayKey,
                week = state.displayWeek,
                onDismiss = { dayLayoutKey = null },
                onApply = { rules -> viewModel.replaceDayLayouts(dayKey, rules) },
            )
        }
    }

    if (showSubjects) {
        state.schedule?.let { schedule ->
            SubjectManagerSheet(
                schedule = schedule,
                onDismiss = { showSubjects = false },
                onSave = { id, subject -> viewModel.upsertSubject(id, subject) },
                onDelete = { id -> viewModel.deleteSubject(id) },
            )
        }
    }

    if (showTimeLayouts) {
        state.schedule?.let { schedule ->
            TimeLayoutEditorSheet(
                schedule = schedule,
                onDismiss = { showTimeLayouts = false },
                onApply = { layouts, defaultId ->
                    viewModel.replaceTimeLayouts(layouts, defaultId)
                },
            )
        }
    }

    if (showSync) {
        SyncSettingsSheet(
            settings = state.syncSettings,
            password = state.syncPassword,
            syncing = state.syncing,
            status = state.syncStatus,
            syncError = state.syncError,
            scheduleName = state.schedule?.meta?.name ?: "",
            onDismiss = { showSync = false },
            onSave = viewModel::saveSyncSettings,
            onSync = { force -> viewModel.syncNow(force) },
        )
    }

    if (showSchedules) {
        ScheduleLibrarySheet(
            entries = state.schedules,
            activeId = state.activeScheduleId,
            onDismiss = { showSchedules = false },
            onSelect = ::requestScheduleSwitch,
            onCreate = {
                val error = viewModel.createBlankSchedule()
                if (error != null) scheduleError = error
            },
            onImport = ::requestScheduleImport,
            onDuplicate = { entry ->
                val error = viewModel.duplicateSchedule(entry.id)
                if (error != null) scheduleError = error
            },
            onRename = { entry ->
                pendingRenameSchedule = entry
                renameText = entry.name
            },
            onDelete = ::requestDeleteSchedule,
            textForExport = { entry -> viewModel.exportText(entry.id) },
            isCloudConfigured = { entry -> viewModel.hasCloudSync(entry.id) },
            onError = { scheduleError = it },
        )
    }

    pendingRenameSchedule?.let { entry ->
        AlertDialog(
            onDismissRequest = { pendingRenameSchedule = null },
            title = { Text("重命名课表") },
            text = {
                Column {
                    OutlinedTextField(
                        value = renameText,
                        onValueChange = { renameText = it },
                        label = { Text("课表名称") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val error = viewModel.renameSchedule(entry.id, renameText)
                    pendingRenameSchedule = null
                    if (error != null) scheduleError = error
                }) { Text("保存") }
            },
            dismissButton = {
                TextButton(onClick = { pendingRenameSchedule = null }) { Text("取消") }
            },
        )
    }

    pendingDeleteSchedule?.let { entry ->
        val cloudConfigured = viewModel.hasCloudSync(entry.id)
        val beginDelete: (Boolean) -> Unit = { deleteCloud ->
            pendingDeleteSchedule = null
            val action = PendingScheduleAction.Delete(entry, deleteCloud)
            if (state.isDirty && entry.id == state.activeScheduleId) {
                pendingScheduleAction = action
            } else {
                applyScheduleAction(action, discardChanges = false)
            }
        }
        AlertDialog(
            onDismissRequest = { pendingDeleteSchedule = null },
            title = { Text("删除课表") },
            text = {
                Text(
                    if (cloudConfigured) {
                        "确定删除「${entry.name}」吗？这份课表已配置 WebDAV 同步，可以同时删除云端文件。"
                    } else {
                        "确定删除「${entry.name}」吗？本地文件会被删除，且不可恢复。"
                    }
                )
            },
            confirmButton = {
                Row {
                    if (cloudConfigured) {
                        TextButton(onClick = { beginDelete(true) }) { Text("同时删除云端") }
                    }
                    TextButton(onClick = { beginDelete(false) }) {
                        Text(if (cloudConfigured) "仅删除本地" else "删除")
                    }
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingDeleteSchedule = null }) { Text("取消") }
            },
        )
    }

    pendingScheduleAction?.let { action ->
        AlertDialog(
            onDismissRequest = { pendingScheduleAction = null },
            title = {
                Text(if (action is PendingScheduleAction.Delete) "删除课表" else "切换课表")
            },
            text = { Text("当前课表有未保存的修改。继续操作前要保存吗？") },
            confirmButton = {
                TextButton(onClick = {
                    val target = action
                    pendingScheduleAction = null
                    viewModel.save {
                        applyScheduleAction(target, discardChanges = false)
                    }
                }) { Text("保存并继续") }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = {
                        pendingScheduleAction = null
                        applyScheduleAction(action, discardChanges = true)
                    }) { Text("丢弃修改") }
                    TextButton(onClick = { pendingScheduleAction = null }) { Text("取消") }
                }
            },
        )
    }

    if (confirmDiscard) {
        AlertDialog(
            onDismissRequest = { confirmDiscard = false },
            title = { Text("放弃修改") },
            text = { Text("将丢弃当前未保存的修改，恢复为磁盘上的课表。") },
            confirmButton = {
                TextButton(onClick = {
                    confirmDiscard = false
                    paneDirty = false
                    paneEditing = false
                    viewModel.reload()
                }) { Text("放弃修改") }
            },
            dismissButton = {
                TextButton(onClick = { confirmDiscard = false }) { Text("取消") }
            },
        )
    }

    scheduleError?.let { message ->
        AlertDialog(
            onDismissRequest = { scheduleError = null },
            title = { Text("课表操作失败") },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = { scheduleError = null }) { Text("好") }
            },
        )
    }

    pendingCellChange?.let { target ->
        AlertDialog(
            onDismissRequest = { pendingCellChange = null },
            title = { Text("未应用的修改") },
            text = { Text("切换格子会丢弃右栏中尚未应用的修改。") },
            confirmButton = {
                TextButton(onClick = {
                    pendingCellChange = null
                    paneDirty = false
                    selectedCell = target
                    paneEditing = true
                }) { Text("放弃修改") }
            },
            dismissButton = {
                TextButton(onClick = { pendingCellChange = null }) { Text("取消") }
            },
        )
    }

    if (discardPaneDialog) {
        AlertDialog(
            onDismissRequest = { discardPaneDialog = false },
            title = { Text("未应用的修改") },
            text = { Text("右栏有尚未应用的修改。退出编辑模式会丢弃这些修改。") },
            confirmButton = {
                TextButton(onClick = {
                    discardPaneDialog = false
                    paneDirty = false
                    paneEditing = false
                    if (state.isDirty) exitDialog = true else isEditing = false
                }) { Text("放弃并退出") }
            },
            dismissButton = {
                TextButton(onClick = { discardPaneDialog = false }) { Text("继续编辑") }
            },
        )
    }

    if (exitDialog) {
        AlertDialog(
            onDismissRequest = { exitDialog = false },
            title = { Text("退出编辑模式") },
            text = { Text("有未保存的修改。保存后退出，还是丢弃这些修改？") },
            confirmButton = {
                TextButton(onClick = {
                    exitDialog = false
                    pendingExitAfterSave = true
                    viewModel.save()
                }) { Text("保存并退出") }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = {
                        exitDialog = false
                        viewModel.reload()
                        isEditing = false
                    }) { Text("丢弃修改") }
                    TextButton(onClick = { exitDialog = false }) { Text("取消") }
                }
            },
        )
    }

    if (confirmReload) {
        AlertDialog(
            onDismissRequest = { confirmReload = false },
            title = { Text("重新加载课表") },
            text = { Text("当前有未保存的修改，重新加载会丢弃这些修改。") },
            confirmButton = {
                TextButton(onClick = {
                    confirmReload = false
                    viewModel.reload()
                }) { Text("丢弃并重新加载") }
            },
            dismissButton = {
                TextButton(onClick = { confirmReload = false }) { Text("取消") }
            },
        )
    }

    if (state.pendingSaveConflict) {
        AlertDialog(
            onDismissRequest = viewModel::cancelSaveConflict,
            title = { Text("文件已在磁盘上修改") },
            text = { Text("保存前检测到课表文件被其他程序修改。覆盖保存会丢弃磁盘上的改动；重新加载会丢弃当前修改。") },
            confirmButton = {
                TextButton(onClick = viewModel::forceSave) { Text("覆盖保存") }
            },
            dismissButton = {
                TextButton(onClick = viewModel::reload) { Text("重新加载") }
            },
        )
    }

    if (state.syncConflict) {
        AlertDialog(
            onDismissRequest = viewModel::clearSyncConflict,
            title = { Text("同步冲突") },
            text = { Text("本地与远端都相对上次同步发生了修改。选择保留哪一边。") },
            confirmButton = {
                TextButton(onClick = { viewModel.resolveSyncConflict(uploadLocal = true) }) {
                    Text("上传本地")
                }
            },
            dismissButton = {
                TextButton(onClick = { viewModel.resolveSyncConflict(uploadLocal = false) }) {
                    Text("下载远端")
                }
            },
        )
    }
}

/** 竖屏的居中周次导航。 */
@Composable
private fun WeekNavigator(
    state: ScheduleUiState,
    viewModel: ScheduleViewModel,
    enabled: Boolean,
) {
    // 周次导航固定在屏幕中线；右侧按钮和左侧同步状态不参与居中计算。
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 2.dp),
    ) {
        Row(
            modifier = Modifier.align(Alignment.Center),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(
                onClick = viewModel::goToPreviousWeek,
                enabled = enabled && state.displayWeek > 1,
            ) { Text("<") }
            Text(
                "第 ${state.displayWeek} 周",
                fontWeight = FontWeight.Bold,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                modifier = Modifier.width(88.dp),
            )
            TextButton(
                onClick = viewModel::goToNextWeek,
                enabled = enabled && state.displayWeek < state.maxWeek,
            ) { Text(">") }
        }
        if (state.displayWeek != state.currentWeek) {
            TextButton(
                onClick = viewModel::backToCurrentWeek,
                enabled = enabled,
                modifier = Modifier.align(Alignment.CenterEnd),
            ) { Text("回到本周") }
        }
    }
}

/** 横屏塞进顶栏的紧凑周次步进。 */
@Composable
private fun WeekStepper(
    state: ScheduleUiState,
    viewModel: ScheduleViewModel,
    enabled: Boolean,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        TextButton(
            onClick = viewModel::goToPreviousWeek,
            enabled = enabled && state.displayWeek > 1,
            contentPadding = PaddingValues(horizontal = 8.dp),
        ) { Text("<") }
        Text(
            "第 ${state.displayWeek} 周",
            fontSize = 14.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
        )
        TextButton(
            onClick = viewModel::goToNextWeek,
            enabled = enabled && state.displayWeek < state.maxWeek,
            contentPadding = PaddingValues(horizontal = 8.dp),
        ) { Text(">") }
    }
}

@Composable
private fun WeekPagerContent(
    state: ScheduleUiState,
    viewModel: ScheduleViewModel,
    dense: Boolean,
    userScrollEnabled: Boolean,
    onCellClick: (String, String) -> Unit,
    onHeaderClick: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val schedule = state.schedule ?: return
    val maxWeek by rememberUpdatedState(state.maxWeek.coerceAtLeast(1))
    val pagerState = rememberPagerState(
        initialPage = (state.displayWeek - 1).coerceIn(0, maxWeek - 1),
        pageCount = { maxWeek },
    )

    LaunchedEffect(state.displayWeek) {
        val target = (state.displayWeek - 1).coerceIn(0, pagerState.pageCount - 1)
        if (pagerState.currentPage != target) {
            pagerState.animateScrollToPage(target)
        }
    }

    LaunchedEffect(pagerState) {
        snapshotFlow { pagerState.settledPage }
            .distinctUntilChanged()
            .collect { page -> viewModel.selectWeek(page + 1) }
    }

    HorizontalPager(
        state = pagerState,
        modifier = modifier,
        beyondViewportPageCount = 1,
        userScrollEnabled = userScrollEnabled,
    ) { page ->
        TimetableGrid(
            schedule = schedule,
            week = page + 1,
            currentWeek = state.currentWeek,
            todayKey = state.todayKey,
            evaluation = state.evaluation,
            onCellClick = onCellClick,
            onHeaderClick = onHeaderClick,
            dense = dense,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

@Composable
private fun NowBanner(
    schedule: Schedule,
    evaluation: Evaluation?,
    dayKey: String,
    compact: Boolean,
    nowMinute: Int,
) {
    if (evaluation == null) return
    val colors = paperColors()
    val week = evaluation.week
    val blocks = remember(schedule, dayKey, week) {
        todayBlocks(schedule, dayKey, week, 0)
    }
    val current = evaluation.current
    val currentBreak = evaluation.currentBreak
    val next = evaluation.next
    val currentBlock = current?.let { entry -> blocks.firstOrNull { it.id == entry.blockStart } }
    val nextBlock = next?.let { entry -> blocks.firstOrNull { it.id == entry.blockStart } }
    val layout = com.houndclasstable.core.dayLayout(schedule, dayKey, week)
    val onSurfaceVariant = MaterialTheme.colorScheme.onSurfaceVariant
    val bodySize = if (compact) 11.sp else 12.sp
    val metaSize = if (compact) 9.sp else 10.sp
    val titleSize = if (compact) 10.sp else 11.sp
    val dotSize = if (compact) 7.dp else 8.dp
    val currentTint = parseSubjectColor(currentBlock?.subject?.color)
    val nextTint = parseSubjectColor(nextBlock?.subject?.color)

    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        color = colors.panel,
        border = BorderStroke(1.dp, colors.panelStroke),
        shadowElevation = 1.dp,
    ) {
        Column(
            modifier = Modifier.padding(
                horizontal = if (compact) 10.dp else 12.dp,
                vertical = if (compact) 6.dp else 8.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(if (compact) 4.dp else 6.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 6.dp),
            ) {
                when {
                    currentBlock != null -> {
                        Box(Modifier.size(dotSize).background(currentTint, CircleShape))
                        Text("正在上", fontSize = bodySize, fontWeight = FontWeight.Bold)
                        Text(
                            currentBlock.title,
                            fontSize = titleSize,
                            fontWeight = FontWeight.Bold,
                            color = onSurfaceVariant,
                        )
                        BannerDescription(
                            text = listOfNotNull(
                                currentBlock.subject?.name ?: currentBlock.entry.subject,
                                currentBlock.entry.location?.takeIf { it.isNotBlank() },
                            ).joinToString(" · "),
                            fontSize = bodySize,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            "还剩 ${formatDuration((currentBlock.endMinutes - nowMinute).coerceAtLeast(0))}",
                            fontSize = bodySize,
                            color = onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                    current != null -> {
                        val subject = schedule.subjects[current.subject]
                        Box(
                            Modifier.size(dotSize)
                                .background(parseSubjectColor(subject?.color), CircleShape),
                        )
                        Text("正在上", fontSize = bodySize, fontWeight = FontWeight.Bold)
                        BannerDescription(
                            text = listOfNotNull(
                                current.slotName,
                                subject?.name ?: current.subject,
                                current.location?.takeIf { it.isNotBlank() },
                            ).joinToString(" · "),
                            fontSize = bodySize,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    currentBreak != null -> {
                        Box(
                            Modifier.size(dotSize)
                                .background(MaterialTheme.colorScheme.outline, CircleShape),
                        )
                        Text(currentBreak.name, fontSize = bodySize, fontWeight = FontWeight.Bold)
                        BannerDescription(
                            text = "${currentBreak.start}–${currentBreak.end}",
                            fontSize = bodySize,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            "还有 ${formatDuration((minutesOfDay(currentBreak.end) - nowMinute).coerceAtLeast(0))}",
                            fontSize = bodySize,
                            color = onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                    nextBlock != null -> {
                        Box(Modifier.size(dotSize).background(nextTint, CircleShape))
                        Text("下一节", fontSize = bodySize, fontWeight = FontWeight.Bold)
                        Text(
                            nextBlock.title,
                            fontSize = titleSize,
                            fontWeight = FontWeight.Bold,
                            color = onSurfaceVariant,
                        )
                        BannerDescription(
                            text = listOfNotNull(
                                nextBlock.subject?.name ?: nextBlock.entry.subject,
                                nextBlock.entry.location?.takeIf { it.isNotBlank() },
                            ).joinToString(" · "),
                            fontSize = bodySize,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            "还有 ${formatDuration((nextBlock.startMinutes - nowMinute).coerceAtLeast(0))}",
                            fontSize = bodySize,
                            color = onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                    next != null -> {
                        val subject = schedule.subjects[next.subject]
                        val entry = layout?.entries?.firstOrNull { it.id == next.slot }
                        Box(
                            Modifier.size(dotSize)
                                .background(parseSubjectColor(subject?.color), CircleShape),
                        )
                        Text("下一节", fontSize = bodySize, fontWeight = FontWeight.Bold)
                        BannerDescription(
                            text = listOfNotNull(
                                next.slotName,
                                subject?.name ?: next.subject,
                                entry?.start?.let { "$it 开始" },
                            ).joinToString(" · "),
                            fontSize = bodySize,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    else -> {
                        Text(
                            "今天没有课了",
                            fontSize = bodySize,
                            color = onSurfaceVariant,
                        )
                    }
                }
            }

            if (currentBlock != null) {
                CourseProgressBar(
                    block = currentBlock,
                    nowMinutes = nowMinute,
                    tint = currentTint,
                    height = if (compact) 6.dp else 8.dp,
                )
                Row(Modifier.fillMaxWidth()) {
                    Text("${currentBlock.start} 上课", fontSize = metaSize, color = onSurfaceVariant)
                    Spacer(Modifier.weight(1f))
                    Text(
                        "已上 ${formatDuration((nowMinute - currentBlock.startMinutes).coerceAtLeast(0))}",
                        fontSize = metaSize,
                        color = onSurfaceVariant,
                    )
                    Spacer(Modifier.weight(1f))
                    Text("${currentBlock.end} 下课", fontSize = metaSize, color = onSurfaceVariant)
                }
            } else if (current == null && currentBreak == null && nextBlock != null) {
                Row(Modifier.fillMaxWidth()) {
                    Text("${nextBlock.start} 上课", fontSize = metaSize, color = onSurfaceVariant)
                    Spacer(Modifier.weight(1f))
                    Text("${nextBlock.end} 下课", fontSize = metaSize, color = onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun BannerDescription(
    text: String,
    fontSize: androidx.compose.ui.unit.TextUnit,
    modifier: Modifier = Modifier,
) {
    Text(
        text = text,
        fontSize = fontSize,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier,
    )
}

private fun formatDuration(minutes: Int): String {
    val hours = minutes / 60
    val rest = minutes % 60
    if (hours > 0 && rest > 0) return "$hours 小时 $rest 分钟"
    if (hours > 0) return "$hours 小时"
    return "$rest 分钟"
}

/** 阔屏右侧固定的课程详情/规则编辑栏。 */
@Composable
private fun CourseSidePane(
    schedule: Schedule,
    week: Int,
    selected: CellTarget?,
    isEditing: Boolean,
    paneEditing: Boolean,
    onStartEdit: () -> Unit,
    onCancelEdit: () -> Unit,
    onApplied: () -> Unit,
    onDirtyChange: (Boolean) -> Unit,
    onApplyRules: (CellTarget, List<Rule>) -> String?,
    modifier: Modifier = Modifier,
) {
    Surface(modifier = modifier, tonalElevation = 1.dp) {
        val target = selected
        when {
            target == null -> Box(
                modifier = Modifier.fillMaxSize().padding(24.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    if (isEditing) "选择一个格子开始编辑" else "选择一个格子查看课程",
                    fontSize = 13.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            isEditing && paneEditing -> CellEditorContent(
                schedule = schedule,
                dayKey = target.dayKey,
                slotId = target.slotId,
                week = week,
                onApply = { rules -> onApplyRules(target, rules) },
                onDone = onApplied,
                onCancel = onCancelEdit,
                onDirtyChange = onDirtyChange,
                modifier = Modifier.fillMaxSize(),
            )
            else -> CourseDetailContent(
                schedule = schedule,
                dayKey = target.dayKey,
                slotId = target.slotId,
                week = week,
                onEdit = onStartEdit,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}
