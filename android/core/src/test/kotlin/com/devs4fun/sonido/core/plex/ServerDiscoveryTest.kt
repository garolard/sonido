package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.support.Fixture
import com.devs4fun.sonido.core.support.Reply
import com.devs4fun.sonido.core.support.RoutingTransport
import com.devs4fun.sonido.core.support.StubTransport
import com.devs4fun.sonido.core.support.query
import com.devs4fun.sonido.core.support.testInfo
import java.time.Instant
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

@DisplayName("Server discovery")
class ServerDiscoveryTest {
    companion object {
        const val NAS_ID = "a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
        const val LAN_HTTPS = "https://192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct:32400"

        internal fun discovery(transport: com.devs4fun.sonido.core.plex.HttpTransport) = ServerDiscovery(PlexHttp(transport, testInfo))

        internal suspend fun nas(): PlexServer = discovery(StubTransport(listOf(Reply.Ok(Fixture.data("plextv-resources")))))
            .server(NAS_ID, "account-token")

        /** Answers `/identity` as the NAS for the given hosts and fails everything else. */
        fun answering(hosts: Set<String>, identity: ByteArray) = RoutingTransport { request ->
            when {
                request.url.encodedPath != "/identity" -> Reply.Status(404)
                request.url.host in hosts -> Reply.Ok(identity)
                else -> Reply.Failure
            }
        }
    }

    @Test
    fun listsOwnedThenSharedServersButNoClients() = runTest {
        val transport = StubTransport(listOf(Reply.Ok(Fixture.data("plextv-resources"))))
        val servers = discovery(transport).servers("account-token")
        assertEquals(listOf("Home NAS", "Shared Server"), servers.map { it.name }) // the Plexamp client is left out
        assertEquals(listOf(true, false), servers.map { it.isOwned })
        assertEquals(listOf(null, "friend-user"), servers.map { it.owner })
        assertTrue(servers.all { it.isOnline })
        assertEquals(NAS_ID, servers[0].id)
        assertEquals(Instant.parse("2026-11-25T21:20:30Z"), servers[0].lastSeen)
        val request = transport.recorded.first()
        assertEquals("account-token", request.headers["X-Plex-Token"])
        assertEquals("1", request.query("includeHttps"))
    }

    @Test
    fun findsASharedServerByID() = runTest {
        val server = discovery(StubTransport(listOf(Reply.Ok(Fixture.data("plextv-resources")))))
            .server("b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2", "t")
        assertEquals("Shared Server", server.name)
        assertNotNull(server.resource.accessToken)
    }

    @Test
    fun noServerWithThatID() = runTest {
        assertThrows<PlexError.NoServer> {
            discovery(StubTransport(listOf(Reply.Ok(Fixture.data("plextv-resources"))))).server("gone", "t")
        }
    }

    @Test
    fun candidatesAreRankedLocalHTTPSFirstRelayLast() = runTest {
        val candidates = ServerDiscovery.candidates(nas().resource)
        assertEquals(candidates.map { it.rank }.sorted(), candidates.map { it.rank })
        assertTrue(candidates.first().url.startsWith("https://"))
        assertTrue(candidates.any { it.url == "http://192.168.0.10:32400" && it.rank == 1 })
        assertEquals(3, candidates.last().rank)
        assertEquals(1, candidates.count { it.rank == 2 }) // the single remote, non-relay address
    }

    @Test
    fun connectsToTheLANAddressThatAnswers() = runTest {
        val transport = answering(setOf("192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct"), Fixture.data("identity"))
        val connection = discovery(transport).connect(nas())
        assertEquals(LAN_HTTPS, connection.baseUrl)
        assertEquals(NAS_ID, connection.machineIdentifier)
        assertEquals("REDACTED-accessToken", connection.accessToken)
        assertEquals("Home NAS", connection.name)
    }

    @Test
    fun prefersLocalEvenWhenRemoteAlsoAnswers() = runTest {
        val transport = answering(
            setOf(
                "192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct",
                "198-51-100-20.0123456789abcdef0123456789abcdef.plex.direct",
            ),
            Fixture.data("identity"),
        )
        assertEquals(LAN_HTTPS, discovery(transport).connect(nas()).baseUrl)
    }

    @Test
    fun fallsBackToPlainHTTPWhenPlexDirectIsBlocked() = runTest {
        val transport = answering(setOf("192.168.0.10"), Fixture.data("identity"))
        assertEquals("http://192.168.0.10:32400", discovery(transport).connect(nas()).baseUrl)
    }

    @Test
    fun ignoresAServerThatIsntOurs() = runTest {
        // Something answers on the LAN IP, but it's a different Plex server.
        val other = Fixture.editingContainer("identity") { it["machineIdentifier"] = "someone-else" }
        val transport = answering(setOf("192.168.0.10"), other)
        assertThrows<PlexError.ServerUnreachable> { discovery(transport).connect(nas()) }
    }
}
