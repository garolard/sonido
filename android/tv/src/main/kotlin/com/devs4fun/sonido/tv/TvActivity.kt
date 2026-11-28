package com.devs4fun.sonido.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.tooling.preview.Preview
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.devs4fun.sonido.design.AmbientBackground
import com.devs4fun.sonido.design.SonidoColor
import com.devs4fun.sonido.design.Spacing

class TvActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { SonidoTvTheme { EmptyRoom() } }
    }
}

/** Placeholder until the first TV screen is ported. */
@Composable
private fun EmptyRoom() {
    Box(Modifier.fillMaxSize()) {
        AmbientBackground(Modifier.fillMaxSize())
        Column(
            Modifier.padding(horizontal = Spacing.tvScreen, vertical = Spacing.xl),
            verticalArrangement = Arrangement.spacedBy(Spacing.xs),
        ) {
            Text(
                "Sonido",
                style = MaterialTheme.typography.displayMedium,
                color = SonidoColor.textPrimary,
                modifier = Modifier.semantics { heading() },
            )
            Text("Nothing here yet.", style = MaterialTheme.typography.bodyMedium, color = SonidoColor.textTertiary)
        }
    }
}

@Preview(device = "id:tv_1080p")
@Composable
private fun EmptyRoomPreview() {
    SonidoTvTheme { EmptyRoom() }
}
