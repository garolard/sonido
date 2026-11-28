package com.devs4fun.sonido.design

import androidx.compose.ui.unit.dp

/** 8-point grid (`docs/design.md` › Spacing). */
object Spacing {
    val xxs = 4.dp
    val xs = 8.dp
    val sm = 12.dp
    val md = 16.dp
    val lg = 24.dp
    val xl = 32.dp
    val xxl = 48.dp
    val xxxl = 64.dp
    val huge = 80.dp
    /** Phone screen margin. */
    val screen = 24.dp
    /** Android TV safe margin (overscan), instead of tvOS's 80. */
    val tvScreen = 48.dp
}

/** Corner radii (`docs/design.md` › Shape). Playing artwork is a circle, not a radius. */
object Radius {
    val artRow = 12.dp
    val artTile = 24.dp
    val artTileTv = 28.dp
    val card = 24.dp
    val sheet = 32.dp
}

/** Component sizes (`docs/design.md` › Sizes). Android tap targets are 48 dp. */
object Sizes {
    val tapTarget = 48.dp
    val row = 64.dp
    val rowArt = 48.dp
    val iconButton = 48.dp
    val capsule = 48.dp
    val capsuleLarge = 56.dp
    val chip = 32.dp
    val miniPlayer = 72.dp
    val nowPlayingArt = 272.dp
    val nowPlayingRing = 320.dp
    val ringWidth = 4.dp
}
