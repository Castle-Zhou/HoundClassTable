package com.houndclasstable.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.houndclasstable.core.Schedule

class MainActivity : ComponentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // 占位实现：从 assets 读一份 fixture 课表，显示课表名。
        // 编辑器与 Glance 小组件是后续迭代。
        val scheduleName = runCatching {
            Schedule.parse(assets.open("schedule.jsonc").bufferedReader().readText()).meta.name
        }.getOrDefault("（课表加载失败）")

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    SchedulePlaceholder(scheduleName)
                }
            }
        }
    }
}

@Composable
private fun SchedulePlaceholder(scheduleName: String) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text = scheduleName, style = MaterialTheme.typography.headlineMedium)
        Text(
            text = "课表页占位",
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.padding(top = 8.dp),
        )
    }
}
