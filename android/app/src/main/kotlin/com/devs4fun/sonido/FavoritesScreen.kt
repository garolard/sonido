package com.devs4fun.sonido

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.devs4fun.sonido.core.app.LibrarySession
import com.devs4fun.sonido.core.model.LoadState
import com.devs4fun.sonido.core.model.Track
import com.devs4fun.sonido.design.ArtworkView
import com.devs4fun.sonido.design.PrimaryButton
import com.devs4fun.sonido.design.Radius
import com.devs4fun.sonido.design.SecondaryButton
import com.devs4fun.sonido.design.Sizes
import com.devs4fun.sonido.design.SonidoColor
import com.devs4fun.sonido.design.SonidoIcons
import com.devs4fun.sonido.design.SonidoLoadingIndicator
import com.devs4fun.sonido.design.SonidoTextStyle
import com.devs4fun.sonido.design.Spacing
import com.devs4fun.sonido.design.textStyle
import com.devs4fun.sonido.shared.userMessage
import kotlinx.coroutines.launch

/**
 * The home screen (iOS `FavoritesView`): the hearted tracks, most recently hearted first. Browse
 * only for now: Play and Shuffle are drawn but playback isn't ported yet.
 */
@Composable
fun FavoritesScreen(session: LibrarySession, onSignOut: () -> Unit) {
    val favorites = session.favorites
    val tracks by favorites.tracks.collectAsStateWithLifecycle()
    val state by favorites.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }
    // First load, and picking up hearts made in other Plex apps while we were away.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { scope.launch { favorites.refresh() } }

    Room {
        PullToRefreshBox(
            isRefreshing = refreshing,
            onRefresh = {
                scope.launch {
                    refreshing = true
                    favorites.refresh()
                    refreshing = false
                }
            },
            modifier = Modifier.fillMaxSize(),
        ) {
            val insets = WindowInsets.safeDrawing.asPaddingValues()
            LazyColumn(
                Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                    start = Spacing.md, end = Spacing.md, top = insets.calculateTopPadding() + Spacing.md,
                    bottom = insets.calculateBottomPadding() + Spacing.xxl,
                ),
            ) {
                item { Header(session, tracks.size, onSignOut) }
                if (tracks.isNotEmpty()) {
                    item { PlayShuffleButtons(Modifier.padding(top = Spacing.md, bottom = Spacing.lg)) }
                    items(tracks, key = { it.id }) { TrackRow(it, session.artworkUrl(it.artworkPath)) }
                }
            }
            if (tracks.isEmpty()) StateOverlay(state) { scope.launch { favorites.refresh() } }
            val failed = state as? LoadState.Failed
            if (failed != null && tracks.isNotEmpty()) ErrorBanner(failed.error.userMessage)
        }
    }
}

@Composable
private fun Header(session: LibrarySession, count: Int, onSignOut: () -> Unit) {
    Column(Modifier.padding(horizontal = Spacing.xs), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                if (count == 0) session.server.name else "$count favorites · ${session.server.name}",
                style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textTertiary, modifier = Modifier.weight(1f),
            )
            AccountMenu(session.server.name, onSignOut)
        }
        Text(
            "Favorites", style = SonidoTextStyle.Display.textStyle(), color = SonidoColor.textPrimary,
            modifier = Modifier.semantics { heading() },
        )
    }
}

@Composable
private fun AccountMenu(serverName: String, onSignOut: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(
            onClick = { open = true },
            modifier = Modifier.size(Sizes.iconButton),
            colors = IconButtonDefaults.iconButtonColors(containerColor = SonidoColor.fillSubtle, contentColor = SonidoColor.textPrimary),
        ) {
            Icon(SonidoIcons.Account, contentDescription = "Account")
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, shape = RoundedCornerShape(Radius.card)) {
            Text(
                serverName, style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textTertiary,
                modifier = Modifier.padding(horizontal = Spacing.md, vertical = Spacing.xs),
            )
            DropdownMenuItem(
                text = { Text("Sign out", style = SonidoTextStyle.Body.textStyle()) },
                onClick = {
                    open = false
                    onSignOut()
                },
            )
        }
    }
}

/** Play | Shuffle as an M3 Expressive connected pair: outer corners round, inner ones tight. */
@Composable
private fun PlayShuffleButtons(modifier: Modifier = Modifier) {
    val full = Sizes.capsuleLarge / 2
    val inner = Spacing.xs
    Row(modifier.fillMaxWidth().padding(horizontal = Spacing.xs), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        // Playback isn't ported yet: the buttons are here to judge the look.
        PrimaryButton(
            "Play", {}, Modifier.weight(1f), icon = SonidoIcons.Play, height = Sizes.capsuleLarge,
            shape = RoundedCornerShape(topStart = full, bottomStart = full, topEnd = inner, bottomEnd = inner),
        )
        SecondaryButton(
            "Shuffle", {}, Modifier.weight(1f), icon = SonidoIcons.Shuffle, height = Sizes.capsuleLarge,
            shape = RoundedCornerShape(topStart = inner, bottomStart = inner, topEnd = full, bottomEnd = full),
        )
    }
}

/** A track in a list (iOS `TrackRow`, duration accessory). Nothing plays, so no row is "current". */
@Composable
private fun TrackRow(track: Track, artworkUrl: String?) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = Sizes.row).padding(horizontal = Spacing.xs)
            .semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(Spacing.md),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ArtworkView(artworkUrl, Modifier.size(Sizes.rowArt))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
            Text(
                track.title, style = SonidoTextStyle.Body.textStyle(semibold = true), color = SonidoColor.textPrimary,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
            Text(
                track.artist, style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textTertiary,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            playbackTime(track.duration),
            style = SonidoTextStyle.Caption.textStyle().copy(fontFeatureSettings = "tnum"),
            color = SonidoColor.textTertiary,
        )
    }
}

/** 4:38, 1:02:05. */
private fun playbackTime(seconds: Double): String {
    val total = seconds.toLong()
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}

@Composable
private fun StateOverlay(state: LoadState, onRetry: () -> Unit) {
    Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.Center) {
        when (state) {
            LoadState.Idle, LoadState.Loading -> SonidoLoadingIndicator(Modifier.size(48.dp))
            is LoadState.Failed -> MessageView(SonidoIcons.Warning, "Couldn't load favorites", state.error.userMessage) {
                SecondaryButton("Try again", onRetry)
            }
            LoadState.Loaded -> MessageView(
                SonidoIcons.HeartOutline, "No favorites yet",
                "Tap the heart on Now Playing, or in any Plex app, and the track shows up here.",
                iconTint = SonidoColor.heart,
            )
        }
    }
}

/** A refresh failed but rows are on screen: a small floating notice (glass without blur). */
@Composable
private fun ErrorBanner(message: String) {
    Box(Modifier.fillMaxWidth().safeDrawingPadding().padding(horizontal = Spacing.md), contentAlignment = Alignment.TopCenter) {
        Row(
            Modifier
                .background(SonidoColor.groundFallback.copy(alpha = SonidoColor.GLASS_GROUND_ALPHA), CircleShape)
                .padding(horizontal = Spacing.sm, vertical = Spacing.xs),
            horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(SonidoIcons.OfflineWifi, null, tint = SonidoColor.textPrimary, modifier = Modifier.size(16.dp))
            Text(message, style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textPrimary)
        }
    }
}

