package com.devs4fun.sonido.core.app

import com.devs4fun.sonido.core.account.ServerSetupModel
import com.devs4fun.sonido.core.account.SessionService
import com.devs4fun.sonido.core.library.FavoritesStore
import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.PlexClient
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexPIN
import com.devs4fun.sonido.core.plex.ServerConnection
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * One server + library in use: the client and the stores the screens read. Port of the app
 * layer's `LibrarySession`, browse-only for now (no playback, downloads or connectivity).
 */
class LibrarySession(val server: ServerConnection, val section: MusicSection, val client: PlexClient) {
    val favorites = FavoritesStore(client, section)

    /** Small artwork for rows (160 px, as iOS's `ArtworkSize.small`). */
    fun artworkUrl(path: String?, size: Int = 160): String? = path?.let { client.artworkUrl(it, size) }
}

/**
 * App-wide state: signed out, signing in, connecting, choosing a server and library, or ready with
 * a library session. Port of the app layer's `AppModel`, shared by the phone and TV apps. Call it
 * from the main thread; [scope] is the owner's (a ViewModel's).
 */
class AppModel(private val sessionService: SessionService, private val scope: CoroutineScope) {
    sealed interface Phase {
        data object Launching : Phase
        data object SignedOut : Phase
        /** Showing a code; waiting for the user to enter it at plex.tv/link. */
        data class AwaitingCode(val pin: PlexPIN) : Phase
        data object Connecting : Phase
        /** Signed in; choosing the server and music library to play from. */
        data class Setup(val model: ServerSetupModel) : Phase
        data class Ready(val session: LibrarySession) : Phase
        /** Signed in, but the server can't be reached right now. */
        data class Offline(val error: PlexError) : Phase
    }

    private val _phase = MutableStateFlow<Phase>(Phase.Launching)
    val phase: StateFlow<Phase> = _phase.asStateFlow()

    /** Shown on the sign-in screen when something went wrong. */
    private val _signInError = MutableStateFlow<PlexError?>(null)
    val signInError: StateFlow<PlexError?> = _signInError.asStateFlow()

    /** Between tapping Sign in and the code arriving from plex.tv: the button shows it's working. */
    private val _requestingCode = MutableStateFlow(false)
    val requestingCode: StateFlow<Boolean> = _requestingCode.asStateFlow()

    private var signInJob: Job? = null

    /** On launch (and from the offline screen's retry button). */
    suspend fun start() {
        if (!sessionService.account.isSignedIn) {
            _phase.value = Phase.SignedOut
            return
        }
        _phase.value = Phase.Connecting
        try {
            val server = sessionService.restoreSession()
            when {
                server == null -> beginSetup() // no saved server, or the account lost it
                sessionService.account.musicSection == null -> beginSetup(ServerSetupModel.Entry.Libraries, server)
                else -> becomeReady(server)
            }
        } catch (e: PlexError.Unauthorized) {
            sessionService.signOut()
            _phase.value = Phase.SignedOut
        } catch (e: PlexError) {
            _phase.value = Phase.Offline(e)
        }
    }

    /** Gets a code, shows it, and waits. A new code is fetched automatically when one expires. */
    fun beginSignIn() {
        signInJob?.cancel()
        _signInError.value = null
        _requestingCode.value = true
        signInJob = scope.launch {
            while (true) {
                try {
                    val pin = sessionService.startSignIn()
                    _requestingCode.value = false
                    _phase.value = Phase.AwaitingCode(pin)
                    sessionService.completeSignIn(pin)
                    beginSetup()
                    return@launch
                } catch (e: PlexError.PinExpired) {
                    continue
                } catch (e: PlexError) {
                    _requestingCode.value = false
                    _signInError.value = e
                    _phase.value = Phase.SignedOut
                    return@launch
                }
            }
        }
    }

    fun cancelSignIn() {
        signInJob?.cancel()
        signInJob = null
        _requestingCode.value = false
        _phase.value = Phase.SignedOut
    }

    fun signOut() {
        sessionService.signOut()
        _phase.value = Phase.SignedOut
    }

    /** Right after sign-in: single choices are made without asking. The screen starts the model. */
    private fun beginSetup(entry: ServerSetupModel.Entry = ServerSetupModel.Entry.Servers, server: ServerConnection? = null) {
        _phase.value = Phase.Setup(
            ServerSetupModel(sessionService, entry, currentServer = server, skipsSingleChoices = true) { chosen, section ->
                sessionService.choose(chosen, section)
                becomeReady(chosen)
            },
        )
    }

    private fun becomeReady(server: ServerConnection) {
        val section = sessionService.account.musicSection ?: return
        _signInError.value = null
        _phase.value = Phase.Ready(LibrarySession(server, section, sessionService.client(server)))
    }
}
