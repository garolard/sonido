package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.support.Fixture
import com.devs4fun.sonido.core.support.Reply
import com.devs4fun.sonido.core.support.StubTransport
import com.devs4fun.sonido.core.support.testInfo
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

@DisplayName("Plex PIN sign-in")
class PlexAuthTest {
    companion object {
        /** The real "pending" poll response with an auth token filled in, as plex.tv sends it once linked. */
        fun linkedPIN() = Fixture.replacing("plextv-pin-pending", "authToken" to "account-token")
        val pin = PlexPIN(id = 1, code = "ABCD", expiresAt = Instant.MAX)

        internal fun auth(transport: StubTransport, now: Instant = Instant.MIN, sleeps: MutableList<Long>? = null) = PlexAuth(
            http = PlexHttp(transport, testInfo), now = { now }, sleep = { sleeps?.add(it) },
        )
    }

    @Test
    fun createPINDecodesRealResponse() = runTest {
        val transport = StubTransport(listOf(Reply.Ok(Fixture.data("plextv-pin-created"))))
        val pin = auth(transport).createPIN()
        assertEquals(4, pin.code.length)
        assertTrue(pin.expiresAt > Instant.ofEpochSecond(1_700_000_000))
        val request = transport.recorded.first()
        assertEquals("POST", request.method)
        assertEquals("https://plex.tv/api/v2/pins", request.url.toString())
        assertEquals("test-client", request.headers["X-Plex-Client-Identifier"])
        assertNull(request.headers["X-Plex-Token"])
    }

    @Test
    fun pollsUntilLinked() = runTest {
        val pending = Fixture.data("plextv-pin-pending")
        val transport = StubTransport(listOf(Reply.Ok(pending), Reply.Ok(pending), Reply.Ok(linkedPIN())))
        val sleeps = mutableListOf<Long>()
        assertEquals("account-token", auth(transport, sleeps = sleeps).waitForToken(pin))
        assertEquals(3, transport.recorded.size)
        assertEquals(2, sleeps.size)
        assertTrue(transport.recorded.all { it.url.encodedPath == "/api/v2/pins/1" })
    }

    @Test
    fun keepsWaitingThroughNetworkBlips() = runTest {
        val transport = StubTransport(listOf(Reply.Failure, Reply.Ok(linkedPIN())))
        assertEquals("account-token", auth(transport).waitForToken(pin))
    }

    @Test
    fun expiredPINStopsWithoutPolling() = runTest {
        val transport = StubTransport(emptyList())
        val expired = PlexPIN(1, "ABCD", Instant.EPOCH)
        assertThrows<PlexError.PinExpired> { auth(transport, now = Instant.now()).waitForToken(expired) }
        assertTrue(transport.recorded.isEmpty())
    }

    @Test
    fun forgottenPINIsExpired() = runTest {
        assertThrows<PlexError.PinExpired> { auth(StubTransport(listOf(Reply.Status(404)))).waitForToken(pin) }
    }

    @Test
    fun cancellingStopsPolling() = runTest {
        val pending = Fixture.data("plextv-pin-pending")
        val auth = PlexAuth(
            http = PlexHttp(StubTransport(List(10) { Reply.Ok(pending) }), testInfo),
            now = { Instant.MIN }, sleep = { throw CancellationException("cancelled") },
        )
        assertThrows<CancellationException> { auth.waitForToken(pin) }
    }
}
