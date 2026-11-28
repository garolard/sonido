package com.devs4fun.sonido.core.account

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.HttpTransport
import com.devs4fun.sonido.core.plex.PlexAuthTest
import com.devs4fun.sonido.core.plex.ServerConnection
import com.devs4fun.sonido.core.plex.ServerDiscoveryTest
import com.devs4fun.sonido.core.support.Fixture
import com.devs4fun.sonido.core.support.Reply
import com.devs4fun.sonido.core.support.RoutingTransport
import com.devs4fun.sonido.core.support.StubTransport
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test

@DisplayName("Account and session")
class AccountTest {
    companion object {
        val saved = ServerConnection(
            "Home NAS", ServerDiscoveryTest.NAS_ID, "https://old-address.plex.direct:32400", "server-token",
        )
        val musica = MusicSection("3", "Música")
        const val SHARED_ID = "b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2"

        fun session(account: AccountStore, transport: HttpTransport) = SessionService(account, "Test", transport)
        fun account() = AccountStore(InMemorySecureStore())
    }

    @Test
    fun clientIdentifierIsStableAndSurvivesSignOut() {
        val account = account()
        val id = account.clientIdentifier
        assertEquals(id, account.clientIdentifier)
        account.accountToken = "t"
        assertTrue(account.isSignedIn)
        account.server = saved
        account.musicSection = musica
        account.signOut()
        assertFalse(account.isSignedIn)
        assertNull(account.accountToken)
        assertNull(account.server)
        assertNull(account.musicSection)
        assertEquals(id, account.clientIdentifier)
    }

    @Test
    fun serverAndLibraryRoundTrip() {
        val account = account()
        account.server = saved
        account.musicSection = musica
        assertEquals(saved, account.server)
        assertEquals(musica, account.musicSection)
    }

    @Test
    fun aNewAddressKeepsTheLibraryAnotherServerForgetsIt() {
        val account = account()
        account.server = saved
        account.musicSection = musica
        account.server = saved.copy(baseUrl = "http://192.168.0.10:32400")
        assertEquals(musica, account.musicSection)
        account.server = ServerConnection("Shared Server", "b2", "https://b2.plex.direct", "other")
        assertNull(account.musicSection)
    }

    @Test
    fun restoreWithoutSignInIsNil() = runTest {
        val transport = StubTransport(emptyList())
        assertNull(session(account(), transport).restoreSession())
        assertTrue(transport.recorded.isEmpty())
    }

    @Test
    fun restoreReusesSavedAddressWhenItAnswers() = runTest {
        val account = account()
        account.accountToken = "account-token"
        account.server = saved
        val transport = ServerDiscoveryTest.answering(setOf("old-address.plex.direct"), Fixture.data("identity"))
        assertEquals(saved, session(account, transport).restoreSession())
        assertEquals(1, transport.recorded.size) // only the identity probe, no plex.tv call
    }

    @Test
    fun restoreRediscoversWhenSavedAddressIsGone() = runTest {
        val account = account()
        account.accountToken = "account-token"
        account.server = saved
        val resources = Fixture.data("plextv-resources")
        val identity = Fixture.data("identity")
        val transport = RoutingTransport { request ->
            when (request.url.host to request.url.encodedPath) {
                "plex.tv" to "/api/v2/resources" -> Reply.Ok(resources)
                "192.168.0.10" to "/identity" -> Reply.Ok(identity)
                else -> Reply.Failure
            }
        }
        val restored = session(account, transport).restoreSession()
        assertEquals("http://192.168.0.10:32400", restored?.baseUrl)
        assertEquals(restored, account.server)
    }

    @Test
    fun restoreFindsASharedServerByIDNotTheOwnedOne() = runTest {
        val account = account()
        account.accountToken = "account-token"
        account.server = ServerConnection("Shared Server", SHARED_ID, "https://gone.plex.direct:32400", "server-token")
        account.musicSection = musica
        val resources = Fixture.data("plextv-resources")
        val sharedIdentity = Fixture.editingContainer("identity") { it["machineIdentifier"] = SHARED_ID }
        val transport = RoutingTransport { request ->
            when {
                request.url.host == "plex.tv" && request.url.encodedPath == "/api/v2/resources" -> Reply.Ok(resources)
                request.url.encodedPath == "/identity" && request.url.host != "gone.plex.direct" -> Reply.Ok(sharedIdentity)
                else -> Reply.Failure
            }
        }
        val restored = session(account, transport).restoreSession()
        assertEquals("Shared Server", restored?.name)
        assertEquals(restored, account.server)
        assertEquals(musica, account.musicSection) // same server, new address
    }

    @Test
    fun restoreForgetsAServerTheAccountLost() = runTest {
        val account = account()
        account.accountToken = "account-token"
        account.server = ServerConnection("Unshared", "zz", "https://gone.plex.direct", "server-token")
        account.musicSection = musica
        val resources = Fixture.data("plextv-resources")
        val transport = RoutingTransport { if (it.url.host == "plex.tv") Reply.Ok(resources) else Reply.Failure }
        assertNull(session(account, transport).restoreSession())
        assertNull(account.server)
        assertNull(account.musicSection)
        assertTrue(account.isSignedIn)
    }

    @Test
    fun completeSignInSavesOnlyTheToken() = runTest {
        val account = account()
        val linked = PlexAuthTest.linkedPIN()
        val transport = RoutingTransport { if (it.url.encodedPath == "/api/v2/pins/1") Reply.Ok(linked) else Reply.Failure }
        session(account, transport).completeSignIn(PlexAuthTest.pin)
        assertEquals("account-token", account.accountToken)
        assertNull(account.server)
        assertTrue(account.isSignedIn)
    }

    @Test
    fun listsServersConnectsAndChooses() = runTest {
        val account = account()
        account.accountToken = "account-token"
        val resources = Fixture.data("plextv-resources")
        val identity = Fixture.data("identity")
        val sections = Fixture.data("sections")
        val lan = "192-168-0-10.0123456789abcdef0123456789abcdef.plex.direct"
        val transport = RoutingTransport { request ->
            when (request.url.host to request.url.encodedPath) {
                "plex.tv" to "/api/v2/resources" -> Reply.Ok(resources)
                lan to "/identity" -> Reply.Ok(identity)
                lan to "/library/sections" -> Reply.Ok(sections)
                else -> Reply.Failure
            }
        }
        val session = session(account, transport)
        val servers = session.servers()
        assertEquals(listOf("Home NAS", "Shared Server"), servers.map { it.name })
        val server = session.connect(servers[0])
        assertEquals(ServerDiscoveryTest.LAN_HTTPS, server.baseUrl)
        assertNull(account.server) // connecting saves nothing
        val libraries = session.musicSections(server)
        assertEquals(listOf(musica), libraries) // Audiolibros is hidden
        session.choose(server, libraries[0])
        assertEquals(server, account.server)
        assertEquals(musica, account.musicSection)
    }
}
