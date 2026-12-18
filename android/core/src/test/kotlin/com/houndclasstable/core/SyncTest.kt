package com.houndclasstable.core

import com.sun.net.httpserver.HttpServer
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.net.InetSocketAddress
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.Path

class SyncTest {

    private val scheduleA = """
        {
          "formatVersion": 2,
          "meta": { "name": "课表 A", "semesterStart": "2026-09-01", "defaultTimeLayout": "regular" },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" }
              ]
            }
          },
          "subjects": { "math": { "name": "数学", "color": "#2980B9" } },
          "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "math" } ] } }
        }
    """.trimIndent()

    private val scheduleB = """
        {
          "formatVersion": 2,
          "meta": { "name": "课表 B", "semesterStart": "2026-09-01", "defaultTimeLayout": "regular" },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "09:00", "end": "09:45" }
              ]
            }
          },
          "subjects": { "physics": { "name": "物理", "color": "#8E44AD" } },
          "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "physics" } ] } }
        }
    """.trimIndent()

    @Test
    fun `planSync matrix matches contract`() {
        assertEquals(SyncAction.UPLOAD, planSync("a", null, null))
        assertEquals(SyncAction.UPLOAD, planSync("a", null, "a"))
        assertEquals(SyncAction.NOOP, planSync("a", "a", null))
        assertEquals(SyncAction.CONFLICT, planSync("a", "b", null))
        assertEquals(SyncAction.NOOP, planSync("a", "a", "a"))
        assertEquals(SyncAction.UPLOAD, planSync("b", "a", "a"))
        assertEquals(SyncAction.DOWNLOAD, planSync("a", "b", "a"))
        assertEquals(SyncAction.CONFLICT, planSync("b", "c", "a"))
        assertEquals(SyncAction.NOOP, planSync("b", "b", "a"))
    }

    @Test
    fun `syncHash matches SHA-256`() {
        assertEquals("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
            syncHash("hello"))
    }

    @Test
    fun `missing settings use schedule based default remote path`() {
        val path = Files.createTempDirectory("hound-sync-").resolve("missing.jsonc")
        val settings = SyncSettingsStore(path).load("/HoundClassTable/旧课表.jsonc")
        assertEquals("/HoundClassTable/旧课表.jsonc", settings.remotePath)
    }

    @Test
    fun `settings round trip supports comments`() {
        val directory = Files.createTempDirectory("hound-sync-")
        val path = directory.resolve("sync.jsonc")
        val store = SyncSettingsStore(path)
        assertEquals(SyncSettings(), store.load())

        Files.writeString(path, """
            {
              // 服务器
              "server": "https://example.com/dav",
              "username": "user",
              "remotePath": "/HoundClassTable/schedule.jsonc",
              "autoSync": false,
              "lastSyncedHash": "abc",
            }
        """.trimIndent())

        val loaded = store.load()
        assertEquals("https://example.com/dav", loaded.server)
        assertEquals(false, loaded.autoSync)
        assertEquals("abc", loaded.lastSyncedHash)

        store.save(loaded)
        assertEquals(loaded, store.load())
    }

    @Test
    fun `upload when remote is missing`() {
        val context = makeContext(local = scheduleA, remote = null)
        val result = context.service.sync()

        assertEquals(SyncResult.Outcome.UPLOADED, result.outcome)
        assertEquals(scheduleA, context.server.remote)
        assertEquals(syncHash(scheduleA), context.settingsStore.load().lastSyncedHash)
    }

    @Test
    fun `download when remote changed`() {
        val context = makeContext(local = scheduleA, remote = scheduleB,
            baseline = syncHash(scheduleA))
        val result = context.service.sync()

        assertEquals(SyncResult.Outcome.DOWNLOADED, result.outcome)
        assertEquals(scheduleB, context.scheduleStore.readText())
        assertEquals(syncHash(scheduleB), context.settingsStore.load().lastSyncedHash)
    }

    @Test
    fun `delete remote clears cloud file and baseline`() {
        val context = makeContext(local = scheduleA, remote = scheduleA,
            baseline = syncHash(scheduleA))

        context.service.deleteRemote()

        assertNull(context.server.remote)
        assertNull(context.settingsStore.load().lastSyncedHash)
        assertTrue(context.server.log.any { it.startsWith("DELETE ") && it.endsWith("HoundClassTable/schedule.jsonc") })
    }

    @Test
    fun `noop when already in sync`() {
        val context = makeContext(local = scheduleA, remote = scheduleA,
            baseline = syncHash(scheduleA))
        val result = context.service.sync()

        assertEquals(SyncResult.Outcome.NOOP, result.outcome)
        assertTrue(context.server.log.none { it.startsWith("PUT") })
    }

    @Test
    fun `conflict does not write either side`() {
        val context = makeContext(local = scheduleA, remote = scheduleB, baseline = "old")
        val error = assertThrows(SyncException::class.java) { context.service.sync() }

        assertEquals(SyncErrorKind.CONFLICT, error.kind)
        assertEquals(scheduleA, context.scheduleStore.readText())
        assertEquals(scheduleB, context.server.remote)
    }

    @Test
    fun `forced upload overrides conflict`() {
        val context = makeContext(local = scheduleA, remote = scheduleB, baseline = "old")
        val result = context.service.sync(SyncForce.UPLOAD)

        assertEquals(SyncResult.Outcome.UPLOADED, result.outcome)
        assertEquals(scheduleA, context.server.remote)
    }

    @Test
    fun `forced download overrides conflict`() {
        val context = makeContext(local = scheduleA, remote = scheduleB, baseline = "old")
        val result = context.service.sync(SyncForce.DOWNLOAD)

        assertEquals(SyncResult.Outcome.DOWNLOADED, result.outcome)
        assertEquals(scheduleB, context.scheduleStore.readText())
    }

    @Test
    fun `invalid remote schedule keeps local file`() {
        val context = makeContext(local = scheduleA, remote = "{ invalid }",
            baseline = syncHash(scheduleA))
        val error = assertThrows(SyncException::class.java) {
            context.service.sync(SyncForce.DOWNLOAD)
        }

        assertEquals(SyncErrorKind.INVALID_REMOTE, error.kind)
        assertEquals(scheduleA, context.scheduleStore.readText())
    }

    @Test
    fun `missing password fails without requests`() {
        val context = makeContext(local = scheduleA, remote = null, password = null)
        val error = assertThrows(SyncException::class.java) { context.service.sync() }

        assertEquals(SyncErrorKind.MISSING_PASSWORD, error.kind)
        assertTrue(context.server.log.isEmpty())
    }

    @Test
    fun `client creates parent directories and sends basic auth`() {
        val server = FakeTransport(remote = null)
        val client = WebDAVClient(
            server = "https://example.com/dav",
            remotePath = "HoundClassTable/schedule.jsonc",
            username = "user",
            password = "secret",
            transport = server,
            maxAttempts = 1,
            retryDelaysMs = emptyList(),
        )

        client.upload(scheduleA)

        assertEquals(listOf(
            "MKCOL /dav/HoundClassTable",
            "PUT /dav/HoundClassTable/schedule.jsonc",
        ), server.log)
        assertEquals("Basic dXNlcjpzZWNyZXQ=", server.authorization)
        assertEquals(scheduleA, server.remote)
    }

    @Test
    fun `client returns null for missing remote`() {
        val client = WebDAVClient(
            server = "https://example.com/dav",
            remotePath = "schedule.jsonc",
            username = "user",
            password = "secret",
            transport = FakeTransport(remote = null),
            maxAttempts = 1,
            retryDelaysMs = emptyList(),
        )
        assertNull(client.download())
    }

    @Test
    fun `client retries server errors`() {
        val server = FakeTransport(remote = null, failures = mutableListOf(500, 503))
        val client = WebDAVClient(
            server = "https://example.com/dav",
            remotePath = "schedule.jsonc",
            username = "user",
            password = "secret",
            transport = server,
            maxAttempts = 3,
            retryDelaysMs = emptyList(),
        )

        client.upload(scheduleA)

        assertEquals(3, server.log.count { it.startsWith("PUT") })
        assertEquals(scheduleA, server.remote)
    }

    @Test
    fun `okhttp transport talks to a real HTTP server`() {
        var stored: ByteArray? = null
        var authorization: String? = null
        val http = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        http.createContext("/dav") { exchange ->
            authorization = exchange.requestHeaders.getFirst("Authorization")
            when (exchange.requestMethod) {
                "MKCOL" -> exchange.sendResponseHeaders(201, -1)
                "PUT" -> {
                    stored = exchange.requestBody.readBytes()
                    exchange.sendResponseHeaders(201, -1)
                }
                "GET" -> {
                    val body = stored
                    if (body == null) {
                        exchange.sendResponseHeaders(404, -1)
                    } else {
                        exchange.sendResponseHeaders(200, body.size.toLong())
                        exchange.responseBody.write(body)
                    }
                }
                else -> exchange.sendResponseHeaders(405, -1)
            }
            exchange.close()
        }
        http.start()
        try {
            val client = WebDAVClient(
                server = "http://127.0.0.1:${http.address.port}/dav",
                remotePath = "HoundClassTable/schedule.jsonc",
                username = "user",
                password = "secret",
                maxAttempts = 1,
                retryDelaysMs = emptyList(),
            )
            client.upload(scheduleA)
            assertEquals(scheduleA, client.download())
            assertEquals("Basic dXNlcjpzZWNyZXQ=", authorization)
        } finally {
            http.stop(0)
        }
    }

    // MARK: - 辅助

    private class Context(
        val scheduleStore: ScheduleFileStore,
        val settingsStore: SyncSettingsStore,
        val service: ScheduleSyncService,
        val server: FakeTransport,
    )

    private fun makeContext(
        local: String,
        remote: String?,
        baseline: String? = null,
        password: String? = "secret",
    ): Context {
        val directory = Files.createTempDirectory("hound-sync-")
        val schedulePath = directory.resolve("schedule.jsonc")
        val scheduleStore = ScheduleFileStore(schedulePath)
        scheduleStore.save(local)

        val settingsStore = SyncSettingsStore(directory.resolve("sync.jsonc"))
        settingsStore.save(SyncSettings(
            server = "https://example.com/dav",
            username = "user",
            remotePath = "/HoundClassTable/schedule.jsonc",
            autoSync = false,
            lastSyncedHash = baseline,
        ))

        val server = FakeTransport(remote)
        val service = ScheduleSyncService(
            scheduleStore = scheduleStore,
            settingsStore = settingsStore,
            passwordProvider = { password },
            transport = server,
        )
        return Context(scheduleStore, settingsStore, service, server)
    }

    private class FakeTransport(
        var remote: String?,
        val failures: MutableList<Int> = mutableListOf(),
    ) : WebDAVTransport {
        val log = mutableListOf<String>()
        var authorization: String? = null

        override fun perform(request: WebDAVRequest): WebDAVResponse {
            log += "${request.method} ${request.url.path}"
            authorization = request.headers["Authorization"]

            if (failures.isNotEmpty()) {
                val status = failures.removeAt(0)
                return WebDAVResponse(status, "failed".toByteArray(StandardCharsets.UTF_8))
            }
            return when (request.method) {
                "GET" -> remote?.let {
                    WebDAVResponse(200, it.toByteArray(StandardCharsets.UTF_8))
                } ?: WebDAVResponse(404)
                "PUT" -> {
                    remote = request.body?.toString(StandardCharsets.UTF_8)
                    WebDAVResponse(201)
                }
                "MKCOL" -> WebDAVResponse(405)
                "DELETE" -> {
                    remote = null
                    WebDAVResponse(204)
                }
                else -> WebDAVResponse(405)
            }
        }
    }
}
