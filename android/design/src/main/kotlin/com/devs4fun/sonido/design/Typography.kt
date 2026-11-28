package com.devs4fun.sonido.design

import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/** Syne ExtraBold (variable font at 800) for display only; Inter for everything else. */
object SonidoFonts {
    val syne = FontFamily(
        Font(
            R.font.syne, FontWeight.ExtraBold,
            variationSettings = FontVariation.Settings(FontVariation.weight(800)),
        ),
    )
    val inter = FontFamily(
        Font(R.font.inter_regular, FontWeight.Normal),
        Font(R.font.inter_semibold, FontWeight.SemiBold),
    )
}

/** The type scale (`docs/design.md` › Typography). Sizes in sp, so they follow the font scale. */
enum class SonidoTextStyle(val phone: TextUnit, val tv: TextUnit, val isDisplay: Boolean) {
    Display(32.sp, 84.sp, true),
    /** TV browse hero (72). Same as Display on phones. */
    DisplayHero(32.sp, 72.sp, true),
    /** TV ambient mode title (36). Same as Title on phones. */
    AmbientTitle(17.sp, 36.sp, true),
    Title(17.sp, 28.sp, false),
    Body(15.sp, 22.sp, false),
    Caption(13.sp, 18.sp, false),
}

/** A Sonido text style. Display styles ignore [semibold] (always Syne ExtraBold, −2% tracking). */
fun SonidoTextStyle.textStyle(semibold: Boolean = false, tv: Boolean = false): TextStyle = TextStyle(
    fontFamily = if (isDisplay) SonidoFonts.syne else SonidoFonts.inter,
    fontWeight = when {
        isDisplay -> FontWeight.ExtraBold
        semibold -> FontWeight.SemiBold
        else -> FontWeight.Normal
    },
    fontSize = if (tv) this.tv else phone,
    letterSpacing = if (isDisplay) (-0.02).em else 0.em,
)
