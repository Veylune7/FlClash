package com.follow.clash.shizuku

import android.content.Context
import android.os.Process
import androidx.annotation.Keep
import com.follow.clash.BuildConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

@Keep
class KeepAliveUserService : IKeepAliveService.Stub {

    companion object {
        private const val COMMAND_TIMEOUT_MS = 5_000L

        // Far beyond any real whitelist; output past it is drained and reported as truncated.
        private const val MAX_OUTPUT_CHARS = 1 shl 20
        private val PACKAGE_NAME_REGEX = Regex("^[a-zA-Z0-9._]+$")
        private val ALLOWED_PACKAGES = setOf(
            "com.follow.clash.fork",
            "com.follow.clash.fork.dev",
        )
    }

    private val targetPackage: String?
    private val validationError: String?

    @Keep
    constructor() : super() {
        val (pkg, err) = resolveValidatedPackage(null)
        targetPackage = pkg
        validationError = err
    }

    @Keep
    constructor(context: Context) : super() {
        val (pkg, err) = resolveValidatedPackage(context.packageName)
        targetPackage = pkg
        validationError = err
    }

    private fun resolveValidatedPackage(contextPackage: String?): Pair<String?, String?> {
        val candidate = contextPackage?.trim()?.takeIf { it.isNotEmpty() }
            ?: BuildConfig.APPLICATION_ID.trim()
        if (!PACKAGE_NAME_REGEX.matches(candidate) || candidate !in ALLOWED_PACKAGES) {
            return null to "包名校验失败，拒绝执行：$candidate"
        }
        return candidate to null
    }

    override fun destroy() {
        // Delay exit briefly so the Binder transaction returns cleanly before the process terminates.
        Thread {
            runCatching { Thread.sleep(50L) }
            exitProcess(0)
        }.apply {
            isDaemon = true
            start()
        }
    }

    override fun queryKeepAliveStatus(): String {
        val pkg = targetPackage ?: return errorPayload(validationError ?: "包名校验失败")
        val items = listOf(
            readDeviceIdle(pkg, applied = false, applyError = ""),
            readAppOp(pkg, "runInBackground", "RUN_IN_BACKGROUND", applied = false, applyError = ""),
            readAppOp(pkg, "runAnyInBackground", "RUN_ANY_IN_BACKGROUND", applied = false, applyError = ""),
            readStandbyBucket(pkg, applied = false, applyError = ""),
        )
        return buildPayload(pkg, items)
    }

    override fun applyKeepAlive(): String {
        val pkg = targetPackage ?: return errorPayload(validationError ?: "包名校验失败")

        val idleSet = execCommand(listOf("dumpsys", "deviceidle", "whitelist", "+$pkg"))
        val bgSet = execCommand(listOf("cmd", "appops", "set", pkg, "RUN_IN_BACKGROUND", "allow"))
        val anyBgSet = execCommand(listOf("cmd", "appops", "set", pkg, "RUN_ANY_IN_BACKGROUND", "allow"))
        val bucketSet = execCommand(listOf("am", "set-standby-bucket", pkg, "active"))

        val items = listOf(
            readDeviceIdle(
                pkg = pkg,
                applied = idleSet.succeeded,
                applyError = idleSet.errorSummary(),
            ),
            readAppOp(
                pkg = pkg,
                id = "runInBackground",
                opName = "RUN_IN_BACKGROUND",
                applied = bgSet.succeeded,
                applyError = bgSet.errorSummary(),
            ),
            readAppOp(
                pkg = pkg,
                id = "runAnyInBackground",
                opName = "RUN_ANY_IN_BACKGROUND",
                applied = anyBgSet.succeeded,
                applyError = anyBgSet.errorSummary(),
            ),
            readStandbyBucket(
                pkg = pkg,
                applied = bucketSet.succeeded,
                applyError = bucketSet.errorSummary(),
            ),
        )
        return buildPayload(pkg, items)
    }

    private fun readDeviceIdle(
        pkg: String,
        applied: Boolean,
        applyError: String,
    ): ItemStatus {
        val res = execCommand(listOf("dumpsys", "deviceidle", "whitelist"))
        if (!res.succeeded) return failedRead("deviceidle", applied, applyError, res)
        return itemOf("deviceidle", applied, applyError, parseDeviceIdle(pkg, res.output, res.truncated))
    }

    private fun readAppOp(
        pkg: String,
        id: String,
        opName: String,
        applied: Boolean,
        applyError: String,
    ): ItemStatus {
        val res = execCommand(listOf("cmd", "appops", "get", pkg, opName))
        if (!res.succeeded) return failedRead(id, applied, applyError, res)
        return itemOf(id, applied, applyError, parseAppOp(opName, res.output))
    }

    private fun readStandbyBucket(
        pkg: String,
        applied: Boolean,
        applyError: String,
    ): ItemStatus {
        val res = execCommand(listOf("am", "get-standby-bucket", pkg))
        if (!res.succeeded) return failedRead("standbyBucket", applied, applyError, res)
        return itemOf("standbyBucket", applied, applyError, parseStandbyBucket(res.output))
    }

    private fun failedRead(id: String, applied: Boolean, applyError: String, res: CommandResult) = ItemStatus(
        id = id,
        applied = applied,
        verified = false,
        rawValue = "",
        error = mergeErrors(applyError, res.errorSummary()),
    )

    private fun itemOf(id: String, applied: Boolean, applyError: String, verdict: Verdict): ItemStatus {
        val error = when {
            verdict.verified -> ""
            verdict.unknown -> mergeErrors(
                applyError,
                verdict.unknownReason.ifEmpty { "输出不完整，无法确认" },
            )
            else -> applyError
        }
        return ItemStatus(
            id = id,
            applied = applied,
            verified = verdict.verified,
            rawValue = verdict.display,
            error = error,
            unknown = verdict.unknown,
        )
    }

    private fun execCommand(args: List<String>): CommandResult {
        var process: java.lang.Process? = null
        return try {
            val proc = ProcessBuilder(args)
                .redirectErrorStream(true)
                .start()
            process = proc
            val outputBuilder = StringBuilder()
            val cut = java.util.concurrent.atomic.AtomicBoolean(false)
            val readerThread = Thread {
                try {
                    BufferedReader(InputStreamReader(proc.inputStream)).use { reader ->
                        val buffer = CharArray(1024)
                        while (true) {
                            val read = reader.read(buffer)
                            if (read < 0) break
                            val remaining = MAX_OUTPUT_CHARS - outputBuilder.length
                            if (remaining > 0) {
                                val toTake = minOf(read, remaining)
                                outputBuilder.append(buffer, 0, toTake)
                                if (toTake < read) {
                                    cut.set(true)
                                }
                            } else {
                                cut.set(true)
                            }
                        }
                    }
                } catch (_: Throwable) {
                }
            }.apply {
                isDaemon = true
                start()
            }

            val finished = proc.waitFor(COMMAND_TIMEOUT_MS, TimeUnit.MILLISECONDS)
            if (!finished) {
                proc.destroyForcibly()
                readerThread.join(500)
                return CommandResult(exitCode = -1, output = outputBuilder.toString(), timedOut = true, truncated = true)
            }
            readerThread.join(1_000)
            CommandResult(
                exitCode = proc.exitValue(),
                output = outputBuilder.toString(),
                timedOut = false,
                truncated = cut.get(),
            )
        } catch (t: Throwable) {
            CommandResult(
                exitCode = -1,
                output = t.message ?: t.javaClass.simpleName,
                timedOut = false,
            )
        } finally {
            runCatching { process?.destroy() }
        }
    }

    private fun buildPayload(pkg: String, items: List<ItemStatus>): String {
        val arr = JSONArray()
        for (item in items) {
            arr.put(
                JSONObject().apply {
                    put("id", item.id)
                    put("applied", item.applied)
                    put("verified", item.verified)
                    put("rawValue", item.rawValue)
                    put("error", item.error)
                    put("unknown", item.unknown)
                },
            )
        }
        return JSONObject().apply {
            put("ok", true)
            put("packageName", pkg)
            put("uid", Process.myUid())
            put("items", arr)
        }.toString()
    }

    private fun errorPayload(message: String): String =
        JSONObject().apply {
            put("ok", false)
            put("error", message)
            put("uid", Process.myUid())
            put("items", JSONArray())
        }.toString()

    private fun mergeErrors(first: String, second: String): String =
        listOf(first.trim(), second.trim()).filter { it.isNotEmpty() }.joinToString("；")

    private data class ItemStatus(
        val id: String,
        val applied: Boolean,
        val verified: Boolean,
        val rawValue: String,
        val error: String,
        val unknown: Boolean = false,
    )

    private data class CommandResult(
        val exitCode: Int,
        val output: String,
        val timedOut: Boolean,
        val truncated: Boolean = false,
    ) {
        val succeeded: Boolean get() = !timedOut && exitCode == 0

        fun errorSummary(): String = when {
            succeeded -> ""
            timedOut -> "命令执行超时"
            output.isNotBlank() -> "退出码 $exitCode：${output.trim().take(120)}"
            else -> "命令执行失败（退出码 $exitCode）"
        }
    }
}
