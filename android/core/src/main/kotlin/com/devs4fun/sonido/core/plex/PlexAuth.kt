package com.devs4fun.sonido.core.plex

import java.time.Instant
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.serialization.Serializable
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl

/** A sign-in code the user enters at plex.tv/link. */
data class PlexPIN(val id: Long, val code: String, val expiresAt: Instant) {
    companion object {
        const val LINK_URL = "https://plex.tv/link"
    }
}

@Serializable
internal data class PlexPINDTO(val id: Long, val code: String, val expiresAt: String, val authToken: String? = null)

/** Plex's PIN ("link code") sign-in: no password ever touches the app. */
internal class PlexAuth(
    val http: PlexHttp,
    private val plexTV: HttpUrl = "https://plex.tv".toHttpUrl(),
    private val pollIntervalMillis: Long = 2_000,
    private val now: () -> Instant = Instant::now,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    suspend fun createPIN(): PlexPIN {
        val dto = http.decode<PlexPINDTO>(http.request(PlexHttp.Method.POST, plexTV.plexUrl("/api/v2/pins"), token = null))
        return PlexPIN(dto.id, dto.code, dto.expiresAt.toInstant())
    }

    /**
     * Polls until the user enters the code (returns the account token), the code expires, or the
     * coroutine is cancelled.
     */
    suspend fun waitForToken(pin: PlexPIN): String {
        val url = plexTV.plexUrl("/api/v2/pins/${pin.id}")
        while (true) {
            currentCoroutineContext().ensureActive()
            if (now() >= pin.expiresAt) throw PlexError.PinExpired
            val dto = try {
                http.decode<PlexPINDTO>(http.request(PlexHttp.Method.GET, url, token = null))
            } catch (e: PlexError.Unreachable) {
                // A dropped poll isn't fatal: keep waiting until the code expires.
                sleep(pollIntervalMillis)
                continue
            } catch (e: PlexError.Http) {
                if (e.statusCode == 404) throw PlexError.PinExpired // plex.tv forgets expired PINs
                throw e
            }
            dto.authToken?.takeIf { it.isNotEmpty() }?.let { return it }
            sleep(pollIntervalMillis)
        }
    }
}

internal fun String.toInstant(): Instant =
    try { Instant.parse(this) } catch (e: java.time.format.DateTimeParseException) { throw PlexError.Decoding(this) }
