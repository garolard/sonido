package com.devs4fun.sonido.core.ambient

/**
 * The colours of the "room" behind a screen, derived from artwork (`docs/design.md` › Ambient
 * palette). Fields are drawn composited over [ground]. Port of SonidoKit's `AmbientPalette`.
 */
data class AmbientPalette(
    val ground: RGBA,
    val primary: Field,
    val secondary: Field,
    val deep: Field,
) {
    data class Field(val color: RGBA, val opacity: Double)

    /** A field as it appears on screen: composited over the ground. */
    fun composite(field: Field): RGBA = field.color.over(ground, field.opacity)

    /** The brightest colour the background can show. */
    val lightestPoint: RGBA
        get() = listOf(ground, composite(primary), composite(secondary), composite(deep)).maxBy { it.luminance }

    /** Tertiary text as it appears on the ground. */
    val tertiaryText: RGBA
        get() = TEXT_PRIMARY.over(ground, TERTIARY_OPACITY)

    /** Primary text ≥ 4.5:1 everywhere, and tertiary text ≥ 4.5:1 on the ground. */
    val passesContrast: Boolean
        get() = TEXT_PRIMARY.contrast(lightestPoint) >= MINIMUM_CONTRAST &&
            tertiaryText.contrast(ground) >= MINIMUM_CONTRAST

    /** Tinted shadow colour: the ground, much darker. */
    val shadow: RGBA
        get() = ground.adjustingLightness(-0.12)

    companion object {
        val TEXT_PRIMARY = RGBA.hex(0xF3F7F8)
        const val TERTIARY_OPACITY = 0.68
        const val MINIMUM_CONTRAST = 4.5

        /** The teal room from the mockups. Used when there's no artwork. */
        val fallback = AmbientPalette(
            ground = RGBA.hex(0x0D1B24),
            primary = Field(RGBA.hex(0x0F6E68), 0.7),
            secondary = Field(RGBA.hex(0xF2B8A0), 0.35),
            deep = Field(RGBA.hex(0x1B2A4A), 0.9),
        )

        /**
         * Derives the room from three artwork colours, then darkens the fields until text is
         * readable everywhere. The text is never lightened.
         */
        fun from(dominant: RGBA, secondary: RGBA, deep: RGBA): AmbientPalette {
            val lab = OKLab(dominant)
            var palette = AmbientPalette(
                ground = OKLab.polar(lab.l.coerceIn(0.16, 0.20), minOf(lab.chroma, 0.05), lab.hue).rgba,
                primary = Field(dominant, 0.75),
                secondary = Field(secondary, 0.35),
                deep = Field(deep, 0.9),
            )
            var steps = 0
            while (!palette.passesContrast && steps < 25) {
                palette = palette.copy(
                    primary = palette.primary.copy(color = palette.primary.color.adjustingLightness(-0.04)),
                    secondary = palette.secondary.copy(color = palette.secondary.color.adjustingLightness(-0.04)),
                    deep = palette.deep.copy(color = palette.deep.color.adjustingLightness(-0.04)),
                )
                if (palette.tertiaryText.contrast(palette.ground) < MINIMUM_CONTRAST) {
                    palette = palette.copy(ground = palette.ground.adjustingLightness(-0.02))
                }
                steps++
            }
            return palette
        }
    }
}
