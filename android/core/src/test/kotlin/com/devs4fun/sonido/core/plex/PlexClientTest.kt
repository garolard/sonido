package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.support.Fixture
import com.devs4fun.sonido.core.support.Reply
import com.devs4fun.sonido.core.support.StubTransport
import com.devs4fun.sonido.core.support.query
import com.devs4fun.sonido.core.support.stubbedClient
import kotlinx.coroutines.test.runTest
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

@DisplayName("PlexClient")
class PlexClientTest {
    private val musica = MusicSection("3", "Música")

    @Test
    fun musicSectionsKeepsOnlyMusicLibraries() = runTest {
        val sections = stubbedClient(StubTransport(listOf(Reply.Ok(Fixture.data("sections"))))).musicSections()
        assertEquals(setOf("Música", "Audiolibros"), sections.map { it.title }.toSet())
    }

    @Test
    fun favoritesRequestUsesPlexHeartRule() = runTest {
        val transport = StubTransport(listOf(Reply.Ok(Fixture.data("favorites-items"))))
        val tracks = stubbedClient(transport).favorites(musica)
        assertEquals(13, tracks.size)

        val request = transport.recorded.first()
        assertEquals("GET", request.method)
        assertEquals("/library/sections/3/all", request.url.encodedPath)
        assertEquals("10", request.query("type"))
        assertEquals("4", request.query("userRating>>"))
        assertEquals("lastRatedAt:desc", request.query("sort"))
        assertTrue(request.url.toString().contains("userRating%3E%3E=4"))
        assertEquals("test-token", request.headers["X-Plex-Token"])
        assertEquals("test-client", request.headers["X-Plex-Client-Identifier"])
        assertEquals("application/json", request.headers["Accept"])
    }

    @Test
    fun favoritesFetchesEveryPage() = runTest {
        val transport = StubTransport(
            listOf(
                Reply.Ok(Fixture.slicing("favorites-items", 0..<5, totalSize = 13)),
                Reply.Ok(Fixture.slicing("favorites-items", 5..<10, totalSize = 13)),
                Reply.Ok(Fixture.slicing("favorites-items", 10..<13, totalSize = 13)),
            ),
        )
        assertEquals(13, stubbedClient(transport).favorites(musica).size)
        assertEquals(listOf("0", "5", "10"), transport.recorded.map { it.query("X-Plex-Container-Start") })
    }

    @Test
    fun favoritesStopsOnEmptyPage() = runTest {
        // Server claims more items than it returns: must not loop forever.
        val transport = StubTransport(
            listOf(
                Reply.Ok(Fixture.slicing("favorites-items", 0..<3, totalSize = 50)),
                Reply.Ok(Fixture.slicing("favorites-items", 0..<0, totalSize = 50)),
            ),
        )
        assertEquals(3, stubbedClient(transport).favorites(musica).size)
    }

    @Test
    fun errorsAreMapped() = runTest {
        assertThrows<PlexError.Unauthorized> { stubbedClient(StubTransport(listOf(Reply.Status(401)))).favorites(musica) }
        val http = assertThrows<PlexError.Http> { stubbedClient(StubTransport(listOf(Reply.Status(500)))).favorites(musica) }
        assertEquals(500, http.statusCode)
        assertThrows<PlexError.Unreachable> { stubbedClient(StubTransport(listOf(Reply.Failure))).favorites(musica) }
        assertThrows<PlexError.Decoding> {
            stubbedClient(StubTransport(listOf(Reply.Ok("<xml/>".encodeToByteArray())))).favorites(musica)
        }
    }

    @Test
    fun streamAndArtworkURLs() {
        val art = stubbedClient(StubTransport(emptyList())).artworkUrl("/library/metadata/10652/thumb/1793761300", 600)!!.toHttpUrl()
        assertEquals("/photo/:/transcode", art.encodedPath)
        assertEquals("/library/metadata/10652/thumb/1793761300", art.queryParameter("url"))
        assertEquals("600", art.queryParameter("width"))
    }
}
