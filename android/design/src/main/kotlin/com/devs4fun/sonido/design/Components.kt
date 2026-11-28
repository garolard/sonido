package com.devs4fun.sonido.design

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.SubcomposeAsyncImage

/**
 * The primary action: a white capsule with dark content (`docs/design.md` › Hierarchy). Shapes
 * default to a capsule; connected button groups pass their own.
 */
@Composable
fun PrimaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    height: Dp = Sizes.capsule,
    shape: Shape = CircleShape,
    enabled: Boolean = true,
) = CapsuleButton(text, onClick, modifier, icon, height, shape, enabled, primary = true)

/** Secondary actions: a 12% capsule with a hairline. */
@Composable
fun SecondaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    height: Dp = Sizes.capsule,
    shape: Shape = CircleShape,
    enabled: Boolean = true,
) = CapsuleButton(text, onClick, modifier, icon, height, shape, enabled, primary = false)

@Composable
private fun CapsuleButton(
    text: String, onClick: () -> Unit, modifier: Modifier, icon: ImageVector?, height: Dp, shape: Shape,
    enabled: Boolean, primary: Boolean,
) {
    val ground = SonidoColor.groundFallback
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = height),
        enabled = enabled,
        shape = shape,
        colors = ButtonDefaults.buttonColors(
            containerColor = if (primary) SonidoColor.textPrimary else SonidoColor.fillSubtle,
            contentColor = if (primary) ground else SonidoColor.textPrimary,
            disabledContainerColor = SonidoColor.fillSubtle,
            disabledContentColor = SonidoColor.textTertiary,
        ),
        border = if (primary) null else BorderStroke(1.dp, SonidoColor.hairline),
        contentPadding = PaddingValues(horizontal = Spacing.lg),
    ) {
        ButtonContent(text, icon)
    }
}

@Composable
private fun RowScope.ButtonContent(text: String, icon: ImageVector?) {
    if (icon != null) {
        Icon(icon, contentDescription = null, modifier = Modifier.size(18.dp))
        Box(Modifier.size(Spacing.xs))
    }
    Text(text, style = SonidoTextStyle.Body.textStyle(semibold = true), maxLines = 1)
}


/** Material 3 Expressive's shape-morphing indicator, in the text colour (no accent). */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SonidoLoadingIndicator(modifier: Modifier = Modifier) {
    LoadingIndicator(modifier = modifier, color = SonidoColor.textPrimary)
}

/** How artwork is clipped: round while it's playing, a rounded square otherwise. */
sealed interface ArtworkShape {
    data object Round : ArtworkShape
    data class Rounded(val radius: Dp) : ArtworkShape
}

/**
 * Square artwork with a placeholder while loading or when there's none. [url] comes from the
 * session (`LibrarySession.artworkUrl`): this component never talks to Plex itself.
 */
@Composable
fun ArtworkView(url: String?, modifier: Modifier = Modifier, shape: ArtworkShape = ArtworkShape.Rounded(Radius.artRow)) {
    val clip = when (shape) {
        ArtworkShape.Round -> CircleShape
        is ArtworkShape.Rounded -> RoundedCornerShape(shape.radius)
    }
    Box(modifier.aspectRatio(1f).clip(clip)) {
        if (url == null) {
            ArtworkPlaceholder()
        } else {
            SubcomposeAsyncImage(
                model = url,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
                loading = { ArtworkPlaceholder() },
                error = { ArtworkPlaceholder() },
            )
        }
    }
}

@Composable
private fun ArtworkPlaceholder() {
    Box(Modifier.fillMaxSize().background(SonidoColor.fillSubtle), contentAlignment = Alignment.Center) {
        Icon(
            SonidoIcons.MusicNote, contentDescription = null, tint = SonidoColor.textTertiary,
            modifier = Modifier.padding(Spacing.sm).fillMaxSize(0.5f),
        )
    }
}
