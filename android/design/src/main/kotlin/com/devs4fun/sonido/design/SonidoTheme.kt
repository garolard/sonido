package com.devs4fun.sonido.design

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import com.devs4fun.sonido.core.ambient.AmbientPalette

/**
 * Material 3 Expressive for structure and motion, never for colour: no dynamic colour, and the
 * scheme is mapped from the Ambient tokens so stock components can't introduce tinted roles.
 */
fun sonidoColorScheme(palette: AmbientPalette = AmbientPalette.fallback): ColorScheme {
    val ground = palette.ground.toColor()
    val subtle = SonidoColor.fillSubtle.compositeOver(ground)
    val selected = SonidoColor.fillSelected.compositeOver(ground)
    return darkColorScheme(
        primary = SonidoColor.textPrimary,
        onPrimary = ground,
        primaryContainer = selected,
        onPrimaryContainer = SonidoColor.textPrimary,
        inversePrimary = ground,
        secondary = SonidoColor.textPrimary,
        onSecondary = ground,
        secondaryContainer = subtle,
        onSecondaryContainer = SonidoColor.textPrimary,
        tertiary = SonidoColor.textPrimary,
        onTertiary = ground,
        tertiaryContainer = subtle,
        onTertiaryContainer = SonidoColor.textPrimary,
        background = ground,
        onBackground = SonidoColor.textPrimary,
        surface = ground,
        onSurface = SonidoColor.textPrimary,
        surfaceVariant = subtle,
        onSurfaceVariant = SonidoColor.textSecondary.compositeOver(ground),
        surfaceTint = Color.Transparent,
        inverseSurface = SonidoColor.textPrimary,
        inverseOnSurface = ground,
        error = SonidoColor.textPrimary,
        onError = ground,
        errorContainer = subtle,
        onErrorContainer = SonidoColor.textPrimary,
        outline = SonidoColor.hairline.compositeOver(ground),
        outlineVariant = SonidoColor.hairline.compositeOver(ground),
        scrim = Color.Black.copy(alpha = 0.4f),
        surfaceBright = selected,
        surfaceDim = ground,
        surfaceContainerLowest = ground,
        surfaceContainerLow = ground,
        surfaceContainer = subtle,
        surfaceContainerHigh = subtle,
        surfaceContainerHighest = selected,
    )
}

fun sonidoTypography(tv: Boolean = false): Typography {
    fun s(style: SonidoTextStyle, semibold: Boolean = false) = style.textStyle(semibold, tv)
    return Typography(
        displayLarge = s(SonidoTextStyle.Display),
        displayMedium = s(SonidoTextStyle.DisplayHero),
        displaySmall = s(SonidoTextStyle.AmbientTitle),
        headlineLarge = s(SonidoTextStyle.Display),
        headlineMedium = s(SonidoTextStyle.Display),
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
}

/** The phone theme. The room colours come from [palette] (the current artwork's). */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SonidoTheme(palette: AmbientPalette = AmbientPalette.fallback, content: @Composable () -> Unit) {
    MaterialExpressiveTheme(
        colorScheme = sonidoColorScheme(palette),
        typography = sonidoTypography(),
        motionScheme = MotionScheme.expressive(),
        content = content,
    )
}
