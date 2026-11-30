package com.devs4fun.sonido.tv

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Typography
import androidx.tv.material3.darkColorScheme
import com.devs4fun.sonido.core.ambient.AmbientPalette
import com.devs4fun.sonido.design.SonidoColor
import com.devs4fun.sonido.design.SonidoTextStyle
import com.devs4fun.sonido.design.textStyle
import com.devs4fun.sonido.design.toColor

/** Compose for TV's theme with the same Ambient mapping as `SonidoTheme`, at TV sizes. */
@Composable
fun SonidoTvTheme(palette: AmbientPalette = AmbientPalette.fallback, content: @Composable () -> Unit) {
    val ground = palette.ground.toColor()
    val subtle = SonidoColor.fillSubtle.compositeOver(ground)
    val selected = SonidoColor.fillSelected.compositeOver(ground)
    val colors = darkColorScheme(
        primary = SonidoColor.textPrimary,
        onPrimary = ground,
        primaryContainer = selected,
        onPrimaryContainer = SonidoColor.textPrimary,
        secondary = SonidoColor.textPrimary,
        onSecondary = ground,
        secondaryContainer = subtle,
        onSecondaryContainer = SonidoColor.textPrimary,
        tertiary = SonidoColor.textPrimary,
        onTertiary = ground,
        background = ground,
        onBackground = SonidoColor.textPrimary,
        surface = ground,
        onSurface = SonidoColor.textPrimary,
        surfaceVariant = subtle,
        onSurfaceVariant = SonidoColor.textSecondary.compositeOver(ground),
        surfaceTint = Color.Transparent,
        inverseSurface = SonidoColor.textPrimary,
        inverseOnSurface = ground,
        border = SonidoColor.textPrimary,
        borderVariant = SonidoColor.hairline.compositeOver(ground),
        scrim = Color.Black.copy(alpha = 0.4f),
    )
    fun s(style: SonidoTextStyle, semibold: Boolean = false) = style.textStyle(semibold, tv = true)
    val type = Typography(
        displayLarge = s(SonidoTextStyle.Display),
        displayMedium = s(SonidoTextStyle.DisplayHero),
        displaySmall = s(SonidoTextStyle.AmbientTitle),
        headlineLarge = s(SonidoTextStyle.DisplayHero),
        headlineMedium = s(SonidoTextStyle.AmbientTitle),
        headlineSmall = s(SonidoTextStyle.Title, semibold = true),
        titleLarge = s(SonidoTextStyle.Title, semibold = true),
        titleMedium = s(SonidoTextStyle.Body, semibold = true),
        titleSmall = s(SonidoTextStyle.Caption, semibold = true),
        bodyLarge = s(SonidoTextStyle.Title),
        bodyMedium = s(SonidoTextStyle.Body),
        bodySmall = s(SonidoTextStyle.Caption),
        labelLarge = s(SonidoTextStyle.Body, semibold = true),
        labelMedium = s(SonidoTextStyle.Caption, semibold = true),
        labelSmall = s(SonidoTextStyle.Caption, semibold = true),
    )
    MaterialTheme(colorScheme = colors, typography = type, content = content)
}
