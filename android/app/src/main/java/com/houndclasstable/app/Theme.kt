package com.houndclasstable.app

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val LightColors = lightColorScheme()
private val DarkColors = darkColorScheme()

/** 跟随系统浅色/深色外观的 Material 3 主题。 */
@Composable
fun HoundClassTableTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (isSystemInDarkTheme()) DarkColors else LightColors,
        content = content,
    )
}

/** 周视图与 Banner 使用的中性纸面色。 */
data class PaperColors(
    val canvas: Color,
    val panel: Color,
    val chrome: Color,
    val hairline: Color,
    val rowLine: Color,
    val panelStroke: Color,
    val todayTint: Color,
    val shadow: Color,
)

@Composable
fun paperColors(): PaperColors {
    val dark = isSystemInDarkTheme()
    val scheme = MaterialTheme.colorScheme
    return PaperColors(
        canvas = if (dark) Color(0xFF181818) else Color(0xFFF6F6F6),
        panel = if (dark) Color(0xFF232323) else Color.White,
        chrome = if (dark) Color(0xFF1D1D1D) else Color(0xFFF1F1F1),
        hairline = scheme.onSurface.copy(alpha = if (dark) 0.07f else 0.045f),
        rowLine = scheme.onSurface.copy(alpha = if (dark) 0.12f else 0.08f),
        panelStroke = if (dark) Color.White.copy(alpha = 0.09f) else Color.Black.copy(alpha = 0.07f),
        todayTint = scheme.primary.copy(alpha = if (dark) 0.14f else 0.07f),
        shadow = if (dark) Color.Black.copy(alpha = 0.22f) else Color.Black.copy(alpha = 0.05f),
    )
}

/** 把半透明强调色预混到面板底色，得到不透明色，避免行线透出来。 */
fun blendColors(foreground: Color, background: Color, alpha: Float): Color {
    val a = alpha.coerceIn(0f, 1f)
    return Color(
        red = foreground.red * a + background.red * (1f - a),
        green = foreground.green * a + background.green * (1f - a),
        blue = foreground.blue * a + background.blue * (1f - a),
        alpha = 1f,
    )
}
