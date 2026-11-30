package com.devs4fun.sonido.design

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * The few icons the ported screens use, drawn like Material Symbols Rounded at weight 600 (the
 * Android stand-in for semibold SF Symbols). 24 dp grid; tint them with `Icon(tint = …)`.
 */
object SonidoIcons {
    val Play = filled("Play", "M7 5.2v13.6a1 1 0 0 0 1.5.9l11-6.8a1 1 0 0 0 0-1.8l-11-6.8A1 1 0 0 0 7 5.2z")
    val Shuffle = stroked("Shuffle", "M3 7h4l10 10h4M3 17h4l3-3M14 10l3-3h4M18 4l3 3-3 3M18 14l3 3-3 3")
    val Account = stroked("Account", "M12 5a3.5 3.5 0 1 1 0 7a3.5 3.5 0 1 1 0-7M5 19.5c1.4-3.2 4-4.8 7-4.8s5.6 1.6 7 4.8")
    val Heart = filled(
        "Heart",
        "M12 20s-7-4.4-9.2-8.8C1.3 8.1 3.2 4.5 6.7 4.5c2 0 3.4 1.1 4.3 2.5.9-1.4 2.3-2.5 4.3-2.5 3.5 0 5.4 3.6 3.9 6.7C19 15.6 12 20 12 20z",
    )
    val HeartOutline = stroked(
        "HeartOutline",
        "M12 20s-7-4.4-9.2-8.8C1.3 8.1 3.2 4.5 6.7 4.5c2 0 3.4 1.1 4.3 2.5.9-1.4 2.3-2.5 4.3-2.5 3.5 0 5.4 3.6 3.9 6.7C19 15.6 12 20 12 20z",
        width = 2f,
    )
    val Server = stroked("Server", "M5 4h14a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM5 13h14a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1v-5a1 1 0 0 1 1-1zM8 7.5h.01M8 16.5h.01")
    val Library = stroked("Library", "M9 18V6l11-2v12M9 18a3 3 0 1 1-6 0a3 3 0 1 1 6 0M20 16a3 3 0 1 1-6 0a3 3 0 1 1 6 0")
    val ChevronRight = stroked("ChevronRight", "M9 6l6 6-6 6")
    val ArrowBack = stroked("ArrowBack", "M20 12H5M11 6l-6 6 6 6")
    val Check = stroked("Check", "M5 12.5l4.5 4.5L19 7.5", width = 2.6f)
    val Warning = stroked("Warning", "M12 4L2.5 20h19L12 4zM12 10v4.5M12 17.5h.01")
    val OfflineWifi = stroked("OfflineWifi", "M2 8.5a15 15 0 0 1 20 0M5.5 12a10 10 0 0 1 13 0M9 15.5a5 5 0 0 1 6 0M12 19h.01M3 3l18 18")
    val OpenInBrowser = stroked("OpenInBrowser", "M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5")
    val Copy = stroked("Copy", "M9 9h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V10a1 1 0 0 1 1-1zM5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1")
    val MusicNote = stroked("MusicNote", "M9 18V5l10-2v13M9 18a3 3 0 1 1-6 0a3 3 0 1 1 6 0M19 16a3 3 0 1 1-6 0a3 3 0 1 1 6 0")
    val Waveform = stroked("Waveform", "M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4")

    private fun filled(name: String, path: String) = icon(name) {
        addPath(pathData = addPathNodes(path), fill = SolidColor(Color.Black))
    }

    private fun stroked(name: String, path: String, width: Float = 2.2f) = icon(name) {
        addPath(
            pathData = addPathNodes(path),
            stroke = SolidColor(Color.Black),
            strokeLineWidth = width,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        )
    }

    private fun icon(name: String, build: ImageVector.Builder.() -> Unit) =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply(build).build()
}
