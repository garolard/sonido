package com.devs4fun.sonido.core.library

import com.devs4fun.sonido.core.model.LoadState
import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.model.Track
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexResponse
import com.devs4fun.sonido.core.plex.PlexTrackDTO
import com.devs4fun.sonido.core.plex.plexJson
import com.devs4fun.sonido.core.plex.toTrack
import com.devs4fun.sonido.core.support.Fixture
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test

/** Library stub backed by the real fixtures. */
class StubLibrary(var favoritesResult: Result<List<Track>>) : LibraryService {
    override suspend fun favorites(section: MusicSection): List<Track> = favoritesResult.getOrThrow()

    companion object {
        fun realFavorites(): List<Track> = plexJson
            .decodeFromString<PlexResponse<PlexTrackDTO>>(Fixture.data("favorites-items").decodeToString())
            .container.items.map { it.toTrack() }
    }
}

@DisplayName("Favorites store")
class FavoritesStoreTest {
    private val musica = MusicSection("3", "Música")

    @Test
    fun loadsRealFavorites() = runTest {
        val store = FavoritesStore(StubLibrary(Result.success(StubLibrary.realFavorites())), musica)
        assertEquals(LoadState.Idle, store.state.value)
        store.refresh()
        assertEquals(LoadState.Loaded, store.state.value)
        assertEquals(13, store.tracks.value.size)
        assertFalse(store.isEmpty)
    }

    @Test
    fun emptyLibrary() = runTest {
        val store = FavoritesStore(StubLibrary(Result.success(emptyList())), musica)
        store.refresh()
        assertTrue(store.isEmpty)
    }

    @Test
    fun failedRefreshKeepsExistingRows() = runTest {
        val library = StubLibrary(Result.success(StubLibrary.realFavorites()))
        val store = FavoritesStore(library, musica)
        store.refresh()
        library.favoritesResult = Result.failure(PlexError.Unreachable)
        store.refresh()
        assertEquals(LoadState.Failed(PlexError.Unreachable), store.state.value)
        assertEquals(13, store.tracks.value.size)
    }

    @Test
    fun trackHeartedElsewhereShowsAfterRefresh() = runTest {
        val all = StubLibrary.realFavorites()
        val library = StubLibrary(Result.success(all.drop(1)))
        val store = FavoritesStore(library, musica)
        store.refresh()
        assertFalse(store.isFavorite(all[0]))
        library.favoritesResult = Result.success(all) // hearted in Plexamp meanwhile
        store.refresh()
        assertTrue(store.isFavorite(all[0]))
    }
}
