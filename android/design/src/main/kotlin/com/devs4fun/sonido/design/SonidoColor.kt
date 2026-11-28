package com.devs4fun.sonido.design

import androidx.compose.ui.graphics.Color
import com.devs4fun.sonido.core.ambient.RGBA

/** Fixed colour tokens (`docs/design.md` › Colour). Room colours come from `AmbientPalette`. */
object SonidoColor {
    val textPrimary = Color(0xFFF3F7F8)
    /** Opacities rather than greys, so secondary text picks up the room's tint. */
    val textSecondary = textPrimary.copy(alpha = 0.85f)
    val textTertiary = textPrimary.copy(alpha = 0.68f)
    val fillSubtle = textPrimary.copy(alpha = 0.12f)
    val fillSelected = textPrimary.copy(alpha = 0.16f)
    val hairline = Color.White.copy(alpha = 0.12f)
    /** The only accent. Favorites only. */
    val heart = Color(0xFFFF8FA3)
    val heartSoftFill = heart.copy(alpha = 0.18f)
    val heartSoftText = Color(0xFFFFC2CD)
    val heartOnLight = Color(0xFFD6336C)
    val toastSurface = textPrimary.copy(alpha = 0.94f)
    val groundFallback = Color(0xFF0D1B24)
    /** Floating layers (mini player, transport, sheets) without backdrop blur: ground at this alpha. */
    const val GLASS_GROUND_ALPHA = 0.86f
}

fun RGBA.toColor(): Color = Color(red.toFloat(), green.toFloat(), blue.toFloat(), alpha.toFloat())
