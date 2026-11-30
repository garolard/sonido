package com.devs4fun.sonido.core.account

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.ServerConnection
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.json.Json

/** Small key → data storage for secrets. Android: Keystore-encrypted preferences (`:shared`). */
interface SecureStore {
    fun data(key: String): ByteArray?
    fun set(key: String, data: ByteArray?)
}

/** For tests and previews. */
class InMemorySecureStore : SecureStore {
    private val storage = ConcurrentHashMap<String, ByteArray>()
    override fun data(key: String): ByteArray? = storage[key]
    override fun set(key: String, data: ByteArray?) {
        if (data == null) storage.remove(key) else storage[key] = data
    }
}

/**
 * What Sonido remembers between launches: the install's client id, the plex.tv account token and
 * the chosen server connection and music library. Port of SonidoKit's `AccountStore`.
 */
class AccountStore(private val store: SecureStore) {
    private object Key {
        const val CLIENT_IDENTIFIER = "clientIdentifier"
        const val ACCOUNT_TOKEN = "accountToken"
        const val SERVER = "server"
        const val MUSIC_SECTION = "musicSection"
    }

    /** Created on first access and kept forever (survives sign-out), so Plex sees one device. */
    val clientIdentifier: String
        @Synchronized get() = string(Key.CLIENT_IDENTIFIER)
            ?: UUID.randomUUID().toString().uppercase().also { setString(Key.CLIENT_IDENTIFIER, it) }

    var accountToken: String?
        get() = string(Key.ACCOUNT_TOKEN)
        set(value) = setString(Key.ACCOUNT_TOKEN, value)

    /**
     * Setting a different server (another machine id) forgets the library, which belonged to the
     * old one. A new address for the same server keeps it.
     */
    var server: ServerConnection?
        get() = string(Key.SERVER)?.let { runCatching { json.decodeFromString<ServerConnection>(it) }.getOrNull() }
        set(value) {
            if (value?.machineIdentifier != server?.machineIdentifier) musicSection = null
            setString(Key.SERVER, value?.let { json.encodeToString(ServerConnection.serializer(), it) })
        }

    /** The library Sonido plays from, on [server]. */
    var musicSection: MusicSection?
        get() = string(Key.MUSIC_SECTION)?.let { runCatching { json.decodeFromString<MusicSection>(it) }.getOrNull() }
        set(value) = setString(Key.MUSIC_SECTION, value?.let { json.encodeToString(MusicSection.serializer(), it) })

    /** Signed in to plex.tv. A server and library may still have to be chosen. */
    val isSignedIn: Boolean get() = accountToken != null

    fun signOut() {
        accountToken = null
        server = null
        musicSection = null
    }

    private fun string(key: String) = store.data(key)?.decodeToString()
    private fun setString(key: String, value: String?) = store.set(key, value?.encodeToByteArray())

    private companion object {
        val json = Json { ignoreUnknownKeys = true }
    }
}
