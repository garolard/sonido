package com.devs4fun.sonido.core.plex

import com.devs4fun.sonido.core.SONIDO_VERSION

/** Identifies this app install to Plex. Sent as `X-Plex-*` headers on every request. */
data class PlexClientInfo(
    /** Stable per install; Plex uses it to tell devices apart. */
    val identifier: String,
    /** Human-readable name shown in Plex's device list (e.g. "Pixel 9"). */
    val deviceName: String,
    val product: String = "Sonido",
    val version: String = SONIDO_VERSION,
    val platform: String = "Android",
) {
    /** Headers for a request; `token` is added when present. */
    fun headers(token: String?): Map<String, String> = buildMap {
        put("Accept", "application/json")
        put("X-Plex-Client-Identifier", identifier)
        put("X-Plex-Product", product)
        put("X-Plex-Version", version)
        put("X-Plex-Platform", platform)
        put("X-Plex-Device-Name", deviceName)
        if (token != null) put("X-Plex-Token", token)
    }
}
