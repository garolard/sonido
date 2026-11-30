package com.devs4fun.sonido.design

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import com.devs4fun.sonido.core.ambient.AmbientPalette

/**
 * The room: the palette's ground with three flat slabs (deep, primary, secondary) on top.
 * Port of SonidoDesign's `AmbientBackground`; same shape sets, no drift or morph yet.
 * Slab colours are composited over the ground, so overlaps never make an unchecked colour.
 */
@Composable
fun AmbientBackground(
    modifier: Modifier = Modifier,
    palette: AmbientPalette = AmbientPalette.fallback,
    variation: Int = 0,
) {
    val shapes = AmbientShapes.sets[Math.floorMod(variation, AmbientShapes.sets.size)]
    val ground = palette.ground.toColor()
    val deep = palette.composite(palette.deep).toColor()
    val primary = palette.composite(palette.primary).toColor()
    val secondary = palette.composite(palette.secondary).toColor()
    Canvas(modifier) {
        drawRect(ground)
        slab(shapes.deep, deep)
        slab(shapes.primary, primary)
        slab(shapes.secondary, secondary)
    }
}

private fun DrawScope.slab(quad: Quad, color: Color) {
    drawPath(quad.path(size), color)
}

/** Four corners in unit space (0…1 across the container, may overhang), clockwise from top-left. */
internal data class Quad(val points: List<Offset>) {
    constructor(vararg c: Float) : this(c.toList().chunked(2) { Offset(it[0], it[1]) })

    fun path(size: Size) = Path().apply {
        points.forEachIndexed { i, p ->
            val x = p.x * size.width
            val y = p.y * size.height
            if (i == 0) moveTo(x, y) else lineTo(x, y)
        }
        close()
    }
}

/** The same four shape sets as iOS: bands, blocks, triangles, wedges. */
internal data class AmbientShapes(val primary: Quad, val deep: Quad, val secondary: Quad) {
    companion object {
        val bands = AmbientShapes(
            primary = Quad(0.0f, -0.05f, 1.05f, -0.05f, 0.75f, 0.45f, -0.35f, 0.45f),
            deep = Quad(0.25f, 0.52f, 1.35f, 0.52f, 1.1f, 1.12f, -0.05f, 1.12f),
            secondary = Quad(0.8f, 0.4f, 1.3f, 0.4f, 1.1f, 0.5f, 0.4f, 0.5f),
        )
        val blocks = AmbientShapes(
            primary = Quad(-0.15f, -0.05f, 0.78f, -0.05f, 0.78f, 0.46f, -0.15f, 0.46f),
            deep = Quad(0.22f, 0.56f, 1.2f, 0.56f, 1.2f, 1.1f, 0.22f, 1.1f),
            secondary = Quad(0.55f, 0.36f, 1.15f, 0.36f, 1.15f, 0.5f, 0.55f, 0.5f),
        )
        val triangles = AmbientShapes(
            primary = Quad(-0.25f, -0.1f, 1.15f, -0.1f, -0.25f, 0.72f, -0.25f, 0.72f),
            deep = Quad(1.25f, 0.28f, 1.25f, 1.12f, -0.05f, 1.12f, -0.05f, 1.12f),
            secondary = Quad(0.3f, 0.44f, 1.15f, 0.3f, 0.85f, 0.58f, 0.85f, 0.58f),
        )
        val wedges = AmbientShapes(
            primary = Quad(-0.1f, -0.05f, 1.1f, -0.05f, 0.8f, 0.38f, 0.05f, 0.5f),
            deep = Quad(0.35f, 0.62f, 1.2f, 0.48f, 1.2f, 1.1f, -0.1f, 1.1f),
            secondary = Quad(-0.1f, 0.6f, 0.65f, 0.33f, 0.75f, 0.41f, 0.0f, 0.7f),
        )
        val sets = listOf(bands, blocks, triangles, wedges)
    }
}
