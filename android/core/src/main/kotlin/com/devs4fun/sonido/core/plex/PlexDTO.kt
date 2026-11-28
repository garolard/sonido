package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.model.FAVORITE_RATING_THRESHOLD
import com.devs4fun.sonido.core.model.Track
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Wire types for Plex JSON. Internal: the rest of the app only sees domain models.

@Serializable
internal data class PlexResponse<Item>(@SerialName("MediaContainer") val container: PlexContainer<Item>)

@Serializable
internal data class PlexContainer<Item>(
    val size: Int? = null,
    val totalSize: Int? = null,
    @SerialName("Metadata") private val metadata: List<Item>? = null,
    @SerialName("Directory") private val directory: List<Item>? = null,
) {
    /** Plex puts items under `Metadata` (tracks, playlists) or `Directory` (sections). */
    val items: List<Item> get() = metadata ?: directory ?: emptyList()
}

@Serializable
internal data class PlexSectionDTO(val key: String, val type: String, val title: String)

@Serializable
internal data class PlexTrackDTO(
    val ratingKey: String,
    val title: String,
    /** Track-level artist; Plex sets it when it differs from the album artist (features, compilations). */
    val originalTitle: String? = null,
    val grandparentTitle: String? = null,
    val parentTitle: String? = null,
    val duration: Long? = null,
    val thumb: String? = null,
    val parentThumb: String? = null,
    val grandparentThumb: String? = null,
    val userRating: Double? = null,
    /** Set on search results (which span every library); absent on library listings. */
    val librarySectionID: Int? = null,
    @SerialName("Media") val media: List<Media>? = null,
) {
    @Serializable
    data class Media(@SerialName("Part") val part: List<Part>? = null)

    @Serializable
    data class Part(val key: String, val size: Long? = null)
}

internal fun PlexTrackDTO.toTrack() = Track(
    id = ratingKey,
    title = title,
    artist = originalTitle ?: grandparentTitle ?: "",
    album = parentTitle ?: "",
    duration = (duration ?: 0) / 1000.0,
    artworkPath = thumb ?: parentThumb ?: grandparentThumb,
    streamPath = media?.firstOrNull()?.part?.firstOrNull()?.key,
    isFavorite = (userRating ?: 0.0) > FAVORITE_RATING_THRESHOLD,
    fileSize = media?.firstOrNull()?.part?.firstOrNull()?.size,
)
