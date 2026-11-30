package com.devs4fun.sonido.core.ambient

import kotlin.math.atan2
import kotlin.math.cbrt
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** An sRGB colour with components 0…1. UI-free, so palettes can be computed and tested anywhere. */
data class RGBA(val red: Double, val green: Double, val blue: Double, val alpha: Double = 1.0) {

    /** This colour at [opacity] composited over [background]. The result is opaque. */
    fun over(background: RGBA, opacity: Double): RGBA = RGBA(
        red = red * opacity + background.red * (1 - opacity),
        green = green * opacity + background.green * (1 - opacity),
        blue = blue * opacity + background.blue * (1 - opacity),
    )

    /** WCAG relative luminance. */
    val luminance: Double
        get() = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)

    /** WCAG contrast ratio, 1…21. */
    fun contrast(other: RGBA): Double {
        val a = luminance
        val b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /** The same hue with OKLab lightness moved by [delta] (negative darkens). */
    fun adjustingLightness(delta: Double): RGBA {
        val lab = OKLab(this)
        return lab.copy(l = (lab.l + delta).coerceIn(0.0, 1.0)).rgba
    }

    companion object {
        fun hex(value: Int): RGBA = RGBA(
            red = ((value shr 16) and 0xFF) / 255.0,
            green = ((value shr 8) and 0xFF) / 255.0,
            blue = (value and 0xFF) / 255.0,
        )

        internal fun linear(c: Double): Double =
            if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)

        internal fun gamma(c: Double): Double {
            val value = if (c <= 0.0031308) 12.92 * c else 1.055 * c.pow(1 / 2.4) - 0.055
            return value.coerceIn(0.0, 1.0)
        }
    }
}

/** OKLab (Björn Ottosson), a perceptual colour space: distances match how different colours look. */
internal data class OKLab(val l: Double, val a: Double, val b: Double) {

    constructor(color: RGBA) : this(fromLinear(RGBA.linear(color.red), RGBA.linear(color.green), RGBA.linear(color.blue)))

    private constructor(lab: DoubleArray) : this(lab[0], lab[1], lab[2])

    val rgba: RGBA
        get() {
            val l = (this.l + 0.3963377774 * a + 0.2158037573 * b).pow(3)
            val m = (this.l - 0.1055613458 * a - 0.0638541728 * b).pow(3)
            val s = (this.l - 0.0894841775 * a - 1.2914855480 * b).pow(3)
            return RGBA(
                red = RGBA.gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                green = RGBA.gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                blue = RGBA.gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
            )
        }

    val chroma: Double get() = sqrt(a * a + b * b)
    val hue: Double get() = atan2(b, a)

    fun distance(other: OKLab): Double {
        val dl = l - other.l
        val da = a - other.a
        val db = b - other.b
        return sqrt(dl * dl + da * da + db * db)
    }

    companion object {
        fun polar(lightness: Double, chroma: Double, hue: Double) =
            OKLab(lightness, chroma * cos(hue), chroma * sin(hue))

        private fun fromLinear(r: Double, g: Double, bl: Double): DoubleArray {
            val l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
            val m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
            val s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
            return doubleArrayOf(
                0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
            )
        }
    }
}
