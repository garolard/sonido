package com.devs4fun.sonido.core.plex

import java.text.Collator
import java.time.Instant
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl

/** The server Sonido talks to, as chosen and saved after sign-in. */
@Serializable
data class ServerConnection(
    val name: String,
    val machineIdentifier: String,
    /** As Plex lists it, e.g. `https://192-168-0-10.….plex.direct:32400` (no trailing slash). */
    val baseUrl: String,
    /** Server access token (from plex.tv resources). Used for every server request. */
    val accessToken: String,
)

@Serializable
internal data class PlexResourceDTO(
    val name: String,
    val clientIdentifier: String,
    val provides: String,
    val owned: Boolean? = null,
    /** The owner's username, for servers shared with this account. */
    val sourceTitle: String? = null,
    /** Whether plex.tv hears from the server right now. Can lag behind reality. */
    val presence: Boolean? = null,
    val lastSeenAt: String? = null,
    val accessToken: String? = null,
    val connections: List<Connection>? = null,
) {
    @Serializable
    data class Connection(
        @SerialName("protocol") val protocol: String,
        val address: String,
        val port: Int,
        val uri: String,
        val local: Boolean,
        val relay: Boolean,
    )

    val isServer: Boolean get() = provides.split(",").contains("server")
}

@Serializable
internal data class PlexIdentityDTO(@SerialName("MediaContainer") val container: Container) {
    @Serializable
    data class Container(val machineIdentifier: String)
}

/** A Plex Media Server the account can use: its own, or one shared with it. */
class PlexServer internal constructor(internal val resource: PlexResourceDTO) {
    /** The server's machine identifier. */
    val id: String = resource.clientIdentifier
    val name: String = resource.name
    /** Who shared it; null for the account's own servers. */
    val owner: String? = resource.sourceTitle
    val isOwned: Boolean = resource.owned == true
    /** plex.tv's last word on whether the server is up. It can be stale, so offline servers may still be tried. */
    val isOnline: Boolean = resource.presence ?: false
    val lastSeen: Instant? = resource.lastSeenAt?.let { runCatching { Instant.parse(it) }.getOrNull() }

    /** For tests and previews: a server with no addresses. */
    constructor(id: String, name: String, owner: String? = null, isOnline: Boolean = true, lastSeen: Instant? = null) :
        this(
            PlexResourceDTO(
                name = name, clientIdentifier = id, provides = "server", owned = owner == null, sourceTitle = owner,
                presence = isOnline, lastSeenAt = lastSeen?.toString(),
            ),
        )

    override fun equals(other: Any?) = other is PlexServer && other.id == id && other.name == name &&
        other.owner == owner && other.isOnline == isOnline

    override fun hashCode() = id.hashCode()
    override fun toString() = "PlexServer($id, $name)"
}

/** Finds the user's servers via plex.tv and picks the best address that actually answers. */
internal class ServerDiscovery(
    private val http: PlexHttp,
    private val plexTV: HttpUrl = "https://plex.tv".toHttpUrl(),
    private val probeTimeoutMillis: Long = 4_000,
) {
    /** A server address to try, best first: local HTTPS → local HTTP → remote → relay. */
    data class Candidate(val url: String, val rank: Int)

    /** Every server the account can use: its own first, then shared ones, each group by name. */
    suspend fun servers(accountToken: String): List<PlexServer> {
        val url = plexTV.plexUrl("/api/v2/resources", listOf("includeHttps" to "1", "includeRelay" to "1"))
        val resources = http.decode<List<PlexResourceDTO>>(http.request(PlexHttp.Method.GET, url, accountToken))
        val byName = Collator.getInstance().apply { strength = Collator.SECONDARY }
        return resources.filter { it.isServer }.map(::PlexServer)
            .sortedWith(compareBy<PlexServer> { !it.isOwned }.thenBy(byName) { it.name })
    }

    /**
     * The server with this machine identifier as plex.tv lists it now (its addresses may have
     * changed). [PlexError.NoServer] when the account can't use it any more.
     */
    suspend fun server(id: String, accountToken: String): PlexServer =
        servers(accountToken).firstOrNull { it.id == id } ?: throw PlexError.NoServer

    /**
     * Probes every candidate in parallel and returns the best-ranked one that answers as the right
     * server. Returns as soon as no pending candidate could beat the best answer so far.
     */
    suspend fun connect(server: PlexServer): ServerConnection {
        val resource = server.resource
        val token = resource.accessToken ?: throw PlexError.Unauthorized
        val candidates = candidates(resource)
        val best = coroutineScope {
            val answers = Channel<Pair<Candidate, Boolean>>(Channel.UNLIMITED)
            val probes = candidates.map { candidate ->
                launch { answers.send(candidate to probe(candidate.url, token, resource.clientIdentifier)) }
            }
            val pending = candidates.toMutableList()
            var best: Candidate? = null
            repeat(candidates.size) {
                val (candidate, ok) = answers.receive()
                pending.removeAll { it == candidate }
                if (ok && (best?.let { candidate.rank < it.rank } ?: true)) best = candidate
                val found = best
                if (found != null && pending.all { it.rank >= found.rank }) {
                    probes.forEach { it.cancel() }
                    return@coroutineScope found
                }
            }
            best
        } ?: throw PlexError.ServerUnreachable
        return ServerConnection(resource.name, resource.clientIdentifier, best.url, token)
    }

    /** True if [url] answers `/identity` as the server we expect. */
    suspend fun probe(url: String, token: String, expecting: String): Boolean = try {
        val request = http.request(PlexHttp.Method.GET, url.toPlexUrl().plexUrl("/identity"), token, probeTimeoutMillis)
        http.decode<PlexIdentityDTO>(request).container.machineIdentifier == expecting
    } catch (e: PlexError) {
        false
    }

    companion object {
        fun candidates(server: PlexResourceDTO): List<Candidate> = buildList {
            for (connection in server.connections.orEmpty()) {
                if (runCatching { connection.uri.toHttpUrl() }.isFailure) continue
                when {
                    connection.relay -> add(Candidate(connection.uri, 3))
                    connection.local -> {
                        add(Candidate(connection.uri, 0))
                        // Plain-HTTP fallback in case plex.direct DNS is blocked by the router.
                        add(Candidate("http://${connection.address}:${connection.port}", 1))
                    }
                    else -> add(Candidate(connection.uri, 2))
                }
            }
        }.sortedBy { it.rank }
    }
}
