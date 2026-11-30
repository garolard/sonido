package com.devs4fun.sonido.core.account

import com.devs4fun.sonido.core.model.MusicSection
import com.devs4fun.sonido.core.plex.PlexError
import com.devs4fun.sonido.core.plex.PlexServer
import com.devs4fun.sonido.core.plex.ServerConnection
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DisplayName
import org.junit.jupiter.api.Test

/** Answers from fixed lists; servers named in [unreachable] fail to connect. */
class StubSetupService(
    private val serverList: Result<List<PlexServer>>,
    private val sections: Map<String, List<MusicSection>> = emptyMap(),
    private val unreachable: Set<String> = emptySet(),
) : ServerSetupService {
    val recorded = mutableListOf<String>()

    override suspend fun servers(): List<PlexServer> {
        recorded += "servers"
        return serverList.getOrThrow()
    }

    override suspend fun connect(server: PlexServer): ServerConnection {
        recorded += "connect ${server.id}"
        if (server.id in unreachable) throw PlexError.ServerUnreachable
        return ServerSetupModelTest.connection(server.id)
    }

    override suspend fun musicSections(server: ServerConnection): List<MusicSection> {
        recorded += "sections ${server.machineIdentifier}"
        return sections[server.machineIdentifier].orEmpty()
    }
}

@DisplayName("Server setup")
class ServerSetupModelTest {
    companion object {
        val nas = PlexServer(id = "nas", name = "Home NAS")
        val shared = PlexServer(id = "shared", name = "Shared Server", owner = "friend-user")
        val musica = MusicSection("3", "Música")
        val vinyl = MusicSection("7", "Vinyl rips")

        fun connection(id: String) = ServerConnection(id, id, "https://$id.plex.direct", "t")
    }

    /** The model and what it finished with, if anything. */
    private class Finished {
        var value: Pair<ServerConnection, MusicSection>? = null
    }

    private fun model(
        service: StubSetupService, entry: ServerSetupModel.Entry = ServerSetupModel.Entry.Servers,
        current: Pair<String, MusicSection>? = null, skips: Boolean = true,
    ): Pair<ServerSetupModel, Finished> {
        val finished = Finished()
        val model = ServerSetupModel(
            service, entry, currentServer = current?.let { connection(it.first) }, currentSection = current?.second,
            skipsSingleChoices = skips,
        ) { server, section -> finished.value = server to section }
        return model to finished
    }

    @Test
    fun oneServerAndOneLibraryNeedNoTaps() = runTest {
        val service = StubSetupService(Result.success(listOf(nas)), mapOf("nas" to listOf(musica)))
        val (model, finished) = model(service)
        model.start()
        assertEquals("nas", finished.value?.first?.machineIdentifier)
        assertEquals(musica, finished.value?.second)
        assertEquals(listOf("servers", "connect nas", "sections nas"), service.recorded)
    }

    @Test
    fun twoServersShowTheListThenOneLibraryFinishes() = runTest {
        val service = StubSetupService(Result.success(listOf(nas, shared)), mapOf("shared" to listOf(musica)))
        val (model, finished) = model(service)
        model.start()
        assertEquals(ServerSetupModel.Step.Servers(listOf(nas, shared)), model.step.value)
        assertNull(finished.value)
        model.select(shared)
        assertEquals("shared", finished.value?.first?.machineIdentifier)
        assertNull(model.connectingId.value)
    }

    @Test
    fun twoLibrariesShowTheList() = runTest {
        val service = StubSetupService(Result.success(listOf(nas)), mapOf("nas" to listOf(musica, vinyl)))
        val (model, finished) = model(service)
        model.start()
        assertEquals(ServerSetupModel.Step.Libraries(connection("nas"), listOf(musica, vinyl)), model.step.value)
        assertFalse(model.canGoBackToServers)
        model.select(vinyl)
        assertEquals(vinyl, finished.value?.second)
    }

    @Test
    fun anUnreachableServerStaysInTheListWithItsError() = runTest {
        val service = StubSetupService(
            Result.success(listOf(nas, shared)), mapOf("nas" to listOf(musica)), unreachable = setOf("shared"),
        )
        val (model, finished) = model(service)
        model.start()
        model.select(shared)
        assertEquals(ServerSetupModel.Step.Servers(listOf(nas, shared)), model.step.value)
        assertEquals(PlexError.ServerUnreachable, model.serverErrors.value["shared"])
        assertNull(finished.value)
        model.select(nas)
        assertEquals("nas", finished.value?.first?.machineIdentifier)
    }

    @Test
    fun aSingleUnreachableServerIsShownRatherThanSkipped() = runTest {
        val (model, _) = model(StubSetupService(Result.success(listOf(nas)), unreachable = setOf("nas")))
        model.start()
        assertEquals(ServerSetupModel.Step.Servers(listOf(nas)), model.step.value)
        assertEquals(PlexError.ServerUnreachable, model.serverErrors.value["nas"])
    }

    @Test
    fun noMusicLibraryAndBackToServers() = runTest {
        val service = StubSetupService(Result.success(listOf(nas, shared)), mapOf("nas" to listOf(musica)))
        val (model, _) = model(service)
        model.start()
        model.select(shared)
        assertEquals(ServerSetupModel.Step.NoMusicLibrary(connection("shared")), model.step.value)
        assertTrue(model.canGoBackToServers)
        model.backToServers()
        assertEquals(ServerSetupModel.Step.Servers(listOf(nas, shared)), model.step.value)
        assertEquals(1, service.recorded.count { it == "servers" }) // not loaded again
    }

    @Test
    fun noServersFails() = runTest {
        val (model, _) = model(StubSetupService(Result.success(emptyList())))
        model.start()
        assertEquals(ServerSetupModel.Step.Failed(PlexError.NoServer), model.step.value)
    }

    @Test
    fun failedLoadCanBeRetried() = runTest {
        val (model, _) = model(StubSetupService(Result.failure(PlexError.Unreachable)))
        model.start()
        assertEquals(ServerSetupModel.Step.Failed(PlexError.Unreachable), model.step.value)
        model.retry()
        assertEquals(ServerSetupModel.Step.Failed(PlexError.Unreachable), model.step.value)
    }

    @Test
    fun fromSettingsEveryListShowsAndTheCurrentChoiceIsMarked() = runTest {
        val service = StubSetupService(Result.success(listOf(nas)), mapOf("nas" to listOf(musica)))
        val (model, finished) = model(service, current = "nas" to musica, skips = false)
        model.start()
        assertEquals(ServerSetupModel.Step.Servers(listOf(nas)), model.step.value)
        assertTrue(model.isCurrent(nas))
        assertFalse(model.isCurrent(shared))
        model.select(nas)
        assertEquals(ServerSetupModel.Step.Libraries(connection("nas"), listOf(musica)), model.step.value)
        assertTrue(model.isCurrent(musica, connection("nas")))
        assertFalse(model.isCurrent(musica, connection("shared")))
        assertNull(finished.value)
    }

    @Test
    fun settingsLibraryStartsAtTheCurrentServersLibraries() = runTest {
        val service = StubSetupService(Result.success(listOf(nas)), mapOf("nas" to listOf(musica, vinyl)))
        val (model, _) = model(service, ServerSetupModel.Entry.Libraries, current = "nas" to musica, skips = false)
        assertEquals(ServerSetupModel.Step.LoadingLibraries, model.step.value)
        model.start()
        assertEquals(ServerSetupModel.Step.Libraries(connection("nas"), listOf(musica, vinyl)), model.step.value)
        assertEquals(listOf("sections nas"), service.recorded)
        assertTrue(model.canGoBackToServers) // servers not loaded yet: might be more than one
    }

    @Test
    fun libraryEntryWithoutACurrentServerStartsAtServers() {
        val (model, _) = model(StubSetupService(Result.success(listOf(nas))), ServerSetupModel.Entry.Libraries)
        assertEquals(ServerSetupModel.Step.LoadingServers, model.step.value)
    }
}
