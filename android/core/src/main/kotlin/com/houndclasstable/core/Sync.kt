package com.houndclasstable.core

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.net.URL
import java.nio.charset.StandardCharsets
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.util.Base64

// 同步契约见 docs/runtime.md。这里的算法与 macOS/Desktop 端保持一致。

enum class SyncAction { NOOP, UPLOAD, DOWNLOAD, CONFLICT }

/** 根据本地、远端与上次同步基线计算同步动作。 */
fun planSync(localHash: String, remoteHash: String?, baselineHash: String?): SyncAction {
    if (remoteHash == null) return SyncAction.UPLOAD
    if (baselineHash == null) {
        return if (localHash == remoteHash) SyncAction.NOOP else SyncAction.CONFLICT
    }
    val localChanged = localHash != baselineHash
    val remoteChanged = remoteHash != baselineHash
    return when {
        !localChanged && !remoteChanged -> SyncAction.NOOP
        localChanged && !remoteChanged -> SyncAction.UPLOAD
        !localChanged && remoteChanged -> SyncAction.DOWNLOAD
        localHash == remoteHash -> SyncAction.NOOP
        else -> SyncAction.CONFLICT
    }
}

/** 每份课表默认的远端路径：按课表文件名生成，避免多份课表指向同一个云端文件。 */
fun defaultRemotePath(schedulePath: Path): String =
    "/HoundClassTable/${schedulePath.fileName}"

/** 课表文本的 SHA-256（UTF-8 字节），用作同步基线。 */
fun syncHash(text: String): String {
    val digest = MessageDigest.getInstance("SHA-256")
        .digest(text.toByteArray(StandardCharsets.UTF_8))
    return digest.joinToString("") { "%02x".format(it.toInt() and 0xff) }
}

@Serializable
data class SyncSettings(
    val server: String = "",
    val username: String = "",
    val remotePath: String = "/HoundClassTable/schedule.jsonc",
    val autoSync: Boolean = true,
    val lastSyncedHash: String? = null,
) {
    val isConfigured: Boolean
        get() = server.isNotBlank() && username.isNotBlank() && remotePath.isNotBlank()

    val normalizedRemotePath: String
        get() = remotePath.trim('/')
}

/** 与 mac 端相同：本地配置为课表同目录的 sync.jsonc，密码不写入该文件。 */
class SyncSettingsStore(val path: Path) {
    @OptIn(ExperimentalSerializationApi::class)
    private val reader = Json {
        allowComments = true
        allowTrailingComma = true
        ignoreUnknownKeys = true
    }

    private val writer = Json {
        prettyPrint = true
        encodeDefaults = true
    }

    fun load(defaultRemotePath: String? = null): SyncSettings {
        if (!Files.exists(path)) {
            return if (defaultRemotePath.isNullOrEmpty()) SyncSettings()
            else SyncSettings(remotePath = defaultRemotePath)
        }
        return reader.decodeFromString(Files.readString(path, StandardCharsets.UTF_8))
    }

    fun save(settings: SyncSettings) {
        val directory = path.parent ?: Path.of(".")
        Files.createDirectories(directory)
        val temporary = Files.createTempFile(directory, ".sync-", ".jsonc")
        try {
            Files.writeString(temporary, writer.encodeToString(settings) + "\n",
                StandardCharsets.UTF_8)
            try {
                Files.move(temporary, path,
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING)
            } catch (_: AtomicMoveNotSupportedException) {
                Files.move(temporary, path, StandardCopyOption.REPLACE_EXISTING)
            }
        } finally {
            Files.deleteIfExists(temporary)
        }
    }
}

enum class SyncErrorKind {
    NOT_CONFIGURED,
    MISSING_PASSWORD,
    MISSING_LOCAL,
    INVALID_SERVER,
    UNAUTHORIZED,
    CONFLICT,
    REMOTE_MISSING,
    INVALID_REMOTE,
    SERVER,
    TRANSPORT,
}

class SyncException(val kind: SyncErrorKind, override val message: String) : Exception(message)

enum class SyncForce { NONE, UPLOAD, DOWNLOAD }

data class SyncResult(val outcome: Outcome, val hash: String) {
    enum class Outcome { NOOP, UPLOADED, DOWNLOADED }
}

/** 可替换的 HTTP 层，测试里用它模拟 WebDAV 服务器。 */
data class WebDAVRequest(
    val method: String,
    val url: URL,
    val headers: Map<String, String> = emptyMap(),
    val body: ByteArray? = null,
)

data class WebDAVResponse(val status: Int, val body: ByteArray = ByteArray(0)) {
    fun text(): String = body.toString(StandardCharsets.UTF_8)
}

interface WebDAVTransport {
    fun perform(request: WebDAVRequest): WebDAVResponse
}

/** OkHttp 实现：支持 MKCOL 等自定义方法，Android 与 JVM 测试共用。 */
class OkHttpWebDAVTransport(
    private val client: OkHttpClient = OkHttpClient(),
) : WebDAVTransport {
    override fun perform(request: WebDAVRequest): WebDAVResponse {
        val mediaType = "application/jsonc; charset=utf-8".toMediaTypeOrNull()
        val body = when {
            request.body != null -> request.body.toRequestBody(mediaType)
            request.method == "PUT" -> ByteArray(0).toRequestBody(mediaType)
            else -> null
        }
        val builder = Request.Builder()
            .url(request.url)
            .method(request.method, body)
        request.headers.forEach { (key, value) -> builder.header(key, value) }
        client.newCall(builder.build()).execute().use { response ->
            return WebDAVResponse(response.code, response.body?.bytes() ?: ByteArray(0))
        }
    }
}

/**
 * 只操作单个远端文件的 WebDAV 客户端。远端内容通过 GET 读取后计算哈希，
 * 不依赖不同服务器的 ETag 实现。
 */
class WebDAVClient(
    private val server: String,
    private val remotePath: String,
    private val username: String,
    private val password: String,
    private val transport: WebDAVTransport = OkHttpWebDAVTransport(),
    private val maxAttempts: Int = 3,
    private val retryDelaysMs: List<Long> = listOf(300, 900),
) {
    private val normalizedRemotePath = remotePath.trim('/')

    fun download(): String? {
        val (body, status) = send("GET", remoteURL())
        return when (status) {
            200 -> body.toString(StandardCharsets.UTF_8)
            404 -> null
            401, 403 -> throw SyncException(SyncErrorKind.UNAUTHORIZED,
                "WebDAV 认证失败，请检查用户名与密码")
            else -> throw serverError(status, body)
        }
    }

    fun upload(text: String) {
        ensureParentDirectories()
        val (body, status) = send("PUT", remoteURL(), text.toByteArray(StandardCharsets.UTF_8))
        if (status !in 200..299) throw serverError(status, body)
    }

    /** 删除远端文件；不存在（404）视为成功。 */
    fun delete() {
        val (body, status) = send("DELETE", remoteURL())
        when (status) {
            in 200..299, 404 -> Unit
            401, 403 -> throw SyncException(SyncErrorKind.UNAUTHORIZED,
                "WebDAV 认证失败，请检查用户名与密码")
            else -> throw serverError(status, body)
        }
    }

    fun ensureParentDirectories() {
        val components = normalizedRemotePath.split('/')
            .filter { it.isNotEmpty() }
            .dropLast(1)
        var prefix = ""
        for (component in components) {
            prefix = if (prefix.isEmpty()) component else "$prefix/$component"
            val (body, status) = send("MKCOL", remoteURL(prefix))
            when (status) {
                200, 201, 204, 405 -> Unit
                401, 403 -> throw SyncException(SyncErrorKind.UNAUTHORIZED,
                    "WebDAV 认证失败，请检查用户名与密码")
                else -> throw serverError(status, body)
            }
        }
    }

    private fun remoteURL(path: String? = null): URL {
        val relative = path ?: normalizedRemotePath
        return try {
            var baseText = server.trim()
            if (!baseText.endsWith("/")) baseText += "/"
            val base = URL(baseText)
            if (base.protocol != "http" && base.protocol != "https") {
                throw SyncException(SyncErrorKind.INVALID_SERVER, "WebDAV 服务器地址非法: $server")
            }
            if (relative.isEmpty()) base else URL(base, relative)
        } catch (error: SyncException) {
            throw error
        } catch (error: Exception) {
            throw SyncException(SyncErrorKind.INVALID_SERVER, "WebDAV 服务器地址非法: $server")
        }
    }

    private fun send(method: String, url: URL, body: ByteArray? = null): Pair<ByteArray, Int> {
        val credentials = Base64.getEncoder()
            .encodeToString("$username:$password".toByteArray(StandardCharsets.UTF_8))
        val request = WebDAVRequest(
            method = method,
            url = url,
            headers = mapOf(
                "Authorization" to "Basic $credentials",
                "User-Agent" to "HoundClassTable/0.1",
            ),
            body = body,
        )
        return withRetry {
            val response = transport.perform(request)
            if (response.status == 408 || response.status == 429 ||
                response.status in 500..599
            ) {
                throw serverError(response.status, response.body)
            }
            response.body to response.status
        }
    }

    private fun <T> withRetry(block: () -> T): T {
        var lastError: Exception? = null
        for (attempt in 0 until maxAttempts.coerceAtLeast(1)) {
            try {
                return block()
            } catch (error: SyncException) {
                lastError = error
                if (!isRetryable(error) || attempt == maxAttempts - 1) throw error
            } catch (error: Exception) {
                lastError = error
                if (attempt == maxAttempts - 1) {
                    throw SyncException(SyncErrorKind.TRANSPORT,
                        error.message ?: "网络请求失败")
                }
            }
            val delay = retryDelaysMs.getOrNull(attempt) ?: 0
            if (delay > 0) Thread.sleep(delay)
        }
        throw lastError ?: SyncException(SyncErrorKind.TRANSPORT, "未知错误")
    }

    private fun isRetryable(error: SyncException): Boolean = when (error.kind) {
        SyncErrorKind.TRANSPORT -> true
        SyncErrorKind.SERVER -> true
        else -> false
    }

    private fun serverError(status: Int, body: ByteArray): SyncException {
        if (status == 401 || status == 403) {
            return SyncException(SyncErrorKind.UNAUTHORIZED,
                "WebDAV 认证失败，请检查用户名与密码")
        }
        val message = body.toString(StandardCharsets.UTF_8)
            .trim()
            .take(200)
        val detail = if (message.isEmpty()) "" else ": $message"
        return SyncException(SyncErrorKind.SERVER,
            "WebDAV 服务器返回 HTTP $status$detail")
    }
}

/** 以整个 schedule.jsonc 为单位的同步服务。冲突时不写任何一边。 */
class ScheduleSyncService(
    private val scheduleStore: ScheduleFileStore,
    private val settingsStore: SyncSettingsStore,
    private val passwordProvider: () -> String?,
    private val transport: WebDAVTransport = OkHttpWebDAVTransport(),
) {
    /** 删除远端同步文件并清空同步基线；远端不存在视为成功。 */
    fun deleteRemote() {
        val settings = settingsStore.load()
        if (!settings.isConfigured) {
            throw SyncException(SyncErrorKind.NOT_CONFIGURED, "尚未配置 WebDAV 同步")
        }
        val password = passwordProvider()
        if (password.isNullOrEmpty()) {
            throw SyncException(SyncErrorKind.MISSING_PASSWORD,
                "缺少 WebDAV 密码，请在同步设置中填写")
        }
        val client = WebDAVClient(
            server = settings.server,
            remotePath = settings.normalizedRemotePath,
            username = settings.username,
            password = password,
            transport = transport,
        )
        client.delete()
        settingsStore.save(settings.copy(lastSyncedHash = null))
    }

    fun sync(force: SyncForce = SyncForce.NONE): SyncResult {
        var settings = settingsStore.load()
        if (!settings.isConfigured) {
            throw SyncException(SyncErrorKind.NOT_CONFIGURED, "尚未配置 WebDAV 同步")
        }
        val password = passwordProvider()
        if (password.isNullOrEmpty()) {
            throw SyncException(SyncErrorKind.MISSING_PASSWORD,
                "缺少 WebDAV 密码，请在同步设置中填写")
        }
        val localText = scheduleStore.readText()
            ?: throw SyncException(SyncErrorKind.MISSING_LOCAL, "本地课表文件不存在")

        val client = WebDAVClient(
            server = settings.server,
            remotePath = settings.normalizedRemotePath,
            username = settings.username,
            password = password,
            transport = transport,
        )
        val remoteText = client.download()
        val localHash = syncHash(localText)
        val remoteHash = remoteText?.let(::syncHash)

        val action = when (force) {
            SyncForce.UPLOAD -> SyncAction.UPLOAD
            SyncForce.DOWNLOAD -> SyncAction.DOWNLOAD
            SyncForce.NONE -> planSync(localHash, remoteHash, settings.lastSyncedHash)
        }

        return when (action) {
            SyncAction.CONFLICT -> throw SyncException(SyncErrorKind.CONFLICT,
                "本地与远端都已修改，需要选择上传或下载")
            SyncAction.NOOP -> {
                if (settings.lastSyncedHash != localHash) {
                    settings = settings.copy(lastSyncedHash = localHash)
                    settingsStore.save(settings)
                }
                SyncResult(SyncResult.Outcome.NOOP, localHash)
            }
            SyncAction.UPLOAD -> {
                client.upload(localText)
                settingsStore.save(settings.copy(lastSyncedHash = localHash))
                SyncResult(SyncResult.Outcome.UPLOADED, localHash)
            }
            SyncAction.DOWNLOAD -> {
                val downloaded = remoteText
                    ?: throw SyncException(SyncErrorKind.REMOTE_MISSING,
                        "远端课表不存在，无法下载")
                val hash = remoteHash!!
                try {
                    Schedule.parse(downloaded)
                } catch (error: Exception) {
                    throw SyncException(SyncErrorKind.INVALID_REMOTE,
                        "远端课表格式非法: ${error.message}")
                }
                scheduleStore.save(downloaded)
                settingsStore.save(settings.copy(lastSyncedHash = hash))
                SyncResult(SyncResult.Outcome.DOWNLOADED, hash)
            }
        }
    }
}
