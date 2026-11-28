package com.devs4fun.sonido

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.devs4fun.sonido.core.app.AppModel.Phase
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.design.AmbientBackground
import com.devs4fun.sonido.design.PrimaryButton
import com.devs4fun.sonido.design.SecondaryButton
import com.devs4fun.sonido.design.Sizes
import com.devs4fun.sonido.design.SonidoColor
import com.devs4fun.sonido.design.SonidoIcons
import com.devs4fun.sonido.design.SonidoLoadingIndicator
import com.devs4fun.sonido.design.SonidoTextStyle
import com.devs4fun.sonido.design.Spacing
import com.devs4fun.sonido.design.textStyle
import com.devs4fun.sonido.shared.AppViewModel
import com.devs4fun.sonido.shared.userMessage

/** Picks the screen for the app's phase (iOS `RootView`). */
@Composable
fun RootScreen(viewModel: AppViewModel = viewModel()) {
    val model = viewModel.model
    val phase by model.phase.collectAsStateWithLifecycle()
    when (val current = phase) {
        Phase.Launching, Phase.Connecting -> Room { SonidoLoadingIndicator(Modifier.align(Alignment.Center)) }
        Phase.SignedOut, is Phase.AwaitingCode -> SignInScreen(model)
        is Phase.Setup -> ServerSetupScreen(current.model, onSignOut = model::signOut)
        is Phase.Offline -> OfflineScreen(current.error, onRetry = viewModel::retry, onSignOut = model::signOut)
        is Phase.Ready -> FavoritesScreen(current.session, onSignOut = model::signOut)
    }
}

/** A screen's background: the room, edge to edge. Content draws over it. */
@Composable
fun Room(content: @Composable BoxScope.() -> Unit) {
    Box(Modifier.fillMaxSize()) {
        AmbientBackground(Modifier.fillMaxSize())
        content()
    }
}

@Composable
private fun OfflineScreen(error: PlexError, onRetry: () -> Unit, onSignOut: () -> Unit) {
    Room {
        Column(
            Modifier.align(Alignment.Center).safeDrawingPadding().padding(Spacing.screen),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.lg),
        ) {
            MessageView(SonidoIcons.OfflineWifi, "Server unavailable", error.userMessage)
            PrimaryButton("Try again", onRetry, Modifier.fillMaxWidth(), height = Sizes.capsuleLarge)
            SecondaryButton("Sign out", onSignOut)
        }
    }
}

/** Centred icon, title and message for empty and error states (iOS `MessageView`). */
@Composable
fun MessageView(
    icon: ImageVector,
    title: String,
    message: String,
    modifier: Modifier = Modifier,
    iconTint: Color = SonidoColor.textSecondary,
    actions: @Composable () -> Unit = {},
) {
    Column(
        modifier.padding(Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
    ) {
        Icon(icon, contentDescription = null, tint = iconTint, modifier = Modifier.size(40.dp))
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Text(
                title, style = SonidoTextStyle.Title.textStyle(semibold = true), color = SonidoColor.textPrimary,
                modifier = Modifier.semantics { heading() },
            )
            Text(
                message, style = SonidoTextStyle.Body.textStyle(), color = SonidoColor.textSecondary,
                textAlign = TextAlign.Center,
            )
        }
        actions()
    }
}
