package com.houndclasstable.core

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/**
 * 把课表写回可读 JSONC。字段顺序与 `docs/format.md` 一致，省略默认值：
 * span = 1、interruptsSpan = true、空 dayLayouts、null 可选字段都不输出。
 */
@OptIn(ExperimentalSerializationApi::class)
private val scheduleWriter = Json {
    prettyPrint = true
    prettyPrintIndent = "  "
    encodeDefaults = false
    explicitNulls = false
}

@OptIn(ExperimentalSerializationApi::class)
fun serializeSchedule(schedule: Schedule): String {
    // 与 mac 端一致：丢掉空规则数组与空星期，避免写回无意义的 `"p4": []`。
    val grid = schedule.grid
        .mapValues { (_, cells) -> cells.filterValues { it.isNotEmpty() } }
        .filterValues { it.isNotEmpty() }

    val normalized = schedule.copy(grid = grid)
    return "// HoundClassTable 课表\n" +
        "// 由 HoundClassTable 保存；手写修改后可直接重新加载。\n" +
        scheduleWriter.encodeToString(normalized) + "\n"
}
