package com.devs4fun.sonido

import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.devs4fun.sonido.core.account.ServerSetupModel
import com.devs4fun.sonido.core.account.ServerSetupModel.Step
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexServer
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
 * Choosing a server, then one of its music libraries (iOS `ServerSetupView`), right after sign-in.
 * Rows sit in token cards over the fallback room, since there's no artwork yet.
 */
@Composable
fun ServerSetupScreen(setup: ServerSetupModel, onSignOut: () -> Unit) {
    val step by setup.step.collectAsStateWithLifecycle()
    val connectingId by setup.connectingId.collectAsStateWithLifecycle()
    val errors by setup.serverErrors.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    LaunchedEffect(setup) { setup.start() }
    BackHandler(enabled = step is Step.Libraries && setup.canGoBackToServers) {
        scope.launch { setup.backToServers() }
    }

    Room {
        Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Column(
            Modifier
                .align(Alignment.TopCenter)
                .widthIn(max = 560.dp)
                .fillMaxWidth()
                .padding(WindowInsets.safeDrawing.asPaddingValues())
                .padding(horizontal = Spacing.screen, vertical = Spacing.xl),
            verticalArrangement = Arrangement.spacedBy(Spacing.lg),
        ) {
            when (val current = step) {
                Step.LoadingServers -> Loading("Choose a server", "Finding your servers…")
                Step.LoadingLibraries -> Loading("Choose a library", setup.currentServer?.name.orEmpty())
                is Step.Servers -> {
                    Header("Choose a server", "Sonido plays from one server at a time.")
                    Card {
                        current.servers.forEachIndexed { index, server ->
                            if (index > 0) Divider()
                            ServerRow(server, connectingId, errors[server.id], setup) { scope.launch { setup.select(server) } }
                        }
                    }
                    Footer("Sign out", onSignOut)
                }
                is Step.Libraries -> {
                    if (setup.canGoBackToServers) {
                        SecondaryButton(
                            "Servers", { scope.launch { setup.backToServers() } },
                            icon = SonidoIcons.ArrowBack, height = Sizes.chip + Spacing.md,
                        )
                    }
                    Header("Choose a library", current.connection.name)
                    Card {
                        current.sections.forEachIndexed { index, section ->
                            if (index > 0) Divider()
                            SetupRow(
                                SonidoIcons.Library, section.title, detail = null,
                                trailing = if (setup.isCurrent(section, current.connection)) Trailing.Current else Trailing.Chevron,
                                enabled = true,
                            ) { setup.select(section) }
                        }
                    }
                    Footer("Sign out", onSignOut)
                }
                is Step.NoMusicLibrary -> Message(
                    SonidoIcons.Library, "No music library", "${current.connection.name} has no music library.",
                ) {
                    if (setup.canGoBackToServers) {
                        PrimaryButton(
                            "Other servers", { scope.launch { setup.backToServers() } }, Modifier.fillMaxWidth(),
                            height = Sizes.capsuleLarge,
                        )
                    }
                    SecondaryButton("Sign out", onSignOut)
                }
                is Step.Failed -> Message(SonidoIcons.OfflineWifi, "Couldn't load your servers", current.error.userMessage) {
                    PrimaryButton(
                        "Try again", { scope.launch { setup.retry() } }, Modifier.fillMaxWidth(), height = Sizes.capsuleLarge,
                    )
                    SecondaryButton("Sign out", onSignOut)
                }
            }
        }
        }
    }
}

@Composable
private fun Header(title: String, subtitle: String) {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        Text(
            title, style = SonidoTextStyle.Display.textStyle(), color = SonidoColor.textPrimary,
            modifier = Modifier.semantics { heading() },
        )
        Text(subtitle, style = SonidoTextStyle.Body.textStyle(), color = SonidoColor.textSecondary)
    }
}

@Composable
private fun Loading(title: String, subtitle: String) {
    Header(title, subtitle)
    Box(Modifier.fillMaxWidth().padding(top = Spacing.xxl), contentAlignment = Alignment.Center) {
        SonidoLoadingIndicator(Modifier.size(48.dp))
    }
}

@Composable
private fun Message(icon: ImageVector, title: String, text: String, actions: @Composable () -> Unit) {
    MessageView(icon, title, text, Modifier.fillMaxWidth().padding(top = Spacing.xxl)) {
        Column(
            Modifier.padding(top = Spacing.sm),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        ) { actions() }
    }
}

@Composable
private fun Footer(text: String, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { SecondaryButton(text, onClick) }
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(Radius.card)
    Column(
        Modifier
            .fillMaxWidth()
            .background(SonidoColor.fillSubtle, shape)
            .border(1.dp, SonidoColor.hairline, shape)
            .padding(horizontal = Spacing.md, vertical = Spacing.xs),
    ) { content() }
}

@Composable
private fun Divider() {
    Box(Modifier.fillMaxWidth().height(1.dp).background(SonidoColor.hairline))
}

private enum class Trailing { Chevron, Current, Connecting }

@Composable
private fun ServerRow(
    server: PlexServer, connectingId: String?, error: PlexError?, setup: ServerSetupModel, onClick: () -> Unit,
) {
    Column {
        SetupRow(
            SonidoIcons.Server, server.name, detail(server),
            trailing = when {
                connectingId == server.id -> Trailing.Connecting
                setup.isCurrent(server) -> Trailing.Current
                else -> Trailing.Chevron
            },
            enabled = connectingId == null,
            onClick = onClick,
        )
        if (error != null) {
            Row(
                Modifier.padding(start = Sizes.rowArt + Spacing.sm, bottom = Spacing.sm),
                horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(SonidoIcons.Warning, null, tint = SonidoColor.textSecondary, modifier = Modifier.size(16.dp))
                Text(
                    if (error == PlexError.ServerUnreachable) "Couldn't reach this server." else error.userMessage,
                    style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textSecondary,
                )
            }
        }
    }
}

/** "Your server · Online", "Shared by friend-user · Last seen 3 days ago". */
private fun detail(server: PlexServer): String {
    val owner = server.owner?.let { "Shared by $it" } ?: "Your server"
    val status = when {
        server.isOnline -> "Online"
        server.lastSeen != null -> "Last seen ${DateUtils.getRelativeTimeSpanString(server.lastSeen!!.toEpochMilli())}"
        else -> "Offline"
    }
    return "$owner · $status"
}

/** A tappable server or library: icon tile, name, optional detail, and a trailing mark. */
@Composable
private fun SetupRow(
    icon: ImageVector, title: String, detail: String?, trailing: Trailing, enabled: Boolean, onClick: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = Sizes.row)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) { selected = trailing == Trailing.Current },
        horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(Sizes.rowArt).background(SonidoColor.fillSubtle, RoundedCornerShape(Radius.artRow)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = SonidoColor.textSecondary, modifier = Modifier.size(24.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
            Text(title, style = SonidoTextStyle.Body.textStyle(semibold = true), color = SonidoColor.textPrimary)
            if (detail != null) {
                Text(detail, style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textTertiary)
            }
        }
        when (trailing) {
            Trailing.Chevron -> Icon(SonidoIcons.ChevronRight, null, tint = SonidoColor.textTertiary, modifier = Modifier.size(18.dp))
            Trailing.Current -> Icon(SonidoIcons.Check, "Selected", tint = SonidoColor.textPrimary, modifier = Modifier.size(20.dp))
            Trailing.Connecting -> SonidoLoadingIndicator(Modifier.size(28.dp))
        }
    }
}
