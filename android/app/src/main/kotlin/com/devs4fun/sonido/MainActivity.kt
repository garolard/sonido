package com.devs4fun.sonido

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.tooling.preview.Preview
import com.devs4fun.sonido.design.AmbientBackground
import com.devs4fun.sonido.design.SonidoColor
import com.devs4fun.sonido.design.SonidoTheme
import com.devs4fun.sonido.design.Spacing

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Always dark: light system bar icons over the room.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        setContent { SonidoTheme { EmptyRoom() } }
    }
}

/** Placeholder until the first screen is ported. */
@Composable
private fun EmptyRoom() {
    Box(Modifier.fillMaxSize()) {
        AmbientBackground(Modifier.fillMaxSize())
        Column(
            Modifier.safeDrawingPadding().padding(horizontal = Spacing.screen, vertical = Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(Spacing.xs),
        ) {
            Text(
                "Sonido",
                style = MaterialTheme.typography.displayLarge,
                color = SonidoColor.textPrimary,
                modifier = Modifier.semantics { heading() },
            )
            Text("Nothing here yet.", style = MaterialTheme.typography.bodyMedium, color = SonidoColor.textTertiary)
        }
    }
}

@Preview
@Composable
private fun EmptyRoomPreview() {
    SonidoTheme { EmptyRoom() }
}
