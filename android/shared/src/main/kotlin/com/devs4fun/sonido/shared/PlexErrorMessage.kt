package com.devs4fun.sonido.shared

import com.devs4fun.sonido.core.plex.PlexError

/** What to tell the user. Same wording as iOS (`PlexError+Message.swift`); not `message`, which is the exception's own. */
val PlexError.userMessage: String
    get() = when (this) {
        PlexError.Unauthorized -> "Your Plex sign-in expired. Please sign in again."
        PlexError.Unreachable, PlexError.ServerUnreachable ->
            "Can't reach your Plex server. Check that it's on and you're on the same network."
        PlexError.NoServer -> "No Plex servers on this account."
        PlexError.NoMusicLibrary -> "Your Plex server has no music library."
        PlexError.PinExpired -> "The code expired. Here's a new one."
        is PlexError.Http -> "Plex returned an error ($statusCode)."
        is PlexError.Decoding, PlexError.InvalidUrl -> "Plex sent something unexpected."
    }
