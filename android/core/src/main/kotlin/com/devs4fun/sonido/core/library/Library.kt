package com.devs4fun.sonido.core.library

import com.devs4fun.sonido.core.model.LoadState
import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.model.Track
import com.devs4fun.sonido.core.plex.PlexError
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** What the stores need from a library: `PlexClient`, or a stub in tests and previews. Browse subset so far. */
interface LibraryService {
    suspend fun favorites(section: MusicSection): List<Track>
}

/** The Favorites screen's data: the hearted tracks. Port of SonidoKit's `FavoritesStore` (no heart toggling yet). */
class FavoritesStore(private val library: LibraryService, private val section: MusicSection) {
    private val _tracks = MutableStateFlow<List<Track>>(emptyList())
    /** Favorites as last loaded, most recently hearted first. */
    val tracks: StateFlow<List<Track>> = _tracks.asStateFlow()

    private val _state = MutableStateFlow<LoadState>(LoadState.Idle)
    val state: StateFlow<LoadState> = _state.asStateFlow()

    /** Every hearted track id. */
    private var favoriteIds: Set<String> = emptySet()

    val isEmpty: Boolean get() = state.value == LoadState.Loaded && tracks.value.isEmpty()

    /** Loads (or reloads) favorites. Existing rows stay on screen while refreshing. */
    suspend fun refresh() {
        if (_tracks.value.isEmpty()) _state.value = LoadState.Loading
        try {
            val fresh = library.favorites(section)
            _tracks.value = fresh
            favoriteIds = fresh.mapTo(HashSet()) { it.id }
            _state.value = LoadState.Loaded
        } catch (e: PlexError) {
            _state.value = LoadState.Failed(e)
        }
    }

    fun isFavorite(track: Track): Boolean = track.id in favoriteIds

    /** How many tracks are hearted right now. */
    val favoriteCount: Int get() = favoriteIds.size
}
