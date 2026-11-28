package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.library.LibraryService
import com.devs4fun.sonido.core.model.FAVORITE_RATING_THRESHOLD
import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.model.Track
import kotlinx.serialization.KSerializer

/** Talks to one Plex Media Server with one access token. Port of SonidoKit's `PlexClient` (browse subset). */
class PlexClient(
    baseUrl: String,
    private val token: String,
    clientInfo: PlexClientInfo,
    transport: HttpTransport = OkHttpTransport(),
) : LibraryService {
    private val base = baseUrl.toPlexUrl()
    private val http = PlexHttp(transport, clientInfo)

    /** All music-type libraries on the server. */
    suspend fun musicSections(): List<MusicSection> {
        val response = http.decode<PlexResponse<PlexSectionDTO>>(
            http.request(PlexHttp.Method.GET, base.plexUrl("/library/sections"), token),
        )
        return response.container.items.filter { it.type == "artist" }.map { MusicSection(it.key, it.title) }
    }

    /** Favorite tracks in a library, most recently hearted first. Fetches every page. */
    override suspend fun favorites(section: MusicSection): List<Track> = listing(
        PlexTrackDTO.serializer(), "/library/sections/${section.id}/all",
        listOf(
            "type" to "10",
            "userRating>>" to FAVORITE_RATING_THRESHOLD.toInt().toString(),
            "sort" to "lastRatedAt:desc",
        ),
    ).first.map { it.toTrack() }

    /** Server-resized square JPEG of [path] (a `thumb`), [size] pixels per side. */
    fun artworkUrl(path: String, size: Int): String? = runCatching {
        base.plexUrl(
            "/photo/:/transcode",
            listOf(
                "width" to "$size", "height" to "$size", "minSize" to "1", "upscale" to "1",
                "url" to path, "X-Plex-Token" to token,
            ),
        ).toString()
    }.getOrNull()

    /**
     * Fetches a listing page by page: all of it, or the first [limit] items. Plex needs both
     * `X-Plex-Container-Start` and `-Size` to page (Size alone is ignored).
     */
    private suspend fun <DTO> listing(
        item: KSerializer<DTO>, path: String, query: List<Pair<String, String>>, limit: Int? = null,
    ): Pair<List<DTO>, Int> {
        val items = mutableListOf<DTO>()
        val max = limit ?: Int.MAX_VALUE
        while (true) {
            val size = minOf(PAGE_SIZE, max - items.size)
            val url = base.plexUrl(
                path,
                query + listOf("X-Plex-Container-Start" to "${items.size}", "X-Plex-Container-Size" to "$size"),
            )
            val page = http.decode(
                http.request(PlexHttp.Method.GET, url, token), PlexResponse.serializer(item),
            ).container
            items += page.items
            val total = page.totalSize ?: items.size
            if (page.items.isEmpty() || items.size >= total || items.size >= max) return items to total
        }
    }

    companion object {
        /** Items per page when listing; Plex handles a few hundred comfortably. */
        const val PAGE_SIZE = 200
    }
}
