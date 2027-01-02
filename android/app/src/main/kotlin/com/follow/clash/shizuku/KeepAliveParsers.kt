package com.follow.clash.shizuku

internal data class Verdict(
    val verified: Boolean,
    val display: String,
    val unknown: Boolean = false,
    val unknownReason: String = "",
)

internal const val UNKNOWN_DISPLAY = "未知"

internal fun parseDeviceIdle(pkg: String, output: String, truncated: Boolean): Verdict {
    // Drop a trailing partial line when truncated so a cut prefix of "<pkg>.dev" cannot match "<pkg>".
    val scannable = if (truncated && !output.endsWith('\n')) {
        output.substringBeforeLast('\n', missingDelimiterValue = "")
    } else {
        output
    }
    val listed = scannable.lineSequence().any { line ->
        line.split(',').any { segment -> segment.trim() == pkg }
    }
    return when {
        listed -> Verdict(true, "已加入白名单")
        truncated -> Verdict(
            verified = false,
            display = UNKNOWN_DISPLAY,
            unknown = true,
            unknownReason = "白名单输出过长被截断，无法确认",
        )
        else -> Verdict(false, "未在白名单中")
    }
}

internal fun parseAppOp(opName: String, output: String): Verdict {
    val lines = output.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList()
    if (lines.isEmpty()) {
        return Verdict(
            verified = false,
            display = UNKNOWN_DISPLAY,
            unknown = true,
            unknownReason = "命令返回为空，无法确认状态",
        )
    }
    val op = Regex.escape(opName)
    val uidMode = lines.firstNotNullOfOrNull { line ->
        Regex("""^Uid mode:\s*$op\s*:\s*([a-z_]+)""", RegexOption.IGNORE_CASE)
            .find(line)?.groupValues?.get(1)?.lowercase()
    }
    val packageMode = lines.firstNotNullOfOrNull { line ->
        Regex("""^$op\s*:\s*([a-z_]+)""", RegexOption.IGNORE_CASE)
            .find(line)?.groupValues?.get(1)?.lowercase()
    }
    val lowerRaw = lines.joinToString(" | ").lowercase()
    val defaultAllows = "default mode: allow" in lowerRaw
    val mode = when {
        uidMode != null && uidMode != "default" -> uidMode
        packageMode != null && packageMode != "default" -> packageMode
        else -> uidMode ?: packageMode
    }
    return when {
        mode == "allow" -> Verdict(true, "allow")
        mode == "default" -> Verdict(defaultAllows, if (defaultAllows) "allow" else "default")
        mode != null -> Verdict(false, mode)
        defaultAllows || "no operations" in lowerRaw -> Verdict(true, "allow")
        else -> Verdict(false, lines.joinToString(" | ").take(64))
    }
}

internal fun parseStandbyBucket(output: String): Verdict {
    val trimmed = output.trim()
    if (trimmed.isEmpty()) {
        return Verdict(
            verified = false,
            display = UNKNOWN_DISPLAY,
            unknown = true,
            unknownReason = "命令返回为空，无法确认状态",
        )
    }
    val numeric = Regex("""\b(\d+)\b""").find(trimmed)?.groupValues?.get(1)?.toIntOrNull()
    val verified = numeric == 5 || numeric == 10 || trimmed.equals("active", ignoreCase = true)
    val display = when (numeric) {
        5 -> "exempted (5)"
        10 -> "active (10)"
        20 -> "working_set (20)"
        30 -> "frequent (30)"
        40 -> "rare (40)"
        45 -> "restricted (45)"
        50 -> "never (50)"
        else -> trimmed.take(48)
    }
    return Verdict(verified, display)
}
