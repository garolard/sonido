package com.devs4fun.sonido.core.plex

/**
 * Every failure that can come out of talking to Plex, in a form the UI can act on. Port of
 * SonidoKit's `PlexError`. There's no `cancelled` case: cancelling a coroutine throws Kotlin's
 * own `CancellationException`, which callers let through.
 */
sealed class PlexError(message: String) : Exception(message) {
    /** Token missing, expired or revoked (HTTP 401). The user has to sign in again. */
    data object Unauthorized : PlexError("unauthorized")
    /** The server couldn't be reached (offline, wrong address, timeout). */
    data object Unreachable : PlexError("unreachable")
    /** Any other non-2xx response. */
    data class Http(val statusCode: Int) : PlexError("HTTP $statusCode")
    /** The response wasn't in the shape we expected. */
    data class Decoding(val detail: String) : PlexError("decoding: $detail")
    /** A URL couldn't be built from the given parts. */
    data object InvalidUrl : PlexError("invalid URL")
    /** The sign-in code expired before it was entered at plex.tv/link. */
    data object PinExpired : PlexError("PIN expired")
    /** The account has no Plex Media Server it can use (or not the one asked for). */
    data object NoServer : PlexError("no server")
    /** The server has no music library (other than excluded ones like Audiobooks). */
    data object NoMusicLibrary : PlexError("no music library")
    /** None of the server's advertised addresses answered. */
    data object ServerUnreachable : PlexError("server unreachable")
}
