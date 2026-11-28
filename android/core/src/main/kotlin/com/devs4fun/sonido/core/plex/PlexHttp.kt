package com.devs4fun.sonido.core.plex

import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.json.Json
import kotlinx.serialization.serializer
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Headers.Companion.toHeaders
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** A request as the transport sees it. */
data class HttpRequest(
    val method: String,
    val url: HttpUrl,
    val headers: Map<String, String>,
    val timeoutMillis: Long = 15_000,
)

class HttpResponse(val status: Int, val body: ByteArray)

/** The network seam: production uses OkHttp, tests a stub. Throws [IOException] when unreachable. */
fun interface HttpTransport {
    suspend fun execute(request: HttpRequest): HttpResponse
}

/** OkHttp, one connection pool for the whole app. */
class OkHttpTransport(private val client: OkHttpClient = shared) : HttpTransport {
    override suspend fun execute(request: HttpRequest): HttpResponse {
        val body = if (request.method == "GET") null else ByteArray(0).toRequestBody()
        val call = client.newBuilder()
            .callTimeout(request.timeoutMillis, TimeUnit.MILLISECONDS)
            .build()
            .newCall(Request.Builder().url(request.url).method(request.method, body).headers(request.headers.toHeaders()).build())
        return suspendCancellableCoroutine { continuation ->
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = continuation.resumeWithException(e)
                override fun onResponse(call: Call, response: Response) {
                    val result = runCatching { response.use { HttpResponse(it.code, it.body.bytes()) } }
                    result.fold(continuation::resume, continuation::resumeWithException)
                }
            })
        }
    }

    companion object {
        val shared: OkHttpClient by lazy { OkHttpClient() }
    }
}

internal val plexJson = Json { ignoreUnknownKeys = true; explicitNulls = false }

/** Builds Plex requests (headers, token), sends them and maps failures to [PlexError]. */
internal class PlexHttp(val transport: HttpTransport, val clientInfo: PlexClientInfo) {
    enum class Method { GET, POST, PUT }

    fun request(method: Method, url: HttpUrl, token: String?, timeoutMillis: Long = 15_000) =
        HttpRequest(method.name, url, clientInfo.headers(token), timeoutMillis)

    /** Sends the request and returns the body of a 2xx response. */
    suspend fun send(request: HttpRequest): ByteArray {
        val response = try {
            transport.execute(request)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw PlexError.Unreachable
        }
        return when (response.status) {
            in 200..299 -> response.body
            401 -> throw PlexError.Unauthorized
            else -> throw PlexError.Http(response.status)
        }
    }

    suspend fun <T> decode(request: HttpRequest, deserializer: DeserializationStrategy<T>): T {
        val body = send(request)
        return withContext(Dispatchers.Default) {
            try {
                plexJson.decodeFromString(deserializer, body.decodeToString())
            } catch (e: IllegalArgumentException) { // SerializationException is one
                throw PlexError.Decoding(e.message ?: e.toString())
            }
        }
    }

    suspend inline fun <reified T> decode(request: HttpRequest): T = decode(request, serializer<T>())
}

/**
 * Resolves a Plex path (which may already carry a query, e.g. a `key`) against a server base URL
 * and appends extra query items. OkHttp percent-encodes `+`, so servers never read it as a space.
 */
internal fun HttpUrl.plexUrl(path: String, query: List<Pair<String, String>> = emptyList()): HttpUrl {
    val resolved = resolve(path) ?: throw PlexError.InvalidUrl
    return resolved.newBuilder().apply { query.forEach { (name, value) -> addQueryParameter(name, value) } }.build()
}

internal fun String.toPlexUrl(): HttpUrl = toHttpUrlOrNull() ?: throw PlexError.InvalidUrl
