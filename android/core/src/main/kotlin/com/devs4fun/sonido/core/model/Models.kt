package com.devs4fun.sonido.core.model

import kotlinx.serialization.Serializable

/** A Plex music library ("artist" section). */
@Serializable
data class MusicSection(val id: String, val title: String) {
    companion object {
        /** Music-type libraries that aren't music (vision: the Audiobooks library is hidden). */
        val excludedTitles = setOf("Audiolibros", "Audiobooks")
    }
}

/** Plex's own ❤️ Tracks rule: `userRating >>= 4`, i.e. more than 2 stars (ratings go 0–10). */
const val FAVORITE_RATING_THRESHOLD = 4.0

data class Track(
    /** Plex `ratingKey`. */
    val id: String,
    val title: String,
    val artist: String,
    val album: String,
    /** Seconds. */
    val duration: Double,
    /** Server path of the best available artwork (track → album → artist). */
    val artworkPath: String?,
    /** Server path of the playable file (`Media[0].Part[0].key`). */
    val streamPath: String?,
    val isFavorite: Boolean,
    /** Bytes of the playable file (`Part.size`), when Plex says. */
    val fileSize: Long? = null,
)

/** Where a list is: not started, loading, loaded, or failed with an error. */
sealed interface LoadState {
    data object Idle : LoadState
    data object Loading : LoadState
    data object Loaded : LoadState
    data class Failed(val error: com.devs4fun.sonido.core.plex.PlexError) : LoadState
}
