package com.follow.clash

/** Quick Settings label: the running profile name, otherwise the app name. */
internal fun tileLabel(
    tileState: TileState,
    profileName: String,
    appName: String,
): String {
    if (tileState != TileState.ACTIVE) return appName
    val name = profileName.trim()
    return if (name.isEmpty() || name == "FlClash") appName else name
}
