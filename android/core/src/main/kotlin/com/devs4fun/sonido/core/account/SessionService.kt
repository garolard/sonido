package com.devs4fun.sonido.core.account

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.HttpTransport
import com.devs4fun.sonido.core.plex.OkHttpTransport
import com.devs4fun.sonido.core.plex.PlexAuth
import com.devs4fun.sonido.core.plex.PlexClient
import com.devs4fun.sonido.core.plex.PlexClientInfo
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexHttp
import com.devs4fun.sonido.core.plex.PlexPIN
import com.devs4fun.sonido.core.plex.PlexServer
import com.devs4fun.sonido.core.plex.ServerConnection
import com.devs4fun.sonido.core.plex.ServerDiscovery

/** Sign-in, sign-out and reconnecting on launch. The app layer drives this from its UI. */
class SessionService internal constructor(
    val account: AccountStore,
    private val auth: PlexAuth,
    private val discovery: ServerDiscovery,
) : ServerSetupService {

    constructor(account: AccountStore, deviceName: String, transport: HttpTransport = OkHttpTransport()) :
        this(account, PlexHttp(transport, PlexClientInfo(account.clientIdentifier, deviceName)))

    private constructor(account: AccountStore, http: PlexHttp) : this(account, PlexAuth(http), ServerDiscovery(http))

    val clientInfo: PlexClientInfo get() = auth.http.clientInfo

    /** Step 1 of sign-in: a code to show the user. */
    suspend fun startSignIn(): PlexPIN = auth.createPIN()

    /** Step 2: waits for the code to be entered and saves the account token. The server and library are chosen next. */
    suspend fun completeSignIn(pin: PlexPIN) {
        account.accountToken = auth.waitForToken(pin)
    }

    /** Every server the account can use, its own first. */
    override suspend fun servers(): List<PlexServer> =
        discovery.servers(account.accountToken ?: throw PlexError.Unauthorized)

    /** Finds an address of [server] that answers. Saves nothing. */
    override suspend fun connect(server: PlexServer): ServerConnection = discovery.connect(server)

    /** The server's music libraries, without the ones that aren't music (Audiobooks). */
    override suspend fun musicSections(server: ServerConnection): List<MusicSection> =
        client(server).musicSections().filter { it.title !in MusicSection.excludedTitles }

    /** Saves the server and library to use from now on. */
    fun choose(server: ServerConnection, section: MusicSection) {
        account.server = server
        account.musicSection = section
    }

    /**
     * On launch and when reconnecting: reuse the saved address if it still answers, otherwise ask
     * plex.tv where that same server is now (its IP may have changed). Null when there's no saved
     * server, or the account can't use it any more (then it's forgotten, so the user picks again).
     */
    suspend fun restoreSession(): ServerConnection? {
        val token = account.accountToken ?: return null
        val saved = account.server ?: return null
        if (discovery.probe(saved.baseUrl, saved.accessToken, saved.machineIdentifier)) return saved
        val server = try {
            discovery.server(saved.machineIdentifier, token)
        } catch (e: PlexError.NoServer) {
            account.server = null
            return null
        }
        return discovery.connect(server).also { account.server = it }
    }

    fun signOut() = account.signOut()

    /** A client for the connected server. */
    fun client(server: ServerConnection) =
        PlexClient(server.baseUrl, server.accessToken, clientInfo, auth.http.transport)
}
