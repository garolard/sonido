package com.devs4fun.sonido.core.ambient

import kotlin.math.abs
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test

/** Mirrors the palette maths cases in SonidoKit's `PaletteTests` (same names). */
@DisplayName("Ambient palette")
class PaletteTest {

    @Test
    fun okLabRoundTrips() {
        for (hex in listOf(0x000000, 0xFFFFFF, 0x0F6E68, 0xFF8FA3, 0xE8C547, 0x1B2A4A)) {
            val color = RGBA.hex(hex)
            val back = OKLab(color).rgba
            assertTrue(abs(back.red - color.red) < 1e-6)
            assertTrue(abs(back.green - color.green) < 1e-6)
            assertTrue(abs(back.blue - color.blue) < 1e-6)
        }
    }

    @Test
    fun contrastMatchesWCAG() {
        assertTrue(abs(RGBA.hex(0xFFFFFF).contrast(RGBA.hex(0x000000)) - 21) < 0.01)
    }

    @Test
    fun fallbackIsReadable() {
        assertTrue(AmbientPalette.fallback.passesContrast)
    }

    @Test
    fun brightColoursAreDarkenedUntilReadable() {
        val bright = RGBA.hex(0xFFE14D)
        val palette = AmbientPalette.from(dominant = bright, secondary = bright, deep = bright)
        assertTrue(palette.passesContrast)
        assertTrue(AmbientPalette.TEXT_PRIMARY.contrast(palette.lightestPoint) >= 4.5)
    }
}
