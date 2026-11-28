package com.devs4fun.sonido

import android.content.ClipData
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.devs4fun.sonido.core.app.AppModel
import com.devs4fun.sonido.core.plex.PlexPIN
import com.devs4fun.sonido.design.PrimaryButton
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

/** Plex's link-code sign-in (iOS `SignInView`): no password ever touches the app. */
@Composable
fun SignInScreen(model: AppModel) {
    val phase by model.phase.collectAsStateWithLifecycle()
    val error by model.signInError.collectAsStateWithLifecycle()
    val requesting by model.requestingCode.collectAsStateWithLifecycle()
    val pin = (phase as? AppModel.Phase.AwaitingCode)?.pin
    BackHandler(enabled = pin != null) { model.cancelSignIn() }

    Room {
        Column(
            Modifier.fillMaxSize().safeDrawingPadding().padding(Spacing.xl),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.xl, Alignment.CenterVertically),
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
                Icon(SonidoIcons.Waveform, contentDescription = null, tint = SonidoColor.textPrimary, modifier = Modifier.size(48.dp))
                Text(
                    "Sonido", style = SonidoTextStyle.Display.textStyle(), color = SonidoColor.textPrimary,
                    modifier = Modifier.semantics { heading() },
                )
                Text("Your Plex music, simply.", style = SonidoTextStyle.Title.textStyle(), color = SonidoColor.textSecondary)
            }
            AnimatedContent(targetState = pin, label = "sign-in") { shown ->
                if (shown != null) {
                    CodePanel(shown, onCancel = model::cancelSignIn)
                } else {
                    Column(
                        Modifier.widthIn(max = 420.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                    ) {
                        error?.let {
                            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
                                Icon(SonidoIcons.Warning, null, tint = SonidoColor.textSecondary, modifier = Modifier.size(18.dp))
                                Text(it.userMessage, style = SonidoTextStyle.Body.textStyle(), color = SonidoColor.textSecondary)
                            }
                        }
                        PrimaryButton(
                            if (requesting) "Getting a code…" else "Sign in with Plex", model::beginSignIn,
                            Modifier.fillMaxWidth(), height = Sizes.capsuleLarge, enabled = !requesting,
                        )
                        if (requesting) SonidoLoadingIndicator(Modifier.size(32.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun CodePanel(pin: PlexPIN, onCancel: () -> Unit) {
    val uriHandler = LocalUriHandler.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var copied by remember(pin.code) { mutableStateOf(false) }

    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.lg)) {
        Text(
            buildAnnotatedString {
                append("Go to ")
                withStyle(SpanStyle(fontWeight = FontWeight.SemiBold, color = SonidoColor.textPrimary)) { append("plex.tv/link") }
                append(" and enter this code")
            },
            style = SonidoTextStyle.Body.textStyle(), color = SonidoColor.textSecondary, textAlign = TextAlign.Center,
        )
        Text(
            pin.code,
            style = SonidoTextStyle.Display.textStyle().copy(letterSpacing = 8.sp),
            color = SonidoColor.textPrimary,
            modifier = Modifier.semantics { contentDescription = pin.code.toList().joinToString(" ") },
        )
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.sm)) {
            PrimaryButton("Open plex.tv/link", { uriHandler.openUri(PlexPIN.LINK_URL) }, icon = SonidoIcons.OpenInBrowser)
            SecondaryButton(
                if (copied) "Copied" else "Copy",
                {
                    scope.launch { clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("Plex code", pin.code))) }
                    copied = true
                },
                icon = if (copied) SonidoIcons.Check else SonidoIcons.Copy,
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
            SonidoLoadingIndicator(Modifier.size(24.dp))
            Text("Waiting for you to enter the code…", style = SonidoTextStyle.Caption.textStyle(), color = SonidoColor.textTertiary)
        }
        SecondaryButton("Cancel", onCancel)
    }
}
