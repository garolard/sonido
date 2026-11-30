package com.devs4fun.sonido.core.account

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexServer
import com.devs4fun.sonido.core.plex.ServerConnection
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** What the pickers need from the session: [SessionService], or a stub in tests and previews. */
interface ServerSetupService {
    suspend fun servers(): List<PlexServer>
    suspend fun connect(server: PlexServer): ServerConnection
    suspend fun musicSections(server: ServerConnection): List<MusicSection>
}

/**
 * Choosing a server, then one of its music libraries. Used right after sign-in (where single
 * choices are made without asking) and later from Settings (where every list shows). Port of
 * SonidoKit's `ServerSetupModel`; call it from the main thread.
 */
class ServerSetupModel(
    private val service: ServerSetupService,
    entry: Entry = Entry.Servers,
    /** The server and library in use when the flow was opened from Settings. */
    val currentServer: ServerConnection? = null,
    val currentSection: MusicSection? = null,
    /** Right after sign-in: one server or one library is used without asking. */
    val skipsSingleChoices: Boolean,
    private val onFinish: (ServerConnection, MusicSection) -> Unit,
) {
    sealed interface Step {
        data object LoadingServers : Step
        data class Servers(val servers: List<PlexServer>) : Step
        data object LoadingLibraries : Step
        data class Libraries(val connection: ServerConnection, val sections: List<MusicSection>) : Step
        /** The server answered but has no music library (other than hidden ones). */
        data class NoMusicLibrary(val connection: ServerConnection) : Step
        /** Loading a list failed; [retry] tries again. */
        data class Failed(val error: PlexError) : Step
    }

    /** Where the flow starts. */
    enum class Entry {
        Servers,
        /** The libraries of the current server (Settings › Library). */
        Libraries,
    }

    private val entry = if (currentServer == null) Entry.Servers else entry

    private val _step = MutableStateFlow(if (this.entry == Entry.Servers) Step.LoadingServers else Step.LoadingLibraries)
    val step: StateFlow<Step> = _step.asStateFlow()

    /** The server being connected to; its row shows a spinner. */
    private val _connectingId = MutableStateFlow<String?>(null)
    val connectingId: StateFlow<String?> = _connectingId.asStateFlow()

    /** Why a server couldn't be used, by server id. */
    private val _serverErrors = MutableStateFlow<Map<String, PlexError>>(emptyMap())
    val serverErrors: StateFlow<Map<String, PlexError>> = _serverErrors.asStateFlow()

    private var servers: List<PlexServer>? = null

    /** Loads the first list. */
    suspend fun start() = when (entry) {
        Entry.Servers -> loadServers()
        Entry.Libraries -> openLibraries(currentServer!!)
    }

    /** After [Step.Failed]. */
    suspend fun retry() = start()

    /** Connects to the server and moves on to its libraries. A server that can't be reached stays in the list with its error. */
    suspend fun select(server: PlexServer) {
        if (_connectingId.value != null) return
        _connectingId.value = server.id
        _serverErrors.value -= server.id
        try {
            showLibraries(service.connect(server))
        } catch (e: PlexError) {
            _serverErrors.value += server.id to e
            _step.value = Step.Servers(servers ?: listOf(server))
        } finally {
            _connectingId.value = null
        }
    }

    fun select(section: MusicSection) {
        val step = _step.value as? Step.Libraries ?: return
        onFinish(step.connection, section)
    }

    /** Whether the account has other servers to go back to. */
    val canGoBackToServers: Boolean get() = (servers?.size ?: 2) > 1

    suspend fun backToServers() {
        val known = servers
        if (known != null) _step.value = Step.Servers(known) else loadServers()
    }

    fun isCurrent(server: PlexServer) = server.id == currentServer?.machineIdentifier

    fun isCurrent(section: MusicSection, connection: ServerConnection) =
        connection.machineIdentifier == currentServer?.machineIdentifier && section.id == currentSection?.id

    private suspend fun loadServers() {
        _step.value = Step.LoadingServers
        try {
            val list = service.servers()
            servers = list
            when {
                list.isEmpty() -> _step.value = Step.Failed(PlexError.NoServer)
                skipsSingleChoices && list.size == 1 -> {
                    _step.value = Step.Servers(list)
                    select(list[0])
                }
                else -> _step.value = Step.Servers(list)
            }
        } catch (e: PlexError) {
            _step.value = Step.Failed(e)
        }
    }

    private suspend fun openLibraries(connection: ServerConnection) {
        _step.value = Step.LoadingLibraries
        try {
            showLibraries(connection)
        } catch (e: PlexError) {
            _step.value = Step.Failed(e)
        }
    }

    private suspend fun showLibraries(connection: ServerConnection) {
        val sections = service.musicSections(connection)
        when {
            sections.isEmpty() -> _step.value = Step.NoMusicLibrary(connection)
            skipsSingleChoices && sections.size == 1 -> {
                _step.value = Step.Libraries(connection, sections)
                onFinish(connection, sections[0])
            }
            else -> _step.value = Step.Libraries(connection, sections)
        }
    }
}
