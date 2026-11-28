package com.devs4fun.sonido.core.support

import com.devs4fun.sonido.core.plex.HttpRequest
import com.devs4fun.sonido.core.plex.HttpResponse
import com.devs4fun.sonido.core.plex.HttpTransport
import com.devs4fun.sonido.core.plex.PlexClient
import com.devs4fun.sonido.core.plex.PlexClientInfo
import java.io.IOException
import java.net.SocketTimeoutException
import java.util.Collections
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject

/** Real Plex responses captured with `scripts/plex.sh` (tokens redacted), shared with the Swift tests. */
object Fixture {
    fun data(name: String, ext: String = "json"): ByteArray =
        requireNotNull(Fixture::class.java.getResource("/$name.$ext")) { "no fixture $name.$ext" }.readBytes()

    /** A fixture's JSON with [edit] applied to its `MediaContainer` (e.g. another machine id). */
    fun editingContainer(name: String, edit: (MutableMap<String, Any?>) -> Unit): ByteArray {
        val json = Json.parseToJsonElement(data(name).decodeToString()).jsonObject
        val container = json.getValue("MediaContainer").jsonObject.toMutableMap<String, Any?>()
        edit(container)
        val rebuilt = JsonObject(json + ("MediaContainer" to JsonObject(container.mapValues { (_, v) -> v.toJson() })))
        return rebuilt.toString().encodeToByteArray()
    }

    /** A real fixture cut down to [range] of its `Metadata` items, with `totalSize` overridden. */
    fun slicing(name: String, range: IntRange, totalSize: Int): ByteArray = editingContainer(name) { container ->
        val items = (container["Metadata"] as JsonArray).let { all -> all.filterIndexed { i, _ -> i in range } }
        container["Metadata"] = JsonArray(items)
        container["size"] = items.size
        container["totalSize"] = totalSize
    }

    /** A JSON object fixture with fields replaced (e.g. a PIN with its token filled in). */
    fun replacing(name: String, vararg fields: Pair<String, Any?>): ByteArray {
        val json = Json.parseToJsonElement(data(name).decodeToString()).jsonObject
        return JsonObject(json + fields.map { (k, v) -> k to v.toJson() }).toString().encodeToByteArray()
    }

    private fun Any?.toJson(): kotlinx.serialization.json.JsonElement = when (this) {
        is kotlinx.serialization.json.JsonElement -> this
        null -> kotlinx.serialization.json.JsonNull
        is Number -> JsonPrimitive(this)
        is Boolean -> JsonPrimitive(this)
        else -> JsonPrimitive(toString())
    }

    @Suppress("unused")
    private fun JsonObject.items() = getValue("Metadata").jsonArray
}

sealed interface Reply {
    data class Ok(val body: ByteArray) : Reply
    data class Status(val code: Int) : Reply
    /** The network failed (offline, timeout). */
    data object Failure : Reply

    fun answer(): HttpResponse = when (this) {
        is Ok -> HttpResponse(200, body)
        is Status -> HttpResponse(code, ByteArray(0))
        Failure -> throw SocketTimeoutException("stub")
    }
}

/** Records requests and answers them in order from a script of canned responses. */
class StubTransport(replies: List<Reply>) : HttpTransport {
    private val replies = ArrayDeque(replies)
    val recorded: MutableList<HttpRequest> = Collections.synchronizedList(mutableListOf())

    override suspend fun execute(request: HttpRequest): HttpResponse {
        val reply = synchronized(this) {
            recorded += request
            replies.removeFirstOrNull() ?: Reply.Status(500)
        }
        return reply.answer()
    }
}

/** Answers each request from a function, so tests can respond per URL (e.g. per server address). */
class RoutingTransport(private val route: (HttpRequest) -> Reply) : HttpTransport {
    val recorded: MutableList<HttpRequest> = Collections.synchronizedList(mutableListOf())

    override suspend fun execute(request: HttpRequest): HttpResponse {
        recorded += request
        return route(request).answer()
    }
}

fun HttpRequest.query(name: String): String? = url.queryParameter(name)

val testInfo = PlexClientInfo(identifier = "test-client", deviceName = "Test")

fun stubbedClient(transport: HttpTransport) = PlexClient(
    baseUrl = "http://192.168.1.10:32400", token = "test-token",
    clientInfo = PlexClientInfo(identifier = "test-client", deviceName = "Test Device"), transport = transport,
)

@Suppress("unused")
private val keepIOException = IOException::class
